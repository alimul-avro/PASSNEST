import 'dart:async';

import 'package:flutter/services.dart';

import '../core/platform/system_bridge.dart';
import '../design/theme/theme_controller.dart';

/// Clipboard handling with best-effort automatic clearing.
///
/// Honest limitation (also stated in the UI): once a value is on the system
/// clipboard, PASSNEST cannot guarantee removal from third-party clipboard
/// managers, keyboard utilities or cloud clipboard history. We clear our own
/// copied value when the timer expires and only if the clipboard still contains
/// exactly what we put there, so we never destroy unrelated user data.
class ClipboardService {
  ClipboardService({required SettingsController settings})
      : _settings = settings;

  final SettingsController _settings;
  Timer? _clearTimer;
  String? _pendingValue;
  DateTime? _pendingSince;

  /// Whether a sensitive value is currently waiting to be cleared.
  bool get hasPendingClear => _pendingValue != null;

  Duration get pendingRemaining {
    final since = _pendingSince;
    if (since == null) {
      return Duration.zero;
    }
    final elapsed = DateTime.now().difference(since);
    final total = _settings.settings.clipboardClearDuration;
    return elapsed >= total ? Duration.zero : total - elapsed;
  }

  Future<void> copy({
    required String value,
    bool sensitive = false,
    String? label,
  }) async {
    if (value.isEmpty) {
      return;
    }
    if (!sensitive || !await SystemBridge.instance.copySecret(value)) {
      await Clipboard.setData(ClipboardData(text: value));
    }
    _clearTimer?.cancel();
    _pendingValue = null;
    _pendingSince = null;
    if (!sensitive) {
      return;
    }
    final seconds = _settings.settings.clipboardClearSeconds;
    if (seconds <= 0) {
      return;
    }
    _pendingValue = value;
    _pendingSince = DateTime.now();
    _clearTimer = Timer(Duration(seconds: seconds), () {
      unawaited(clearIfPending());
    });
  }

  /// Clears the clipboard only when it still holds the value we copied.
  Future<bool> clearIfPending() async {
    final value = _pendingValue;
    _clearTimer?.cancel();
    _clearTimer = null;
    _pendingValue = null;
    _pendingSince = null;
    if (value == null) {
      return false;
    }
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text != value) {
        return false;
      }
      await Clipboard.setData(const ClipboardData(text: ''));
      return true;
    } catch (_) {
      // Some platforms restrict reading the clipboard in the background.
      // Clearing is best effort; we report false rather than claiming success.
      return false;
    }
  }

  /// Immediate clear used when the vault locks.
  Future<void> clearNow() => clearIfPending();

  void dispose() {
    _clearTimer?.cancel();
    _clearTimer = null;
    _pendingValue = null;
  }
}
