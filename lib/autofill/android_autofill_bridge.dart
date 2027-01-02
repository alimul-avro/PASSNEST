import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/security/safe_logger.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_record.dart';
import 'autofill_models.dart';
import 'domain_matcher.dart';

@immutable
class AndroidAutofillStatus {
  const AndroidAutofillStatus({
    required this.supported,
    required this.enabled,
    required this.apiLevel,
  });

  static const AndroidAutofillStatus unavailable = AndroidAutofillStatus(
    supported: false,
    enabled: false,
    apiLevel: 0,
  );

  final bool supported;
  final bool enabled;
  final int apiLevel;
}

/// An app or browser that asks Android for a passkey.
@immutable
class AndroidPasskeyRequest {
  const AndroidPasskeyRequest({
    required this.isNew,
    required this.options,
    required this.packageName,
    required this.appOrigin,
    this.origin,
    this.clientDataHash,
  });

  static AndroidPasskeyRequest? of(Object? raw, String packageName) {
    if (raw is! Map) {
      return null;
    }
    return AndroidPasskeyRequest(
      isNew: raw['isNew'] == true,
      options: (jsonDecode('${raw['options']}') as Map).cast<String, Object?>(),
      packageName: packageName,
      appOrigin: '${raw['appOrigin']}',
      origin: raw['origin'] as String?,
      clientDataHash: raw['clientDataHash'] as Uint8List?,
    );
  }

  final bool isNew;
  final Map<String, Object?> options;
  final String packageName;
  final String appOrigin;

  /// The website, when a known browser asks for it.
  final String? origin;
  final Uint8List? clientDataHash;
}

@immutable
class PendingAndroidAutofillRequest {
  const PendingAndroidAutofillRequest({
    required this.requestId,
    required this.packageName,
    required this.displayTarget,
    this.webDomain,
    this.effectiveUrl,
    this.hasUsernameField = false,
    this.hasEmailField = false,
    this.hasPasswordField = false,
    this.preselectedRecordId,
    this.saveUsername = '',
    this.savePassword = '',
    this.passkey,
  });

  final AndroidPasskeyRequest? passkey;

  /// The login that the person typed, when Android asks to save it.
  final String saveUsername;
  final String savePassword;
  bool get isSave => savePassword.isNotEmpty;

  final String requestId;
  final String packageName;
  final String displayTarget;
  final String? webDomain;
  final String? effectiveUrl;
  final bool hasUsernameField;
  final bool hasEmailField;
  final bool hasPasswordField;
  final String? preselectedRecordId;

  AutofillQuery toQuery() => AutofillQuery(
        url: effectiveUrl,
        webDomain: webDomain,
        androidPackage: packageName,
      );
}

typedef AndroidCredentialResolver = AutofillCredential? Function(
  String recordId,
  String? url,
  String? androidPackage,
);

/// Bridge to the native Android Autofill Service (`PassNestAutofillService`).
///
/// Only non-secret match descriptors are synced to native memory while the
/// vault is unlocked; passwords remain inside the Dart [VaultSession] until
/// explicitly requested by user selection.
class AndroidAutofillBridge {
  AndroidAutofillBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.passnest.app/autofill');

  final MethodChannel _channel;
  bool _handlerBound = false;

  bool get isSupportedPlatform => !kIsWeb && Platform.isAndroid;

  void bindCredentialResolver(AndroidCredentialResolver resolver) {
    if (!isSupportedPlatform || _handlerBound) {
      return;
    }
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'resolveCredential') {
        final args = call.arguments;
        if (args is! Map) {
          return null;
        }
        final recordId = args['recordId']?.toString() ?? '';
        final url = args['url']?.toString();
        final pkg = args['androidPackage']?.toString();
        if (recordId.isEmpty) {
          return null;
        }
        final resolved = resolver(recordId, url, pkg);
        return resolved?.toJson();
      }
      return null;
    });
  }

  void unbind() {
    if (_handlerBound) {
      _channel.setMethodCallHandler(null);
      _handlerBound = false;
    }
  }

  Future<AndroidAutofillStatus> getStatus() async {
    if (!isSupportedPlatform) {
      return AndroidAutofillStatus.unavailable;
    }
    try {
      final raw = await _channel.invokeMethod<Object?>('getAutofillStatus');
      if (raw is! Map) {
        return AndroidAutofillStatus.unavailable;
      }
      return AndroidAutofillStatus(
        supported: raw['supported'] == true,
        enabled: raw['enabled'] == true,
        apiLevel: raw['apiLevel'] is int ? raw['apiLevel'] as int : 0,
      );
    } on PlatformException {
      return AndroidAutofillStatus.unavailable;
    } on MissingPluginException {
      return AndroidAutofillStatus.unavailable;
    }
  }

  /// Gives a passkey answer to Android, which closes this window.
  Future<void> completePasskey(String json) =>
      _channel.invokeMethod<void>('completePasskey', json);

  /// Where Android lets the person choose apps for passkeys.
  Future<bool> openPasskeySettings() async {
    try {
      return await _channel.invokeMethod<bool>('openPasskeySettings') == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAutofillSettings() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>('openAutofillSettings');
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// Syncs ONLY non-secret login descriptors (never passwords) so the Android
  /// Autofill dropdown can show matching accounts while the vault is unlocked.
  Future<void> syncUnlockedSummaries({
    required Iterable<VaultRecord> records,
    required Duration autoLockTimeout,
  }) async {
    if (!isSupportedPlatform) {
      return;
    }
    final items = <Map<String, Object?>>[];
    for (final record in records) {
      if (record.type != RecordType.login) {
        continue;
      }
      final website = record.valueOf('website').trim();
      final normalizedHost = DomainMatcher.normalizeHost(website);
      final regDomain = normalizedHost == null
          ? null
          : DomainMatcher.registrableDomain(normalizedHost);
      final packages = _collectAndroidPackages(record);
      items.add(<String, Object?>{
        'id': record.id,
        'title': record.title,
        'username': record.valueOf('username').trim(),
        'email': record.field('email')?.value.trim() ?? '',
        'website': website,
        'normalizedHost': normalizedHost,
        'registrableDomain': regDomain,
        'androidPackages': packages,
        'favorite': record.favorite,
      });
    }

    try {
      await _channel.invokeMethod<void>('syncSessionState', <String, Object?>{
        'unlocked': true,
        'autoLockTimeoutMs': autoLockTimeout.inMilliseconds,
        'items': items,
      });
    } catch (_) {
      SafeLogger.debugEvent('android_autofill_sync_skipped');
    }
  }

  Future<void> touchActivity(Duration autoLockTimeout) async {
    if (!isSupportedPlatform) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('touchActivity', <String, Object?>{
        'autoLockTimeoutMs': autoLockTimeout.inMilliseconds,
      });
    } catch (_) {
      // Ignore if platform channel is not attached (e.g. unit tests).
    }
  }

  Future<void> clearSessionState() async {
    if (!isSupportedPlatform) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('clearSessionState');
    } catch (_) {
      // Ignore if platform channel is not attached.
    }
  }

  Future<PendingAndroidAutofillRequest?> getPendingRequest() async {
    if (!isSupportedPlatform) {
      return null;
    }
    try {
      final raw = await _channel.invokeMethod<Object?>('getPendingRequest');
      if (raw is! Map) {
        return null;
      }
      final requestId = raw['requestId']?.toString() ?? '';
      if (requestId.isEmpty) {
        return null;
      }
      return PendingAndroidAutofillRequest(
        requestId: requestId,
        packageName: raw['packageName']?.toString() ?? '',
        displayTarget: raw['displayTarget']?.toString() ?? '',
        webDomain: raw['webDomain']?.toString(),
        effectiveUrl: raw['effectiveUrl']?.toString(),
        hasUsernameField: raw['hasUsernameField'] == true,
        hasEmailField: raw['hasEmailField'] == true,
        hasPasswordField: raw['hasPasswordField'] == true,
        preselectedRecordId: raw['preselectedRecordId']?.toString(),
        saveUsername: raw['saveUsername']?.toString() ?? '',
        savePassword: raw['savePassword']?.toString() ?? '',
        passkey: AndroidPasskeyRequest.of(
            raw['passkey'], raw['packageName']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> completeAutofill(AutofillCredential credential) async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final res = await _channel.invokeMethod<bool>(
        'completeAutofill',
        credential.toJson(),
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelAutofill() async {
    if (!isSupportedPlatform) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('cancelAutofill');
    } catch (_) {
      // Ignore.
    }
  }

  static List<String> _collectAndroidPackages(VaultRecord record) {
    final pkgs = <String>{};
    final fromWebsite =
        DomainMatcher.extractAndroidPackage(record.valueOf('website'));
    if (fromWebsite != null) {
      pkgs.add(fromWebsite);
    }
    for (final field in record.fields) {
      if (field.isSecret) {
        continue;
      }
      final val = field.value.trim();
      final fromUri = DomainMatcher.extractAndroidPackage(val);
      if (fromUri != null) {
        pkgs.add(fromUri);
      } else if ((field.key.toLowerCase() == 'androidpackage' ||
              field.label.toLowerCase().contains('package')) &&
          DomainMatcher.isValidAndroidPackage(val)) {
        pkgs.add(val);
      }
    }
    // Also map well-known official apps whose domain matches this login's website.
    final host = DomainMatcher.normalizeHost(record.valueOf('website'));
    if (host != null) {
      DomainMatcher.wellKnownAndroidPackages.forEach((pkg, domains) {
        for (final domain in domains) {
          if (DomainMatcher.matchHost(targetHost: domain, savedUrl: host)
              .isMatch) {
            pkgs.add(pkg);
            break;
          }
        }
      });
    }
    return pkgs.toList(growable: false);
  }
}
