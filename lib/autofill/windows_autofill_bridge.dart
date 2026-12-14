import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../application/auto_lock_service.dart';
import '../application/vault_session.dart';
import '../core/security/safe_logger.dart';
import '../data/preferences_store.dart';
import 'autofill_matcher.dart';
import 'autofill_models.dart';
import 'domain_matcher.dart';

@immutable
class WindowsNativeMessagingStatus {
  const WindowsNativeMessagingStatus({
    required this.pipeRunning,
    required this.nmhExists,
    required this.nmhPath,
    required this.edgeRegistered,
    required this.chromeRegistered,
    required this.braveRegistered,
    required this.firefoxRegistered,
  });

  static const WindowsNativeMessagingStatus unavailable =
      WindowsNativeMessagingStatus(
    pipeRunning: false,
    nmhExists: false,
    nmhPath: '',
    edgeRegistered: false,
    chromeRegistered: false,
    braveRegistered: false,
    firefoxRegistered: false,
  );

  final bool pipeRunning;
  final bool nmhExists;
  final String nmhPath;
  final bool edgeRegistered;
  final bool chromeRegistered;
  final bool braveRegistered;
  final bool firefoxRegistered;

  bool get anyBrowserRegistered =>
      edgeRegistered ||
      chromeRegistered ||
      braveRegistered ||
      firefoxRegistered;
}

/// Secure local IPC handler for the Windows PASSNEST browser extension.
///
/// Communicates exclusively through the Win32 current-user Named Pipe server
/// (`AutofillPipeServer` in `windows/runner/`) via MethodChannel. Zero HTTP
/// servers or network sockets exist.
class WindowsAutofillBridge {
  WindowsAutofillBridge({
    required VaultSession session,
    required AutoLockService autoLock,
    required PreferencesStore preferences,
    required String appVersion,
    MethodChannel? channel,
  })  : _session = session,
        _autoLock = autoLock,
        _preferences = preferences,
        _appVersion = appVersion,
        _channel =
            channel ?? const MethodChannel('com.passnest.app/windows_autofill');

  /// Deterministic Chromium extension ID derived from `browser_extension/manifest.json`.
  static const String defaultChromiumExtensionId =
      'nomhjoegmfigojflhcpfmaocmngfnibh';

  /// Official Firefox Gecko extension ID from `browser_extension/manifest.firefox.json`.
  static const String defaultFirefoxExtensionId =
      'passnest-autofill@passnest.local';

  static const Set<String> _allowedBrowserProcesses = <String>{
    'msedge.exe',
    'chrome.exe',
    'brave.exe',
    'firefox.exe',
    'opera.exe',
  };

  final VaultSession _session;
  final AutoLockService _autoLock;
  final PreferencesStore _preferences;
  final String _appVersion;
  final MethodChannel _channel;
  bool _bound = false;

  bool get isSupportedPlatform => !kIsWeb && Platform.isWindows;

  void bind() {
    if (!isSupportedPlatform || _bound) {
      return;
    }
    _bound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'handleIpcRequest') {
        final raw = call.arguments?.toString() ?? '';
        final response = await handleRawIpcJson(raw);
        return jsonEncode(response);
      }
      return null;
    });
  }

  void unbind() {
    if (_bound) {
      _channel.setMethodCallHandler(null);
      _bound = false;
    }
  }

  List<String> get allowedChromiumExtensionIds {
    final ids = <String>{
      defaultChromiumExtensionId,
      ..._preferences.readAllowedExtensionIds(),
    };
    return ids.toList(growable: false);
  }

  List<String> get allowedChromiumOrigins => allowedChromiumExtensionIds
      .map((id) => 'chrome-extension://$id/')
      .toList(growable: false);

  bool isOriginAuthorized(String callerOrigin) {
    final normalized = callerOrigin.trim().toLowerCase();
    if (normalized.isEmpty) {
      return false;
    }
    if (normalized == defaultFirefoxExtensionId) {
      return true;
    }
    for (final origin in allowedChromiumOrigins) {
      if (normalized == origin.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  /// Parses and processes a single JSON IPC envelope received over the Named Pipe.
  /// Exposed directly so unit & security tests can verify every branch.
  Future<Map<String, Object?>> handleRawIpcJson(String rawJson) async {
    Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      return const <String, Object?>{
        'ok': false,
        'status': 'invalid_json',
        'message': 'Malformed IPC request.',
      };
    }
    if (decoded is! Map) {
      return const <String, Object?>{
        'ok': false,
        'status': 'invalid_request',
        'message': 'Expected JSON object.',
      };
    }
    return handleEnvelope(decoded.cast<String, Object?>());
  }

  Future<Map<String, Object?>> handleEnvelope(
    Map<String, Object?> envelope,
  ) async {
    final callerOrigin = envelope['callerOrigin']?.toString() ?? '';
    final browserProcess =
        (envelope['browserProcess']?.toString() ?? '').toLowerCase();

    if (!isOriginAuthorized(callerOrigin)) {
      SafeLogger.securityEvent(
        'windows_autofill_rejected_origin',
        code: 'unauthorized_origin',
      );
      return const <String, Object?>{
        'ok': false,
        'status': 'unauthorized_origin',
        'message': 'This browser extension ID is not authorized by PASSNEST.',
      };
    }

    if (browserProcess.isNotEmpty &&
        !_allowedBrowserProcesses.contains(browserProcess)) {
      SafeLogger.securityEvent(
        'windows_autofill_rejected_process',
        code: 'unauthorized_browser',
      );
      return const <String, Object?>{
        'ok': false,
        'status': 'unauthorized_browser',
        'message':
            'Requests are only accepted from supported desktop browsers.',
      };
    }

    final rawPayload = envelope['payload'];
    if (rawPayload is! Map) {
      return const <String, Object?>{
        'ok': false,
        'status': 'invalid_payload',
        'message': 'Missing IPC payload.',
      };
    }
    final payload = rawPayload.cast<String, Object?>();
    final action = payload['action']?.toString() ?? '';

    // Always enforce auto-lock timeout before evaluating vault state.
    await _autoLock.checkTimeout();

    switch (action) {
      case 'ping':
      case 'status':
        return <String, Object?>{
          'ok': true,
          'status': _session.isUnlocked ? 'unlocked' : 'locked',
          'appVersion': _appVersion,
          'extensionVerified': true,
        };

      case 'focus_app':
        await focusDesktopWindow();
        return <String, Object?>{
          'ok': true,
          'status': _session.isUnlocked ? 'unlocked' : 'locked',
        };

      case 'list_matches':
        final url = payload['url']?.toString() ?? '';
        final normalizedHost = DomainMatcher.normalizeHost(url);
        if (normalizedHost == null) {
          return const <String, Object?>{
            'ok': false,
            'status': 'unsupported_page',
            'message':
                'Autofill is only supported on valid http/https websites.',
          };
        }
        if (!_session.isUnlocked) {
          return <String, Object?>{
            'ok': false,
            'status': 'locked',
            'normalizedHost': normalizedHost,
            'message': 'PASSNEST vault is locked.',
          };
        }
        final matches = AutofillMatcher.findMatches(
          query: AutofillQuery(url: url),
          records: _session.requireDocument().records,
        );
        SafeLogger.debugEvent('windows_autofill_list',
            fields: <String, Object?>{
              'count': matches.length,
            });
        return <String, Object?>{
          'ok': true,
          'status': 'unlocked',
          'normalizedHost': normalizedHost,
          'matches':
              matches.map((m) => m.toSummaryJson()).toList(growable: false),
        };

      case 'get_credential':
        final url = payload['url']?.toString() ?? '';
        final recordId = payload['recordId']?.toString() ?? '';
        final normalizedHost = DomainMatcher.normalizeHost(url);
        if (normalizedHost == null || recordId.isEmpty) {
          return const <String, Object?>{
            'ok': false,
            'status': 'invalid_request',
            'message': 'Missing website URL or record identifier.',
          };
        }
        if (!_session.isUnlocked) {
          return <String, Object?>{
            'ok': false,
            'status': 'locked',
            'normalizedHost': normalizedHost,
            'message': 'PASSNEST vault is locked.',
          };
        }
        final credential = AutofillMatcher.resolveCredential(
          recordId: recordId,
          query: AutofillQuery(url: url),
          records: _session.requireDocument().records,
        );
        if (credential == null) {
          SafeLogger.securityEvent(
            'windows_autofill_domain_mismatch',
            code: 'domain_mismatch',
          );
          return <String, Object?>{
            'ok': false,
            'status': 'domain_mismatch',
            'normalizedHost': normalizedHost,
            'message':
                'Selected credential does not match the active website domain.',
          };
        }
        _autoLock.registerActivity();
        SafeLogger.debugEvent('windows_autofill_filled');
        return <String, Object?>{
          'ok': true,
          'status': 'unlocked',
          'normalizedHost': normalizedHost,
          'credential': credential.toJson(),
        };

      default:
        return const <String, Object?>{
          'ok': false,
          'status': 'invalid_action',
          'message': 'Unsupported autofill action.',
        };
    }
  }

  Future<WindowsNativeMessagingStatus> getStatus() async {
    if (!isSupportedPlatform) {
      return WindowsNativeMessagingStatus.unavailable;
    }
    try {
      final raw = await _channel.invokeMethod<Object?>('getStatus');
      return _parseStatus(raw);
    } catch (_) {
      return WindowsNativeMessagingStatus.unavailable;
    }
  }

  Future<({bool ok, String? error, WindowsNativeMessagingStatus status})>
      registerNativeMessagingHosts({List<String>? extraExtensionIds}) async {
    if (!isSupportedPlatform) {
      return (
        ok: false,
        error: 'Native Messaging registration is only available on Windows.',
        status: WindowsNativeMessagingStatus.unavailable,
      );
    }
    if (extraExtensionIds != null) {
      await _preferences.writeAllowedExtensionIds(extraExtensionIds);
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'registerNativeMessagingHosts',
        <String, Object?>{
          'allowedOrigins': allowedChromiumOrigins,
          'firefoxExtensionId': defaultFirefoxExtensionId,
        },
      );
      if (raw is! Map) {
        return (
          ok: false,
          error: 'Unexpected response from Windows host.',
          status: WindowsNativeMessagingStatus.unavailable,
        );
      }
      return (
        ok: raw['ok'] == true,
        error: raw['error']?.toString(),
        status: _parseStatus(raw['status']),
      );
    } catch (error) {
      return (
        ok: false,
        error: 'Failed to register Native Messaging host.',
        status: WindowsNativeMessagingStatus.unavailable,
      );
    }
  }

  Future<({bool ok, WindowsNativeMessagingStatus status})>
      unregisterNativeMessagingHosts() async {
    if (!isSupportedPlatform) {
      return (ok: false, status: WindowsNativeMessagingStatus.unavailable);
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('unregisterNativeMessagingHosts');
      if (raw is! Map) {
        return (ok: false, status: WindowsNativeMessagingStatus.unavailable);
      }
      return (
        ok: raw['ok'] == true,
        status: _parseStatus(raw['status']),
      );
    } catch (_) {
      return (ok: false, status: WindowsNativeMessagingStatus.unavailable);
    }
  }

  Future<void> focusDesktopWindow() async {
    if (!isSupportedPlatform) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('focusWindow');
    } catch (_) {
      // Ignore if channel unavailable.
    }
  }

  static WindowsNativeMessagingStatus _parseStatus(Object? raw) {
    if (raw is! Map) {
      return WindowsNativeMessagingStatus.unavailable;
    }
    return WindowsNativeMessagingStatus(
      pipeRunning: raw['pipeRunning'] == true,
      nmhExists: raw['nmhExists'] == true,
      nmhPath: raw['nmhPath']?.toString() ?? '',
      edgeRegistered: raw['edgeRegistered'] == true,
      chromeRegistered: raw['chromeRegistered'] == true,
      braveRegistered: raw['braveRegistered'] == true,
      firefoxRegistered: raw['firefoxRegistered'] == true,
    );
  }
}
