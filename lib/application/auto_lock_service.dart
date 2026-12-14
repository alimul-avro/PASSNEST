import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/security/safe_logger.dart';
import '../design/theme/theme_controller.dart';
import 'vault_session.dart';

/// Automatic locking.
///
/// Three independent triggers:
///  1. Inactivity: a one-second ticker compares the last recorded activity with
///     the configured timeout.
///  2. Backgrounding: the app locks when it is hidden or paused if the user
///     enabled "lock when the app goes to the background".
///  3. Elapsed-time on resume: if the app was suspended longer than the
///     timeout, it locks even if the background trigger is disabled.
///
/// About the Windows session lock: PASSNEST does not install a native
/// WTSSessionNotification hook. Instead, locking the Windows session causes the
/// app to lose the foreground and stop running its ticker; on resume the
/// elapsed-wall-clock check above locks the vault. This covers the same
/// security outcome (no unlocked vault after a session lock or sleep) using
/// supported Flutter lifecycle signals only. This limitation is documented in
/// SECURITY_IMPLEMENTATION_NOTES.md.
class AutoLockService with WidgetsBindingObserver {
  AutoLockService({
    required VaultSession session,
    required SettingsController settings,
    DateTime Function()? clock,
  })  : _session = session,
        _settings = settings,
        _clock = clock ?? DateTime.now;

  final VaultSession _session;
  final SettingsController _settings;
  final DateTime Function() _clock;

  Timer? _ticker;
  DateTime? _backgroundedAt;
  bool _started = false;
  bool _lockedByLifecycle = false;

  bool get lockedByLifecycle => _lockedByLifecycle;

  void start() {
    if (_started) {
      return;
    }
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _ticker =
        Timer.periodic(const Duration(seconds: 1), (_) => _checkInactivity());
  }

  void registerActivity() {
    _session.markActivity();
  }

  /// Evaluates inactivity timeout immediately (used by autofill IPC and
  /// platform services before releasing credentials).
  Future<void> checkTimeout() async {
    _checkInactivity();
  }

  /// Manual lock from the UI or the lock shortcut.
  Future<void> lockNow() async {
    _lockedByLifecycle = false;
    _session.lock();
    SafeLogger.securityEvent('vault_locked_manually');
  }

  void _checkInactivity() {
    if (!_session.isUnlocked) {
      return;
    }
    final last = _session.lastActivity;
    if (last == null) {
      return;
    }
    final timeout = _settings.settings.autoLockDuration;
    if (_clock().difference(last) >= timeout) {
      _session.lock();
      SafeLogger.securityEvent('vault_locked_inactivity');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _backgroundedAt = _clock();
        if (_session.isUnlocked && _settings.settings.lockOnBackground) {
          _lockedByLifecycle = true;
          _session.lock();
          SafeLogger.securityEvent('vault_locked_background');
        }
        break;
      case AppLifecycleState.resumed:
        final backgrounded = _backgroundedAt;
        _backgroundedAt = null;
        if (backgrounded != null &&
            _session.isUnlocked &&
            _clock().difference(backgrounded) >=
                _settings.settings.autoLockDuration) {
          _lockedByLifecycle = true;
          _session.lock();
          SafeLogger.securityEvent('vault_locked_on_resume');
        }
        if (_session.isUnlocked) {
          _session.markActivity();
        }
        break;
      case AppLifecycleState.inactive:
        // Focus loss (for example an open dialog on Windows) is not a lock
        // trigger on its own; inactivity and backgrounding cover that.
        break;
    }
  }

  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      _started = false;
    }
  }
}
