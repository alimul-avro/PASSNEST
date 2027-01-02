import 'dart:async';

import '../application/auto_lock_service.dart';
import '../application/clipboard_service.dart';
import '../application/vault_controller.dart';
import '../application/vault_session.dart';
import '../data/preferences_store.dart';
import '../design/theme/theme_controller.dart';
import 'android_autofill_bridge.dart';
import 'autofill_matcher.dart';
import 'autofill_models.dart';
import 'windows_autofill_bridge.dart';

/// Coordinates Android Autofill Service and Windows Browser Extension IPC
/// with the live [VaultSession], [VaultController], and [AutoLockService].
class AutofillCoordinator {
  AutofillCoordinator({
    required VaultSession session,
    required VaultController vault,
    required AutoLockService autoLock,
    required SettingsController settings,
    required PreferencesStore preferences,
    required String appVersion,
    ClipboardService? clipboard,
    AndroidAutofillBridge? androidOverride,
    WindowsAutofillBridge? windowsOverride,
  })  : _session = session,
        _vault = vault,
        _autoLock = autoLock,
        _settings = settings,
        _clipboard = clipboard,
        android = androidOverride ?? AndroidAutofillBridge(),
        windows = windowsOverride ??
            WindowsAutofillBridge(
              session: session,
              vault: vault,
              autoLock: autoLock,
              preferences: preferences,
              appVersion: appVersion,
            );

  final VaultSession _session;
  final VaultController _vault;
  final AutoLockService _autoLock;
  final SettingsController _settings;
  final ClipboardService? _clipboard;

  final AndroidAutofillBridge android;
  final WindowsAutofillBridge windows;

  bool _started = false;

  void start() {
    if (_started) {
      return;
    }
    _started = true;
    _session.addListener(_onVaultChanged);
    _vault.addListener(_onVaultChanged);
    _settings.addListener(_onVaultChanged);

    android.bindCredentialResolver(_resolveAndroidCredential);
    windows.bind();
    _onVaultChanged();
  }

  void _onVaultChanged() {
    if (!_session.isUnlocked) {
      unawaited(android.clearSessionState());
      return;
    }
    unawaited(android.syncUnlockedSummaries(
      records: _vault.records,
      autoLockTimeout: _settings.settings.autoLockDuration,
    ));
  }

  AutofillCredential? _resolveAndroidCredential(
    String recordId,
    String? url,
    String? androidPackage,
  ) {
    // Enforce auto-lock before releasing any secret.
    unawaited(_autoLock.checkTimeout());
    if (!_session.isUnlocked) {
      return null;
    }
    final resolved = AutofillMatcher.resolveCredential(
      recordId: recordId,
      query: AutofillQuery(url: url, androidPackage: androidPackage),
      records: _session.requireDocument().records,
    );
    if (resolved != null) {
      _autoLock.registerActivity();
      if (resolved.otp.isNotEmpty) {
        unawaited(_clipboard?.copy(value: resolved.otp, sensitive: true));
      }
      unawaited(android.touchActivity(_settings.settings.autoLockDuration));
    }
    return resolved;
  }

  void dispose() {
    if (!_started) {
      return;
    }
    _started = false;
    _session.removeListener(_onVaultChanged);
    _vault.removeListener(_onVaultChanged);
    _settings.removeListener(_onVaultChanged);
    unawaited(android.clearSessionState());
    android.unbind();
    windows.unbind();
  }
}
