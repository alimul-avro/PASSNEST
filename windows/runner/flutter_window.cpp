#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "updater.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  autofill_pipe_server_ = std::make_unique<AutofillPipeServer>(
      GetHandle(), flutter_controller_->engine());
  autofill_pipe_server_->Start();
  system_bridge_ = std::make_unique<SystemBridge>(
      GetHandle(), flutter_controller_->engine());

  // Windows starts it with --hidden. The icon in the tray shows the window.
  const bool hidden = ::wcsstr(::GetCommandLineW(), L" --hidden") != nullptr;
  if (hidden) system_bridge_->StartHidden();
  flutter_controller_->engine()->SetNextFrameCallback([this, hidden]() {
    if (!hidden) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (autofill_pipe_server_) {
    autofill_pipe_server_->Stop();
    autofill_pipe_server_ = nullptr;
  }
  system_bridge_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (system_bridge_ && system_bridge_->HandleMessage(message, wparam, lparam)) {
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
    if (message == WM_CLOSE &&
        update::AskBeforeClose(hwnd, flutter_controller_->engine()->messenger())) {
      return 0;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_PASSNEST_AUTOFILL_REQUEST:
      if (autofill_pipe_server_) {
        autofill_pipe_server_->ProcessPendingUiRequests();
      }
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
