// PASSNEST Native Messaging Host (passnest_nmh.exe)
//
// Bridges Chromium (Edge, Chrome, Brave) and Firefox Native Messaging stdio
// (4-byte little-endian length-prefixed UTF-8 JSON) to the running PASSNEST
// desktop app over a current-user-only Windows Named Pipe authenticated by
// an ephemeral session token.
//
// Security properties:
//  * Strictly local IPC — zero network sockets, zero HTTP servers.
//  * Zero plaintext logging or disk writes.
//  * Forwards the browser-supplied caller extension origin and verified parent
//    browser executable name to PASSNEST for origin validation.
//  * Wipes sensitive request/response buffers immediately after forwarding.

#include <windows.h>
#include <sddl.h>
#include <shlobj.h>
#include <tlhelp32.h>

#include <cstdint>
#include <cstdio>
#include <fcntl.h>
#include <io.h>
#include <string>
#include <vector>

namespace {

constexpr uint32_t kMaxMessageBytes = 64 * 1024;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int needed = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                   static_cast<int>(wide.size()), nullptr, 0,
                                   nullptr, nullptr);
  if (needed <= 0) return std::string();
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::string EscapeJson(const std::string& input) {
  std::string out;
  out.reserve(input.size() + 8);
  for (char c : input) {
    switch (c) {
      case '\"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        out.push_back(c);
        break;
    }
  }
  return out;
}

std::wstring GetCurrentUserSidString() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return std::wstring();
  }
  DWORD len = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &len);
  if (len == 0) {
    CloseHandle(token);
    return std::wstring();
  }
  std::vector<BYTE> buf(len);
  std::wstring result;
  if (GetTokenInformation(token, TokenUser, buf.data(), len, &len)) {
    auto* user = reinterpret_cast<TOKEN_USER*>(buf.data());
    LPWSTR sid_str = nullptr;
    if (ConvertSidToStringSidW(user->User.Sid, &sid_str) && sid_str) {
      result = sid_str;
      LocalFree(sid_str);
    }
  }
  CloseHandle(token);
  return result;
}

std::string ReadSessionToken() {
  PWSTR roaming = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                  &roaming))) {
    return std::string();
  }
  std::wstring path(roaming);
  CoTaskMemFree(roaming);
  path += L"\\com.passnest\\passnest\\.nmh_token";

  HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                         OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return std::string();
  }
  char buf[128] = {};
  DWORD read = 0;
  BOOL ok = ReadFile(h, buf, sizeof(buf) - 1, &read, nullptr);
  CloseHandle(h);
  if (!ok || read == 0) {
    return std::string();
  }
  std::string token(buf, read);
  SecureZeroMemory(buf, sizeof(buf));
  while (!token.empty() &&
         (token.back() == '\r' || token.back() == '\n' || token.back() == ' ')) {
    token.pop_back();
  }
  return token;
}

std::string GetParentProcessName() {
  DWORD current_pid = GetCurrentProcessId();

  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) {
    return std::string();
  }

  struct ProcInfo {
    DWORD pid;
    DWORD ppid;
    std::wstring exe;
  };
  std::vector<ProcInfo> procs;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snap, &entry)) {
    do {
      procs.push_back(
          ProcInfo{entry.th32ProcessID, entry.th32ParentProcessID, entry.szExeFile});
    } while (Process32NextW(snap, &entry));
  }
  CloseHandle(snap);

  auto find_proc = [&procs](DWORD pid) -> const ProcInfo* {
    for (const auto& p : procs) {
      if (p.pid == pid) return &p;
    }
    return nullptr;
  };

  // Chromium on Windows launches native messaging hosts via cmd.exe; walk up
  // through cmd.exe / conhost.exe (at most 3 hops) to identify the real browser.
  const ProcInfo* cur = find_proc(current_pid);
  std::string last_name;
  for (int depth = 0; depth < 3 && cur != nullptr && cur->ppid != 0; ++depth) {
    const ProcInfo* parent = find_proc(cur->ppid);
    if (parent == nullptr) break;
    std::string name = WideToUtf8(parent->exe);
    std::string lower = name;
    for (char& c : lower) {
      if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    }
    last_name = name;
    if (lower != "cmd.exe" && lower != "conhost.exe") {
      return name;
    }
    cur = parent;
  }
  return last_name;
}

bool ReadExactStdin(void* dst, size_t count) {
  auto* out = static_cast<unsigned char*>(dst);
  size_t total = 0;
  while (total < count) {
    size_t got = fread(out + total, 1, count - total, stdin);
    if (got == 0) return false;
    total += got;
  }
  return true;
}

bool WriteNativeMessage(const std::string& json) {
  uint32_t len = static_cast<uint32_t>(json.size());
  if (fwrite(&len, sizeof(len), 1, stdout) != 1) return false;
  if (len > 0 && fwrite(json.data(), 1, len, stdout) != len) return false;
  fflush(stdout);
  return true;
}

std::string SendToDesktopPipe(const std::wstring& pipe_name,
                              const std::string& request_json) {
  if (!WaitNamedPipeW(pipe_name.c_str(), 1500)) {
    return "{\"ok\":false,\"status\":\"app_not_running\",\"message\":\"PASSNEST desktop application is not running. Open PASSNEST to use autofill.\"}";
  }

  HANDLE pipe = CreateFileW(pipe_name.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                            nullptr, OPEN_EXISTING, 0, nullptr);
  if (pipe == INVALID_HANDLE_VALUE) {
    return "{\"ok\":false,\"status\":\"app_not_running\",\"message\":\"Could not connect to PASSNEST desktop application.\"}";
  }

  DWORD mode = PIPE_READMODE_MESSAGE;
  SetNamedPipeHandleState(pipe, &mode, nullptr, nullptr);

  DWORD written = 0;
  BOOL write_ok = WriteFile(pipe, request_json.data(),
                            static_cast<DWORD>(request_json.size()), &written,
                            nullptr);
  if (!write_ok || written != request_json.size()) {
    CloseHandle(pipe);
    return "{\"ok\":false,\"status\":\"ipc_error\",\"message\":\"Failed to send request to PASSNEST.\"}";
  }

  std::vector<char> resp_buf(kMaxMessageBytes);
  DWORD read = 0;
  BOOL read_ok = ReadFile(pipe, resp_buf.data(),
                          static_cast<DWORD>(resp_buf.size()), &read, nullptr);
  CloseHandle(pipe);

  if (!read_ok || read == 0) {
    SecureZeroMemory(resp_buf.data(), resp_buf.size());
    return "{\"ok\":false,\"status\":\"ipc_error\",\"message\":\"No response received from PASSNEST.\"}";
  }

  std::string response(resp_buf.data(), read);
  SecureZeroMemory(resp_buf.data(), resp_buf.size());
  return response;
}

}  // namespace

int wmain(int argc, wchar_t* argv[]) {
  // Put stdin and stdout into binary mode so Windows never translates \n to \r\n.
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);

  // Extract caller origin supplied by Chromium (`chrome-extension://<id>/`,
  // ignoring Windows `--parent-window=...` flags) or Firefox (`<gecko-id>`).
  std::string caller_origin;
  for (int i = 1; i < argc; ++i) {
    if (argv[i] == nullptr || argv[i][0] == L'\0') continue;
    std::string arg = WideToUtf8(argv[i]);
    if (arg.rfind("chrome-extension://", 0) == 0) {
      caller_origin = arg;
      break;
    }
    if (arg.rfind("--", 0) == 0) {
      continue;
    }
    if (arg.find('@') != std::string::npos &&
        arg.find('\\') == std::string::npos &&
        arg.find('/') == std::string::npos) {
      caller_origin = arg;
      break;
    }
  }

  std::string browser_process = GetParentProcessName();
  std::wstring sid = GetCurrentUserSidString();
  std::wstring pipe_name = sid.empty()
                               ? L"\\\\.\\pipe\\passnest-autofill"
                               : (L"\\\\.\\pipe\\passnest-autofill-" + sid);

  while (true) {
    uint32_t msg_len = 0;
    if (!ReadExactStdin(&msg_len, sizeof(msg_len))) {
      break;  // Browser closed stdin cleanly.
    }
    if (msg_len == 0 || msg_len > kMaxMessageBytes) {
      WriteNativeMessage(
          "{\"ok\":false,\"status\":\"invalid_message\",\"message\":\"Message size out of bounds.\"}");
      break;
    }

    std::string payload(msg_len, '\0');
    if (!ReadExactStdin(payload.data(), msg_len)) {
      break;
    }

    std::string token = ReadSessionToken();
    if (token.empty()) {
      WriteNativeMessage(
          "{\"ok\":false,\"status\":\"app_not_running\",\"message\":\"PASSNEST desktop application is not running.\"}");
      continue;
    }

    std::string envelope = "{\"token\":\"" + EscapeJson(token) +
                           "\",\"callerOrigin\":\"" + EscapeJson(caller_origin) +
                           "\",\"browserProcess\":\"" +
                           EscapeJson(browser_process) + "\",\"payload\":" +
                           payload + "}";
    SecureZeroMemory(token.data(), token.size());

    std::string response = SendToDesktopPipe(pipe_name, envelope);
    SecureZeroMemory(envelope.data(), envelope.size());
    SecureZeroMemory(payload.data(), payload.size());

    bool ok = WriteNativeMessage(response);
    SecureZeroMemory(response.data(), response.size());
    if (!ok) {
      break;
    }
  }

  return 0;
}
