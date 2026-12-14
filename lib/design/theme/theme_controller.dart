import 'package:flutter/material.dart';

import '../../data/preferences_store.dart';
import '../../domain/models/app_settings.dart';

/// Owns the active [AppSettings] and exposes the theme mode to MaterialApp.
class SettingsController extends ChangeNotifier {
  SettingsController(this._preferences)
      : _settings = _preferences.readSettings();

  final PreferencesStore _preferences;
  AppSettings _settings;

  AppSettings get settings => _settings;

  ThemeMode get themeMode {
    switch (_settings.themeMode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
    }
  }

  Future<void> update(AppSettings next) async {
    if (next == _settings) {
      return;
    }
    _settings = next;
    notifyListeners();
    await _preferences.writeSettings(next);
  }

  Future<void> setThemeMode(AppThemeMode mode) =>
      update(_settings.copyWith(themeMode: mode));

  Future<void> setAutoLockMinutes(int minutes) =>
      update(_settings.copyWith(autoLockMinutes: minutes));

  Future<void> setLockOnBackground(bool value) =>
      update(_settings.copyWith(lockOnBackground: value));

  Future<void> setClipboardClearSeconds(int seconds) =>
      update(_settings.copyWith(clipboardClearSeconds: seconds));

  Future<void> setBiometricUnlockEnabled(bool value) =>
      update(_settings.copyWith(biometricUnlockEnabled: value));

  Future<void> setGeneratorDefaults(AppSettings updated) => update(updated);

  DateTime? get lastBackupAt => _preferences.readLastBackupAt();

  Future<void> markBackupCompleted(DateTime time) async {
    await _preferences.writeLastBackupAt(time);
    notifyListeners();
  }
}
