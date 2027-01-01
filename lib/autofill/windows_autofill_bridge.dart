import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../application/auto_lock_service.dart';
import '../application/vault_controller.dart';
import '../application/vault_session.dart';
import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../data/preferences_store.dart';
import '../domain/generator/password_generator.dart';
import '../domain/models/record_type.dart';

import 'autofill_matcher.dart';
import 'autofill_models.dart';
import 'domain_matcher.dart';
import 'login_saver.dart';
import 'passkey_service.dart';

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
    VaultController? vault,
    MethodChannel? channel,
  })  : _session = session,
        _vault = vault ?? VaultController(session: session),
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
  final VaultController _vault;
  late final PasskeyService passkeys = PasskeyService(
    session: _session,
    vault: _vault,
    focusWindow: focusDesktopWindow,
  );
  final AutoLockService _autoLock;
  final PreferencesStore _preferences;
  final String _appVersion;
  final MethodChannel _channel;
  bool _bound = false;

  /// When the extension of a browser last asked something.
  final ValueNotifier<DateTime?> lastContact = ValueNotifier<DateTime?>(null);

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

    lastContact.value = DateTime.now();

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
        final records = _session.requireDocument().records;
        var credential = AutofillMatcher.resolveCredential(
          recordId: recordId,
          query: AutofillQuery(url: url),
          records: records,
        );
        // Found with the search of the extension, which asked the person
        // whether it belongs to this website.
        if (credential == null && payload['confirmed'] == true) {
          final chosen = records
              .where((r) => r.id == recordId && r.type == RecordType.login)
              .firstOrNull;
          if (chosen != null) {
            credential =
                AutofillMatcher.credentialOf(chosen, records, normalizedHost);
          }
        }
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

      case 'search':
        if (!_session.isUnlocked) {
          return const <String, Object?>{
            'ok': false,
            'status': 'locked',
            'message': 'PASSNEST vault is locked.',
          };
        }
        final words = '${payload['text'] ?? ''}'
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .toList();
        if (words.isEmpty) {
          return const <String, Object?>{
            'ok': true,
            'results': <Object?>[],
          };
        }
        _autoLock.registerActivity();
        final own = AutofillMatcher.findMatches(
          query: AutofillQuery(url: '${payload['url'] ?? ''}'),
          records: _session.requireDocument().records,
        ).map((match) => match.record.id).toSet();
        return <String, Object?>{
          'ok': true,
          'results': <Object?>[
            for (final record in _session
                .requireDocument()
                .records
                .where((r) =>
                    r.type == RecordType.login &&
                    words.every(r.searchableText.contains))
                .take(20))
              <String, Object?>{
                'id': record.id,
                'title': record.title,
                'username': record.valueOf('username').trim(),
                'website':
                    DomainMatcher.normalizeHost(record.valueOf('website')) ??
                        '',
                'belongsHere': own.contains(record.id),
              },
          ],
        };

      case 'lock':
        await _autoLock.lockNow();
        return const <String, Object?>{'ok': true, 'status': 'locked'};

      case 'passkey_result':
        return passkeys.result('${payload['requestId']}');

      case 'passkey_cancel':
        passkeys.cancel('${payload['requestId']}');
        return const <String, Object?>{'ok': true};

      case 'get_code':
      case 'generate_password':
      case 'check_login':
      case 'save_login':
      case 'passkey_create':
      case 'passkey_get':
        try {
          return await _handleNewAction(action, payload);
        } on AppException catch (error) {
          return <String, Object?>{
            'ok': false,
            'status': 'error',
            'message': error.message,
          };
        }

      default:
        return const <String, Object?>{
          'ok': false,
          'status': 'invalid_action',
          'message': 'Unsupported autofill action.',
        };
    }
  }

  /// The longest user name or password that the browser may save.
  static const int _maxSavedLength = 4096;

  Future<Map<String, Object?>> _handleNewAction(
      String action, Map<String, Object?> payload) async {
    if (!_session.isUnlocked) {
      return const <String, Object?>{
        'ok': false,
        'status': 'locked',
        'message': 'PASSNEST vault is locked.',
      };
    }
    if (action == 'generate_password') {
      _autoLock.registerActivity();
      return <String, Object?>{
        'ok': true,
        'password':
            PasswordGenerator().generate(const PasswordGeneratorOptions()),
      };
    }
    final url = '${payload['url'] ?? ''}';
    final host = DomainMatcher.normalizeHost(url);
    final uri = Uri.tryParse(url);
    if (host == null || uri == null || !uri.scheme.startsWith('http')) {
      return const <String, Object?>{
        'ok': false,
        'status': 'unsupported_page',
        'message': 'This only works on websites.',
      };
    }
    if (action.startsWith('passkey_')) {
      final options = payload['options'];
      _autoLock.registerActivity();
      return passkeys.start(
        isNew: action == 'passkey_create',
        url: url,
        options: options is Map
            ? options.cast<String, Object?>()
            : <String, Object?>{},
      );
    }

    final matches = AutofillMatcher.findMatches(
      query: AutofillQuery(url: url),
      records: _session.requireDocument().records,
    );
    final recordId = '${payload['recordId'] ?? ''}';
    final chosen =
        matches.where((match) => match.record.id == recordId).firstOrNull;
    const mismatch = <String, Object?>{
      'ok': false,
      'status': 'domain_mismatch',
      'message': 'That login does not belong to this website.',
    };
    if (action == 'get_code') {
      if (chosen == null) {
        return mismatch;
      }
      final code = AutofillMatcher.codeOf(chosen.record);
      _autoLock.registerActivity();
      return code.isEmpty
          ? const <String, Object?>{
              'ok': false,
              'status': 'no_code',
              'message': 'That login has no one-time code.',
            }
          : <String, Object?>{
              'ok': true,
              'code': code,
              'title': chosen.record.title,
            };
    }

    final username = '${payload['username'] ?? ''}'.trim();
    final password = '${payload['password'] ?? ''}';
    if (password.isEmpty ||
        password.length > _maxSavedLength ||
        username.length > _maxSavedLength) {
      return const <String, Object?>{
        'ok': false,
        'status': 'invalid_request',
        'message': 'There is no password to save.',
      };
    }
    if (action == 'check_login') {
      final check = LoginSaver.check(
        query: AutofillQuery(url: url),
        records: _session.requireDocument().records,
        username: username,
        password: password,
      );
      return <String, Object?>{
        'ok': true,
        'status': switch (check.state) {
          LoginState.known => 'known',
          LoginState.changed => 'changed',
          LoginState.isNew => 'new',
        },
        'normalizedHost': host,
        if (check.state == LoginState.changed) ...<String, Object?>{
          'recordId': check.record!.id,
          'title': check.record!.title,
        },
      };
    }

    // save_login
    if (recordId.isNotEmpty) {
      if (chosen == null) {
        return mismatch;
      }
      await LoginSaver.update(_vault, chosen.record, password);
    } else {
      await LoginSaver.add(
        _vault,
        title: host.replaceFirst('www.', ''),
        website: uri.origin,
        username: username,
        password: password,
      );
    }
    _autoLock.registerActivity();
    return const <String, Object?>{'ok': true, 'status': 'saved'};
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
