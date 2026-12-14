#ifndef RUNNER_AUTOFILL_PIPE_SERVER_H_
#define RUNNER_AUTOFILL_PIPE_SERVER_H_

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <atomic>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>

constexpr UINT WM_PASSNEST_AUTOFILL_REQUEST = WM_APP + 101;

// Hosts a current-user-only Windows Named Pipe for the PASSNEST Native
// Messaging Host (passnest_nmh.exe) and bridges requests safely onto the
// Flutter UI thread via MethodChannel("com.passnest.app/windows_autofill").
class AutofillPipeServer {
 public:
  AutofillPipeServer(HWND hwnd, flutter::FlutterEngine* engine);
  ~AutofillPipeServer();

  bool Start();
  void Stop();

  // Must be called on the UI thread when WM_PASSNEST_AUTOFILL_REQUEST arrives.
  void ProcessPendingUiRequests();

 private:
  struct PendingRequest {
    std::string raw_json;
    std::string response_json;
    bool completed = false;
    std::mutex mutex;
    std::condition_variable cv;
  };

  void SetupMethodChannel();
  void PipeWorkerLoop();
  std::string HandlePipeMessage(const std::string& raw_json);
  bool GenerateAndWriteSessionToken();
  void DeleteSessionTokenFile();
  std::wstring ResolveNmhPath() const;
  std::wstring ResolveAppDataDir() const;
  std::wstring BuildPipeName() const;
  std::wstring GetCurrentUserSidString() const;

  bool RegisterNativeMessagingHosts(
      const std::vector<std::string>& allowed_origins,
      const std::string& firefox_extension_id,
      std::string* error_out);
  bool UnregisterNativeMessagingHosts();
  flutter::EncodableMap QueryNativeMessagingStatus() const;

  HWND hwnd_;
  flutter::FlutterEngine* engine_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::wstring pipe_name_;
  std::wstring user_sid_;
  std::wstring token_file_path_;
  std::string session_token_;

  std::atomic<bool> running_{false};
  std::thread worker_thread_;

  std::mutex queue_mutex_;
  std::queue<std::shared_ptr<PendingRequest>> ui_queue_;
};

#endif  // RUNNER_AUTOFILL_PIPE_SERVER_H_
