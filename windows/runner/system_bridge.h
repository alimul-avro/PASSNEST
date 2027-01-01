#ifndef RUNNER_SYSTEM_BRIDGE_H_
#define RUNNER_SYSTEM_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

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

  // Called for every message of the window.
  void HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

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

  HWND window_;
  bool hotkey_ = false;
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
};

#endif  // RUNNER_SYSTEM_BRIDGE_H_
