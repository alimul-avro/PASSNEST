#include "autofill_pipe_server.h"

#include <flutter/method_result_functions.h>

#include <bcrypt.h>
#include <sddl.h>
#include <shlobj.h>

#include <chrono>
#include <cstring>
#include <vector>

namespace {

constexpr char kChannelName[] = "com.passnest.app/windows_autofill";
constexpr char kNativeHostName[] = "com.passnest.autofill";
constexpr size_t kMaxPipeMessageBytes = 64 * 1024;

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

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                   static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      out.data(), needed);
  return out;
}

std::string EscapeJsonString(const std::string& input) {
  std::string out;
  out.reserve(input.size() + 16);
  for (char c : input) {
    switch (c) {
      case '\"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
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

bool EnsureDirectoryTree(const std::wstring& dir) {
  if (dir.empty()) return false;
  int res = SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
  return res == ERROR_SUCCESS || res == ERROR_ALREADY_EXISTS ||
         res == ERROR_FILE_EXISTS;
}

bool WriteUtf8File(const std::wstring& path, const std::string& content) {
  HANDLE h = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                         FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return false;
  }
  DWORD written = 0;
  BOOL ok = WriteFile(h, content.data(), static_cast<DWORD>(content.size()),
                      &written, nullptr);
  CloseHandle(h);
  return ok != FALSE && written == content.size();
}

bool FileExistsW(const std::wstring& path) {
  DWORD attrs = GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool WriteRegistryString(const std::wstring& subkey,
                         const std::wstring& value) {
  HKEY hkey = nullptr;
  LONG rc = RegCreateKeyExW(HKEY_CURRENT_USER, subkey.c_str(), 0, nullptr, 0,
                            KEY_WRITE, nullptr, &hkey, nullptr);
  if (rc != ERROR_SUCCESS) {
    return false;
  }
  DWORD cb = static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t));
  rc = RegSetValueExW(hkey, nullptr, 0, REG_SZ,
                      reinterpret_cast<const BYTE*>(value.c_str()), cb);
  RegCloseKey(hkey);
  return rc == ERROR_SUCCESS;
}

bool ReadRegistryString(const std::wstring& subkey, std::wstring* out) {
  HKEY hkey = nullptr;
  LONG rc = RegOpenKeyExW(HKEY_CURRENT_USER, subkey.c_str(), 0, KEY_READ,
                          &hkey);
  if (rc != ERROR_SUCCESS) {
    return false;
  }
  DWORD type = 0;
  DWORD cb = 0;
  rc = RegQueryValueExW(hkey, nullptr, nullptr, &type, nullptr, &cb);
  if (rc != ERROR_SUCCESS || type != REG_SZ || cb < sizeof(wchar_t)) {
    RegCloseKey(hkey);
    return false;
  }
  std::wstring buf(cb / sizeof(wchar_t), L'\0');
  rc = RegQueryValueExW(hkey, nullptr, nullptr, &type,
                        reinterpret_cast<LPBYTE>(buf.data()), &cb);
  RegCloseKey(hkey);
  if (rc != ERROR_SUCCESS) {
    return false;
  }
  while (!buf.empty() && buf.back() == L'\0') {
    buf.pop_back();
  }
  *out = buf;
  return true;
}

bool ConstantTimeEqual(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  unsigned char diff = 0;
  for (size_t i = 0; i < a.size(); ++i) {
    diff |= static_cast<unsigned char>(a[i] ^ b[i]);
  }
  return diff == 0;
}

// Extracts top-level JSON string value for a simple key like `"token":"..."`.
std::string ExtractJsonStringField(const std::string& json,
                                   const std::string& key) {
  std::string needle = "\"" + key + "\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return std::string();
  pos = json.find(':', pos + needle.size());
  if (pos == std::string::npos) return std::string();
  pos++;
  while (pos < json.size() &&
         (json[pos] == ' ' || json[pos] == '\t' || json[pos] == '\r' ||
          json[pos] == '\n')) {
    pos++;
  }
  if (pos >= json.size() || json[pos] != '\"') return std::string();
  pos++;
  std::string out;
  while (pos < json.size()) {
    char c = json[pos++];
    if (c == '\\' && pos < json.size()) {
      out.push_back(json[pos++]);
      continue;
    }
    if (c == '\"') {
      return out;
    }
    out.push_back(c);
  }
  return std::string();
}

}  // namespace

AutofillPipeServer::AutofillPipeServer(HWND hwnd,
                                       flutter::FlutterEngine* engine)
    : hwnd_(hwnd), engine_(engine) {}

AutofillPipeServer::~AutofillPipeServer() {
  Stop();
}

bool AutofillPipeServer::Start() {
  if (running_.load()) return true;

  user_sid_ = GetCurrentUserSidString();
  pipe_name_ = BuildPipeName();
  SetupMethodChannel();

  if (!GenerateAndWriteSessionToken()) {
    return false;
  }

  running_.store(true);
  worker_thread_ = std::thread(&AutofillPipeServer::PipeWorkerLoop, this);
  return true;
}

void AutofillPipeServer::Stop() {
  if (!running_.exchange(false)) {
    DeleteSessionTokenFile();
    return;
  }

  // Wake up ConnectNamedPipe by briefly connecting as a dummy client.
  if (!pipe_name_.empty()) {
    HANDLE h = CreateFileW(pipe_name_.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                           nullptr, OPEN_EXISTING, 0, nullptr);
    if (h != INVALID_HANDLE_VALUE) {
      CloseHandle(h);
    }
  }

  if (worker_thread_.joinable()) {
    worker_thread_.join();
  }

  // Fail any remaining pending requests cleanly.
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    while (!ui_queue_.empty()) {
      auto req = ui_queue_.front();
      ui_queue_.pop();
      std::lock_guard<std::mutex> rlock(req->mutex);
      req->response_json =
          "{\"ok\":false,\"status\":\"app_closing\",\"message\":\"PASSNEST is closing.\"}";
      req->completed = true;
      req->cv.notify_all();
    }
  }

  DeleteSessionTokenFile();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

void AutofillPipeServer::SetupMethodChannel() {
  if (!engine_) return;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine_->messenger(), kChannelName,
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "getStatus") {
          result->Success(flutter::EncodableValue(QueryNativeMessagingStatus()));
          return;
        }
        if (method == "registerNativeMessagingHosts") {
          std::vector<std::string> origins;
          std::string firefox_id = "passnest-autofill@passnest.local";
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("allowedOrigins"));
            if (it != args->end()) {
              if (const auto* list =
                      std::get_if<flutter::EncodableList>(&it->second)) {
                for (const auto& item : *list) {
                  if (const auto* s = std::get_if<std::string>(&item)) {
                    if (!s->empty()) origins.push_back(*s);
                  }
                }
              }
            }
            auto fit = args->find(flutter::EncodableValue("firefoxExtensionId"));
            if (fit != args->end()) {
              if (const auto* s = std::get_if<std::string>(&fit->second)) {
                if (!s->empty()) firefox_id = *s;
              }
            }
          }
          std::string err;
          bool ok = RegisterNativeMessagingHosts(origins, firefox_id, &err);
          flutter::EncodableMap resp;
          resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
          if (!err.empty()) {
            resp[flutter::EncodableValue("error")] =
                flutter::EncodableValue(err);
          }
          resp[flutter::EncodableValue("status")] =
              flutter::EncodableValue(QueryNativeMessagingStatus());
          result->Success(flutter::EncodableValue(resp));
          return;
        }
        if (method == "unregisterNativeMessagingHosts") {
          bool ok = UnregisterNativeMessagingHosts();
          flutter::EncodableMap resp;
          resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
          resp[flutter::EncodableValue("status")] =
              flutter::EncodableValue(QueryNativeMessagingStatus());
          result->Success(flutter::EncodableValue(resp));
          return;
        }
        if (method == "focusWindow") {
          if (hwnd_) {
            if (IsIconic(hwnd_)) {
              ShowWindow(hwnd_, SW_RESTORE);
            } else {
              ShowWindow(hwnd_, SW_SHOW);
            }
            SetForegroundWindow(hwnd_);
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        result->NotImplemented();
      });
}

void AutofillPipeServer::PipeWorkerLoop() {
  // Restrict pipe DACL strictly to the current user SID.
  PSECURITY_DESCRIPTOR sd = nullptr;
  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(SECURITY_ATTRIBUTES);
  sa.bInheritHandle = FALSE;

  std::wstring sddl = L"D:(A;;GA;;;" + user_sid_ + L")";
  if (!user_sid_.empty() &&
      ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &sd, nullptr)) {
    sa.lpSecurityDescriptor = sd;
  }

  while (running_.load()) {
    HANDLE pipe = CreateNamedPipeW(
        pipe_name_.c_str(), PIPE_ACCESS_DUPLEX,
        PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_WAIT |
            PIPE_REJECT_REMOTE_CLIENTS,
        4, static_cast<DWORD>(kMaxPipeMessageBytes),
        static_cast<DWORD>(kMaxPipeMessageBytes), 5000,
        sd ? &sa : nullptr);

    if (pipe == INVALID_HANDLE_VALUE) {
      Sleep(250);
      continue;
    }

    BOOL connected = ConnectNamedPipe(pipe, nullptr)
                         ? TRUE
                         : (GetLastError() == ERROR_PIPE_CONNECTED);

    if (!running_.load()) {
      CloseHandle(pipe);
      break;
    }

    if (connected) {
      std::vector<char> buffer(kMaxPipeMessageBytes);
      DWORD bytes_read = 0;
      BOOL read_ok = ReadFile(pipe, buffer.data(),
                              static_cast<DWORD>(buffer.size()), &bytes_read,
                              nullptr);
      if (read_ok && bytes_read > 0) {
        std::string request(buffer.data(), bytes_read);
        std::string response = HandlePipeMessage(request);
        DWORD bytes_written = 0;
        WriteFile(pipe, response.data(), static_cast<DWORD>(response.size()),
                  &bytes_written, nullptr);
        FlushFileBuffers(pipe);
        // Zeroize temporary request/response buffers before returning.
        SecureZeroMemory(buffer.data(), buffer.size());
        if (!response.empty()) {
          SecureZeroMemory(response.data(), response.size());
        }
      }
      DisconnectNamedPipe(pipe);
    }

    CloseHandle(pipe);
  }

  if (sd) {
    LocalFree(sd);
  }
}

std::string AutofillPipeServer::HandlePipeMessage(const std::string& raw_json) {
  // 1. Validate ephemeral IPC session token before dispatching to Flutter.
  std::string token = ExtractJsonStringField(raw_json, "token");
  if (session_token_.empty() || !ConstantTimeEqual(token, session_token_)) {
    return "{\"ok\":false,\"status\":\"unauthorized\",\"message\":\"Invalid local IPC session token.\"}";
  }

  if (!hwnd_ || !channel_) {
    return "{\"ok\":false,\"status\":\"unavailable\",\"message\":\"PASSNEST UI is not ready.\"}";
  }

  auto pending = std::make_shared<PendingRequest>();
  pending->raw_json = raw_json;
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    ui_queue_.push(pending);
  }
  PostMessageW(hwnd_, WM_PASSNEST_AUTOFILL_REQUEST, 0, 0);

  std::unique_lock<std::mutex> rlock(pending->mutex);
  bool ready = pending->cv.wait_for(rlock, std::chrono::seconds(8),
                                    [&pending]() { return pending->completed; });
  if (!ready) {
    return "{\"ok\":false,\"status\":\"timeout\",\"message\":\"PASSNEST timed out while handling the request.\"}";
  }
  return pending->response_json;
}

void AutofillPipeServer::ProcessPendingUiRequests() {
  std::vector<std::shared_ptr<PendingRequest>> batch;
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    while (!ui_queue_.empty()) {
      batch.push_back(ui_queue_.front());
      ui_queue_.pop();
    }
  }

  for (auto& req : batch) {
    if (!channel_) {
      std::lock_guard<std::mutex> rlock(req->mutex);
      req->response_json =
          "{\"ok\":false,\"status\":\"unavailable\",\"message\":\"Channel closed.\"}";
      req->completed = true;
      req->cv.notify_all();
      continue;
    }

    auto result_handler =
        std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
            [req](const flutter::EncodableValue* success_value) {
              std::lock_guard<std::mutex> rlock(req->mutex);
              if (success_value) {
                if (const auto* s = std::get_if<std::string>(success_value)) {
                  req->response_json = *s;
                }
              }
              if (req->response_json.empty()) {
                req->response_json =
                    "{\"ok\":false,\"status\":\"error\",\"message\":\"Empty response.\"}";
              }
              req->completed = true;
              req->cv.notify_all();
            },
            [req](const std::string& /*error_code*/,
                  const std::string& error_message,
                  const flutter::EncodableValue* /*error_details*/) {
              std::lock_guard<std::mutex> rlock(req->mutex);
              req->response_json =
                  "{\"ok\":false,\"status\":\"error\",\"message\":\"" +
                  EscapeJsonString(error_message) + "\"}";
              req->completed = true;
              req->cv.notify_all();
            },
            [req]() {
              std::lock_guard<std::mutex> rlock(req->mutex);
              req->response_json =
                  "{\"ok\":false,\"status\":\"not_ready\",\"message\":\"Autofill bridge not initialized.\"}";
              req->completed = true;
              req->cv.notify_all();
            });

    channel_->InvokeMethod(
        "handleIpcRequest",
        std::make_unique<flutter::EncodableValue>(req->raw_json),
        std::move(result_handler));
  }
}

bool AutofillPipeServer::GenerateAndWriteSessionToken() {
  unsigned char raw[32];
  NTSTATUS status = BCryptGenRandom(nullptr, raw, sizeof(raw),
                                    BCRYPT_USE_SYSTEM_PREFERRED_RNG);
  if (status != 0) {
    return false;
  }
  static const char kHex[] = "0123456789abcdef";
  session_token_.clear();
  session_token_.reserve(64);
  for (size_t i = 0; i < sizeof(raw); ++i) {
    session_token_.push_back(kHex[(raw[i] >> 4) & 0xF]);
    session_token_.push_back(kHex[raw[i] & 0xF]);
  }
  SecureZeroMemory(raw, sizeof(raw));

  std::wstring app_dir = ResolveAppDataDir();
  if (app_dir.empty() || !EnsureDirectoryTree(app_dir)) {
    return false;
  }
  token_file_path_ = app_dir + L"\\.nmh_token";
  return WriteUtf8File(token_file_path_, session_token_);
}

void AutofillPipeServer::DeleteSessionTokenFile() {
  if (!token_file_path_.empty()) {
    DeleteFileW(token_file_path_.c_str());
  }
  if (!session_token_.empty()) {
    SecureZeroMemory(session_token_.data(), session_token_.size());
    session_token_.clear();
  }
}

std::wstring AutofillPipeServer::ResolveNmhPath() const {
  wchar_t exe_path[MAX_PATH] = {};
  DWORD len = GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) {
    return std::wstring();
  }
  std::wstring full(exe_path, len);
  size_t slash = full.find_last_of(L"\\/");
  if (slash == std::wstring::npos) {
    return L"passnest_nmh.exe";
  }
  return full.substr(0, slash + 1) + L"passnest_nmh.exe";
}

std::wstring AutofillPipeServer::ResolveAppDataDir() const {
  PWSTR roaming = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                  &roaming))) {
    return std::wstring();
  }
  std::wstring dir(roaming);
  CoTaskMemFree(roaming);
  return dir + L"\\com.passnest\\passnest";
}

std::wstring AutofillPipeServer::GetCurrentUserSidString() const {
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

std::wstring AutofillPipeServer::BuildPipeName() const {
  if (user_sid_.empty()) {
    return L"\\\\.\\pipe\\passnest-autofill";
  }
  return L"\\\\.\\pipe\\passnest-autofill-" + user_sid_;
}

bool AutofillPipeServer::RegisterNativeMessagingHosts(
    const std::vector<std::string>& allowed_origins,
    const std::string& firefox_extension_id,
    std::string* error_out) {
  std::wstring nmh_path = ResolveNmhPath();
  if (!FileExistsW(nmh_path)) {
    if (error_out) {
      *error_out = "Native messaging host executable (passnest_nmh.exe) was not found next to passnest.exe.";
    }
    return false;
  }

  std::wstring manifest_dir = ResolveAppDataDir() + L"\\native_messaging";
  if (!EnsureDirectoryTree(manifest_dir)) {
    if (error_out) {
      *error_out = "Could not create native messaging manifest folder.";
    }
    return false;
  }

  std::string escaped_nmh = EscapeJsonString(WideToUtf8(nmh_path));

  // Build Chromium manifest (Edge, Chrome, Brave)
  std::string chromium_json = "{\n";
  chromium_json += "  \"name\": \"" + std::string(kNativeHostName) + "\",\n";
  chromium_json += "  \"description\": \"PASSNEST Local Offline Autofill Host\",\n";
  chromium_json += "  \"path\": \"" + escaped_nmh + "\",\n";
  chromium_json += "  \"type\": \"stdio\",\n";
  chromium_json += "  \"allowed_origins\": [\n";
  for (size_t i = 0; i < allowed_origins.size(); ++i) {
    chromium_json += "    \"" + EscapeJsonString(allowed_origins[i]) + "\"";
    if (i + 1 < allowed_origins.size()) chromium_json += ",";
    chromium_json += "\n";
  }
  chromium_json += "  ]\n}\n";

  // Build Firefox manifest
  std::string firefox_json = "{\n";
  firefox_json += "  \"name\": \"" + std::string(kNativeHostName) + "\",\n";
  firefox_json += "  \"description\": \"PASSNEST Local Offline Autofill Host\",\n";
  firefox_json += "  \"path\": \"" + escaped_nmh + "\",\n";
  firefox_json += "  \"type\": \"stdio\",\n";
  firefox_json += "  \"allowed_extensions\": [\n";
  firefox_json += "    \"" + EscapeJsonString(firefox_extension_id) + "\"\n";
  firefox_json += "  ]\n}\n";

  std::wstring chromium_manifest =
      manifest_dir + L"\\com.passnest.autofill.chromium.json";
  std::wstring firefox_manifest =
      manifest_dir + L"\\com.passnest.autofill.firefox.json";

  if (!WriteUtf8File(chromium_manifest, chromium_json) ||
      !WriteUtf8File(firefox_manifest, firefox_json)) {
    if (error_out) {
      *error_out = "Could not write Native Messaging host manifest files.";
    }
    return false;
  }

  bool ok_edge = WriteRegistryString(
      L"Software\\Microsoft\\Edge\\NativeMessagingHosts\\com.passnest.autofill",
      chromium_manifest);
  bool ok_chrome = WriteRegistryString(
      L"Software\\Google\\Chrome\\NativeMessagingHosts\\com.passnest.autofill",
      chromium_manifest);
  bool ok_brave = WriteRegistryString(
      L"Software\\BraveSoftware\\Brave-Browser\\NativeMessagingHosts\\com.passnest.autofill",
      chromium_manifest);
  bool ok_firefox = WriteRegistryString(
      L"Software\\Mozilla\\NativeMessagingHosts\\com.passnest.autofill",
      firefox_manifest);

  if (!ok_edge && !ok_chrome && !ok_brave && !ok_firefox) {
    if (error_out) {
      *error_out = "Could not write HKCU Native Messaging registry entries.";
    }
    return false;
  }
  return true;
}

bool AutofillPipeServer::UnregisterNativeMessagingHosts() {
  RegDeleteKeyW(HKEY_CURRENT_USER,
                L"Software\\Microsoft\\Edge\\NativeMessagingHosts\\com.passnest.autofill");
  RegDeleteKeyW(HKEY_CURRENT_USER,
                L"Software\\Google\\Chrome\\NativeMessagingHosts\\com.passnest.autofill");
  RegDeleteKeyW(HKEY_CURRENT_USER,
                L"Software\\BraveSoftware\\Brave-Browser\\NativeMessagingHosts\\com.passnest.autofill");
  RegDeleteKeyW(HKEY_CURRENT_USER,
                L"Software\\Mozilla\\NativeMessagingHosts\\com.passnest.autofill");
  std::wstring manifest_dir = ResolveAppDataDir() + L"\\native_messaging";
  DeleteFileW((manifest_dir + L"\\com.passnest.autofill.chromium.json").c_str());
  DeleteFileW((manifest_dir + L"\\com.passnest.autofill.firefox.json").c_str());
  return true;
}

flutter::EncodableMap AutofillPipeServer::QueryNativeMessagingStatus() const {
  std::wstring nmh_path = ResolveNmhPath();
  bool nmh_exists = FileExistsW(nmh_path);

  auto is_registered = [](const std::wstring& key) -> bool {
    std::wstring manifest;
    return ReadRegistryString(key, &manifest) && FileExistsW(manifest);
  };

  flutter::EncodableMap map;
  map[flutter::EncodableValue("pipeRunning")] =
      flutter::EncodableValue(running_.load());
  map[flutter::EncodableValue("nmhExists")] =
      flutter::EncodableValue(nmh_exists);
  map[flutter::EncodableValue("nmhPath")] =
      flutter::EncodableValue(WideToUtf8(nmh_path));
  map[flutter::EncodableValue("edgeRegistered")] = flutter::EncodableValue(
      is_registered(L"Software\\Microsoft\\Edge\\NativeMessagingHosts\\com.passnest.autofill"));
  map[flutter::EncodableValue("chromeRegistered")] = flutter::EncodableValue(
      is_registered(L"Software\\Google\\Chrome\\NativeMessagingHosts\\com.passnest.autofill"));
  map[flutter::EncodableValue("braveRegistered")] = flutter::EncodableValue(
      is_registered(L"Software\\BraveSoftware\\Brave-Browser\\NativeMessagingHosts\\com.passnest.autofill"));
  map[flutter::EncodableValue("firefoxRegistered")] = flutter::EncodableValue(
      is_registered(L"Software\\Mozilla\\NativeMessagingHosts\\com.passnest.autofill"));
  return map;
}
