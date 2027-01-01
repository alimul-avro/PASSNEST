import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models/app_settings.dart';
import '../core/security/safe_logger.dart';
import '../import/import_models.dart';

/// Plain-text preference storage for non-sensitive values only.
///
/// Contents: theme mode, timeouts, generator defaults, biometric preference,
/// last-backup timestamp and unlock throttling counters. No secret, key,
/// passphrase, record field or backup credential is ever written here.
class PreferencesStore {
  PreferencesStore(this._preferences);

  static const String _settingsKey = 'passnest.settings.v1';
  static const String _failedAttemptsKey = 'passnest.failedAttempts';
  static const String _lastAttemptAtKey = 'passnest.lastAttemptAt';
  static const String _lastBackupAtKey = 'passnest.lastBackupAt';
  static const String _onboardingCompletedKey = 'passnest.onboardingCompleted';
  static const String _importHistoryKey = 'passnest.importHistory.v1';
  static const String _allowedExtensionIdsKey = 'passnest.allowedExtensionIds';

  static const String _databasesKey = 'passnest.databases.v1';

  final SharedPreferences _preferences;

  /// Where the databases of this device are, newest first, as JSON.
  String? readDatabases() => _preferences.getString(_databasesKey);

  Future<void> writeDatabases(String json) async {
    await _preferences.setString(_databasesKey, json);
  }

  static Future<PreferencesStore> open() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesStore(prefs);
  }

  AppSettings readSettings() {
    final raw = _preferences.getString(_settingsKey);
    if (raw == null) {
      return const AppSettings();
    }
    try {
      return AppSettings.fromJson(jsonDecode(raw));
    } on FormatException {
      SafeLogger.debugEvent('settings_parse_failed');
      return const AppSettings();
    }
  }

  Future<void> writeSettings(AppSettings settings) async {
    await _preferences.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  int readFailedUnlockAttempts() =>
      _preferences.getInt(_failedAttemptsKey) ?? 0;

  Future<void> writeFailedUnlockAttempts(int attempts) async {
    if (attempts <= 0) {
      await _preferences.remove(_failedAttemptsKey);
    } else {
      await _preferences.setInt(_failedAttemptsKey, attempts);
    }
  }

  DateTime? readLastUnlockAttemptAt() {
    final millis = _preferences.getInt(_lastAttemptAtKey);
    if (millis == null) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  Future<void> writeLastUnlockAttemptAt(DateTime time) async {
    await _preferences.setInt(
        _lastAttemptAtKey, time.toUtc().millisecondsSinceEpoch);
  }

  DateTime? readLastBackupAt() {
    final millis = _preferences.getInt(_lastBackupAtKey);
    if (millis == null) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  Future<void> writeLastBackupAt(DateTime time) async {
    await _preferences.setInt(
        _lastBackupAtKey, time.toUtc().millisecondsSinceEpoch);
  }

  bool readOnboardingCompleted() =>
      _preferences.getBool(_onboardingCompletedKey) ?? false;

  Future<void> writeOnboardingCompleted(bool value) async {
    await _preferences.setBool(_onboardingCompletedKey, value);
  }

  /// Reads non-sensitive import audit metadata (timestamps, source format,
  /// basename, counts). Never contains passwords, usernames, or URLs.
  List<ImportHistoryEntry> readImportHistory() {
    final raw = _preferences.getString(_importHistoryKey);
    if (raw == null || raw.isEmpty) {
      return const <ImportHistoryEntry>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <ImportHistoryEntry>[];
      }
      return decoded
          .map(ImportHistoryEntry.fromJson)
          .whereType<ImportHistoryEntry>()
          .toList(growable: false);
    } on FormatException {
      SafeLogger.debugEvent('import_history_parse_failed');
      return const <ImportHistoryEntry>[];
    }
  }

  Future<void> addImportHistory(ImportHistoryEntry entry) async {
    final updated = <ImportHistoryEntry>[
      entry,
      ...readImportHistory(),
    ];
    final capped = updated.length > 25 ? updated.sublist(0, 25) : updated;
    await _preferences.setString(
      _importHistoryKey,
      jsonEncode(capped.map((e) => e.toJson()).toList(growable: false)),
    );
  }

  Future<void> clearImportHistory() async {
    await _preferences.remove(_importHistoryKey);
  }

  List<String> readAllowedExtensionIds() {
    return _preferences.getStringList(_allowedExtensionIdsKey) ??
        const <String>[];
  }

  Future<void> writeAllowedExtensionIds(List<String> ids) async {
    final clean = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    await _preferences.setStringList(_allowedExtensionIdsKey, clean);
  }

  Future<void> clearAll() async {
    await _preferences.remove(_settingsKey);
    await _preferences.remove(_failedAttemptsKey);
    await _preferences.remove(_lastAttemptAtKey);
    await _preferences.remove(_lastBackupAtKey);
    await _preferences.remove(_onboardingCompletedKey);
    await _preferences.remove(_importHistoryKey);
    await _preferences.remove(_allowedExtensionIdsKey);
  }
}
