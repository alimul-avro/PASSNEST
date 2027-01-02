#ifndef RUNNER_SYSTEM_BRIDGE_H_
#define RUNNER_SYSTEM_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// The parts of Windows that PASSNEST needs and Flutter doesn't offer: keeping
// the window out of screenshots, copying secrets past the clipboard history,
// auto-type with its global shortcut, reading a QR code from the screen, and
// knowing when Windows is locked or goes to sleep.
class SystemBridge {
 public:
  SystemBridge(HWND window, flutter::FlutterEngine* engine);
  ~SystemBridge();

  SystemBridge(const SystemBridge&) = delete;
  SystemBridge& operator=(const SystemBridge&) = delete;

  // Called for every message of the window. Returns true when nothing else
  // may handle it.
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // After a start without a window. The icon is the only way to it then.
  void StartHidden() { SetTray(L"Locked"); }

  // Shows the window of a PASSNEST that already runs from the same file.
  static bool ShowRunning();

 private:
  using Value = flutter::EncodableValue;

  void HandleCall(const flutter::MethodCall<Value>& call,
                  std::unique_ptr<flutter::MethodResult<Value>> result);
  bool CopySecret(const std::wstring& text);
  bool SetHotkey(bool on);
  Value CaptureScreen();
  // The window that was in use before this one, or null.
  HWND WindowBelow() const;
  bool TypeInto(HWND target, const flutter::EncodableList& steps);
  // Keeps an icon in the tray that says [text], or removes it when empty.
  void SetTray(const std::wstring& text);
  void UpdateTray(DWORD action);
  void TrayMenu();
  void ShowWindowAgain();

  HWND window_;
  bool hotkey_ = false;
  bool quitting_ = false;
  std::wstring tray_;
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
};

#endif  // RUNNER_SYSTEM_BRIDGE_H_
