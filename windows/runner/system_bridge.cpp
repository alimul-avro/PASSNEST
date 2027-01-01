#include "system_bridge.h"

#include <flutter/standard_method_codec.h>
#include <wtsapi32.h>

#include <atomic>
#include <string>
#include <thread>
#include <vector>

#ifndef WDA_EXCLUDEFROMCAPTURE
#define WDA_EXCLUDEFROMCAPTURE 0x00000011
#endif

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr int kHotkeyId = 0x504e;

std::wstring Wide(const std::string& text) {
  if (text.empty()) return L"";
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring out(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        out.data(), length);
  return out;
}

std::string Utf8(const std::wstring& text) {
  if (text.empty()) return "";
  const int length =
      ::WideCharToMultiByte(CP_UTF8, 0, text.data(),
                            static_cast<int>(text.size()), nullptr, 0, nullptr,
                            nullptr);
  std::string out(length, '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        out.data(), length, nullptr, nullptr);
  return out;
}

int64_t Number(const EncodableMap& map, const char* key) {
  const auto it = map.find(EncodableValue(key));
  if (it == map.end()) return 0;
  if (const auto* smaller = std::get_if<int32_t>(&it->second)) return *smaller;
  if (const auto* large = std::get_if<int64_t>(&it->second)) return *large;
  return 0;
}

const std::string* Text(const EncodableMap& map, const char* key) {
  const auto it = map.find(EncodableValue(key));
  return it == map.end() ? nullptr : std::get_if<std::string>(&it->second);
}

std::wstring TitleOf(HWND window) {
  std::wstring title(512, L'\0');
  const int length =
      ::GetWindowTextW(window, title.data(), static_cast<int>(title.size()));
  title.resize(length);
  return title;
}

// One step of auto-type: a text, a key with modifiers, or a pause.
struct Step {
  std::wstring text;
  WORD key = 0;
  int modifiers = 0;  // 1 shift, 2 control, 4 alt
  DWORD pause = 0;
};

void Press(std::vector<INPUT>* inputs, WORD key, bool up) {
  INPUT input = {};
  input.type = INPUT_KEYBOARD;
  input.ki.wVk = key;
  input.ki.wScan =
      static_cast<WORD>(::MapVirtualKeyW(key, MAPVK_VK_TO_VSC));
  input.ki.dwFlags = up ? KEYEVENTF_KEYUP : 0;
  switch (key) {
    case VK_LEFT:
    case VK_RIGHT:
    case VK_UP:
    case VK_DOWN:
    case VK_HOME:
    case VK_END:
    case VK_PRIOR:
    case VK_NEXT:
    case VK_INSERT:
    case VK_DELETE:
      input.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
  }
  inputs->push_back(input);
}

bool AnyModifierDown() {
  for (const int key : {VK_SHIFT, VK_CONTROL, VK_MENU, VK_LWIN, VK_RWIN}) {
    if (::GetAsyncKeyState(key) & 0x8000) return true;
  }
  return false;
}

void Send(std::vector<INPUT>* inputs) {
  ::SendInput(static_cast<UINT>(inputs->size()), inputs->data(),
              sizeof(INPUT));
  ::SecureZeroMemory(inputs->data(), inputs->size() * sizeof(INPUT));
  inputs->clear();
}

std::atomic<bool> typing{false};

void Type(HWND target, std::vector<Step> steps) {
  // The person may still hold the shortcut.
  for (int i = 0; i < 100 && AnyModifierDown(); i++) ::Sleep(20);
  std::vector<INPUT> inputs;
  bool go = !AnyModifierDown();
  for (auto& step : steps) {
    if (go && step.pause > 0) ::Sleep(step.pause);
    for (size_t i = 0; go && i < step.text.size(); i++) {
      // Never into a window that came up in the meantime.
      if (::GetForegroundWindow() != target) {
        go = false;
        break;
      }
      INPUT input = {};
      input.type = INPUT_KEYBOARD;
      input.ki.wScan = step.text[i];
      input.ki.dwFlags = KEYEVENTF_UNICODE;
      inputs.push_back(input);
      input.ki.dwFlags |= KEYEVENTF_KEYUP;
      inputs.push_back(input);
      Send(&inputs);
      ::Sleep(8);
    }
    if (go && step.key != 0) {
      if (::GetForegroundWindow() != target) {
        go = false;
      } else {
        if (step.modifiers & 2) Press(&inputs, VK_CONTROL, false);
        if (step.modifiers & 4) Press(&inputs, VK_MENU, false);
        if (step.modifiers & 1) Press(&inputs, VK_SHIFT, false);
        Press(&inputs, step.key, false);
        Press(&inputs, step.key, true);
        if (step.modifiers & 1) Press(&inputs, VK_SHIFT, true);
        if (step.modifiers & 4) Press(&inputs, VK_MENU, true);
        if (step.modifiers & 2) Press(&inputs, VK_CONTROL, true);
        Send(&inputs);
        ::Sleep(40);
      }
    }
    if (!step.text.empty()) {
      ::SecureZeroMemory(step.text.data(), step.text.size() * sizeof(wchar_t));
    }
  }
  typing = false;
}

}  // namespace

SystemBridge::SystemBridge(HWND window, flutter::FlutterEngine* engine)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      engine->messenger(), "com.passnest.app/system",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleCall(call, std::move(result));
      });
  ::WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION);
}

SystemBridge::~SystemBridge() {
  SetHotkey(false);
  ::WTSUnRegisterSessionNotification(window_);
  channel_->SetMethodCallHandler(nullptr);
}

void SystemBridge::HandleMessage(UINT message, WPARAM wparam, LPARAM) {
  if ((message == WM_WTSSESSION_CHANGE && wparam == WTS_SESSION_LOCK) ||
      (message == WM_POWERBROADCAST && wparam == PBT_APMSUSPEND)) {
    channel_->InvokeMethod("systemLocked", std::make_unique<Value>());
  } else if (message == WM_HOTKEY && wparam == kHotkeyId) {
    const HWND target = ::GetForegroundWindow();
    if (target == nullptr || target == window_) return;
    channel_->InvokeMethod(
        "autoType",
        std::make_unique<Value>(EncodableMap{
            {Value("window"), Value(reinterpret_cast<int64_t>(target))},
            {Value("title"), Value(Utf8(TitleOf(target)))},
        }));
  }
}

void SystemBridge::HandleCall(
    const flutter::MethodCall<Value>& call,
    std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto& name = call.method_name();
  if (name == "setScreenProtection") {
    const auto* on = std::get_if<bool>(call.arguments());
    const bool protect = on != nullptr && *on;
    BOOL done = ::SetWindowDisplayAffinity(
        window_, protect ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE);
    // Before Windows 10 2004, the window is black in captures instead.
    if (!done && protect) {
      done = ::SetWindowDisplayAffinity(window_, WDA_MONITOR);
    }
    result->Success(Value(done != FALSE));
  } else if (name == "copySecret") {
    const auto* text = std::get_if<std::string>(call.arguments());
    result->Success(Value(text != nullptr && CopySecret(Wide(*text))));
  } else if (name == "setHotkey") {
    const auto* on = std::get_if<bool>(call.arguments());
    result->Success(Value(SetHotkey(on != nullptr && *on)));
  } else if (name == "captureScreen") {
    result->Success(CaptureScreen());
  } else if (name == "windowBelow") {
    const HWND below = WindowBelow();
    if (below == nullptr) {
      result->Success();
      return;
    }
    result->Success(Value(EncodableMap{
        {Value("window"), Value(reinterpret_cast<int64_t>(below))},
        {Value("title"), Value(Utf8(TitleOf(below)))},
    }));
  } else if (name == "type") {
    const auto* map = std::get_if<EncodableMap>(call.arguments());
    if (map == nullptr) {
      result->Success(Value(false));
      return;
    }
    const auto it = map->find(Value("steps"));
    const auto* steps = it == map->end()
                            ? nullptr
                            : std::get_if<EncodableList>(&it->second);
    const HWND target = reinterpret_cast<HWND>(Number(*map, "window"));
    result->Success(Value(steps != nullptr && TypeInto(target, *steps)));
  } else {
    result->NotImplemented();
  }
}

bool SystemBridge::CopySecret(const std::wstring& text) {
  const size_t size = (text.size() + 1) * sizeof(wchar_t);
  const HGLOBAL memory = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (memory == nullptr) return false;
  void* target = ::GlobalLock(memory);
  if (target == nullptr) {
    ::GlobalFree(memory);
    return false;
  }
  ::memcpy(target, text.c_str(), size);
  ::GlobalUnlock(memory);
  if (!::OpenClipboard(window_)) {
    ::GlobalFree(memory);
    return false;
  }
  ::EmptyClipboard();
  const bool done = ::SetClipboardData(CF_UNICODETEXT, memory) != nullptr;
  if (!done) ::GlobalFree(memory);
  // Windows keeps an entry with these formats out of the clipboard history
  // and the cloud clipboard. Many clipboard managers respect the first one.
  for (const wchar_t* format :
       {L"ExcludeClipboardContentFromMonitorProcessing",
        L"CanIncludeInClipboardHistory", L"CanUploadToCloudClipboard"}) {
    const HGLOBAL zero = ::GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, 4);
    if (zero != nullptr &&
        ::SetClipboardData(::RegisterClipboardFormatW(format), zero) ==
            nullptr) {
      ::GlobalFree(zero);
    }
  }
  ::CloseClipboard();
  return done;
}

bool SystemBridge::SetHotkey(bool on) {
  if (on == hotkey_) return true;
  if (!on) {
    ::UnregisterHotKey(window_, kHotkeyId);
    hotkey_ = false;
    return true;
  }
  hotkey_ = ::RegisterHotKey(window_, kHotkeyId,
                             MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 'A') != 0;
  return hotkey_;
}

flutter::EncodableValue SystemBridge::CaptureScreen() {
  const int left = ::GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int top = ::GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int width = ::GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int height = ::GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (width <= 0 || height <= 0) return Value();
  const HDC screen = ::GetDC(nullptr);
  const HDC memory = ::CreateCompatibleDC(screen);
  const HBITMAP bitmap = ::CreateCompatibleBitmap(screen, width, height);
  const HGDIOBJ before = ::SelectObject(memory, bitmap);
  // The window of PASSNEST itself must not cover the code.
  const bool own = ::IsWindowVisible(window_) != FALSE;
  DWORD affinity = WDA_NONE;
  ::GetWindowDisplayAffinity(window_, &affinity);
  if (own) {
    ::SetWindowDisplayAffinity(window_, WDA_EXCLUDEFROMCAPTURE);
    ::Sleep(120);
  }
  ::BitBlt(memory, 0, 0, width, height, screen, left, top,
           SRCCOPY | CAPTUREBLT);
  if (own) ::SetWindowDisplayAffinity(window_, affinity);
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  std::vector<uint8_t> pixels(static_cast<size_t>(width) * height * 4);
  ::SelectObject(memory, before);
  const int lines = ::GetDIBits(memory, bitmap, 0, height, pixels.data(),
                                &info, DIB_RGB_COLORS);
  ::DeleteObject(bitmap);
  ::DeleteDC(memory);
  ::ReleaseDC(nullptr, screen);
  if (lines == 0) return Value();
  return Value(EncodableMap{
      {Value("width"), Value(width)},
      {Value("height"), Value(height)},
      {Value("pixels"), Value(std::move(pixels))},
  });
}

HWND SystemBridge::WindowBelow() const {
  for (HWND at = ::GetWindow(window_, GW_HWNDNEXT); at != nullptr;
       at = ::GetWindow(at, GW_HWNDNEXT)) {
    if (!::IsWindowVisible(at) || ::IsIconic(at) ||
        ::GetWindow(at, GW_OWNER) != nullptr ||
        ::GetWindowTextLengthW(at) == 0 ||
        (::GetWindowLongPtrW(at, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) != 0) {
      continue;
    }
    return at;
  }
  return nullptr;
}

bool SystemBridge::TypeInto(HWND target, const EncodableList& list) {
  if (!::IsWindow(target) || typing.exchange(true)) return false;
  std::vector<Step> steps;
  for (const auto& item : list) {
    const auto* map = std::get_if<EncodableMap>(&item);
    if (map == nullptr) continue;
    Step step;
    if (const auto* text = Text(*map, "text")) step.text = Wide(*text);
    step.key = static_cast<WORD>(Number(*map, "key"));
    step.modifiers = static_cast<int>(Number(*map, "modifiers"));
    const int64_t pause = Number(*map, "pause");
    step.pause = static_cast<DWORD>(pause < 0 ? 0 : pause > 10000 ? 10000
                                                                  : pause);
    steps.push_back(std::move(step));
  }
  ::SetForegroundWindow(target);
  for (int i = 0; i < 25 && ::GetForegroundWindow() != target; i++) {
    ::Sleep(20);
  }
  if (::GetForegroundWindow() != target) {
    typing = false;
    return false;
  }
  std::thread(Type, target, std::move(steps)).detach();
  return true;
}
