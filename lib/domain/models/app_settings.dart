import 'package:flutter/foundation.dart';

/// User-selectable theme mode.
enum AppThemeMode {
  system,
  light,
  dark;

  static AppThemeMode fromName(Object? value) {
    if (value is String) {
      for (final mode in AppThemeMode.values) {
        if (mode.name == value) {
          return mode;
        }
      }
    }
    return AppThemeMode.system;
  }

  String get label {
    switch (this) {
      case AppThemeMode.system:
        return 'System default';
      case AppThemeMode.light:
        return 'Light';
      case AppThemeMode.dark:
        return 'Dark';
    }
  }
}

/// Timeouts offered for auto-lock. 0 means "lock as soon as the app leaves the
/// foreground", which is handled by [lockOnBackground].
const List<int> kAutoLockMinuteOptions = <int>[1, 5, 10, 15, 30, 60];

/// Timeouts offered for clipboard clearing. 0 disables automatic clearing.
const List<int> kClipboardSecondOptions = <int>[0, 15, 30, 60, 120];

/// Non-sensitive application settings.
///
/// This object is persisted in plain text (SharedPreferences) on purpose: it
/// must never contain a passphrase, key, secret value or backup credential.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.autoLockMinutes = 5,
    this.lockOnBackground = true,
    this.clipboardClearSeconds = 30,
    this.biometricUnlockEnabled = false,
    this.generatorLength = 20,
    this.generatorUppercase = true,
    this.generatorLowercase = true,
    this.generatorDigits = true,
    this.generatorSymbols = true,
    this.generatorAvoidAmbiguous = true,
    this.generatorExcludedCharacters = '',
    this.passphraseWords = 6,
    this.passphraseSeparator = '-',
    this.passphraseCapitalize = true,
    this.passphraseIncludeNumber = true,
    this.localSync = false,
    this.keepConnected = true,
    this.deviceName = '',
    this.screenProtection = true,
    this.lockOnSystemLock = true,
    this.autoTypeShortcut = false,
  });

  final AppThemeMode themeMode;
  final int autoLockMinutes;
  final bool lockOnBackground;
  final int clipboardClearSeconds;
  final bool biometricUnlockEnabled;
  final int generatorLength;
  final bool generatorUppercase;
  final bool generatorLowercase;
  final bool generatorDigits;
  final bool generatorSymbols;
  final bool generatorAvoidAmbiguous;
  final String generatorExcludedCharacters;
  final int passphraseWords;
  final String passphraseSeparator;
  final bool passphraseCapitalize;
  final bool passphraseIncludeNumber;

  /// Sync with paired devices on the same network. Off until switched on.
  final bool localSync;

  /// Local sync goes on while no window is open.
  final bool keepConnected;

  /// What other devices see. Empty for the name of the system.
  final String deviceName;

  /// Hides the window from screenshots and screen sharing on Windows.
  final bool screenProtection;
  final bool lockOnSystemLock;
  final bool autoTypeShortcut;

  Duration get autoLockDuration => Duration(minutes: autoLockMinutes);

  Duration get clipboardClearDuration =>
      Duration(seconds: clipboardClearSeconds);

  AppSettings copyWith({
    AppThemeMode? themeMode,
    int? autoLockMinutes,
    bool? lockOnBackground,
    int? clipboardClearSeconds,
    bool? biometricUnlockEnabled,
    int? generatorLength,
    bool? generatorUppercase,
    bool? generatorLowercase,
    bool? generatorDigits,
    bool? generatorSymbols,
    bool? generatorAvoidAmbiguous,
    String? generatorExcludedCharacters,
    int? passphraseWords,
    String? passphraseSeparator,
    bool? passphraseCapitalize,
    bool? passphraseIncludeNumber,
    bool? localSync,
    bool? keepConnected,
    String? deviceName,
    bool? screenProtection,
    bool? lockOnSystemLock,
    bool? autoTypeShortcut,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      lockOnBackground: lockOnBackground ?? this.lockOnBackground,
      clipboardClearSeconds:
          clipboardClearSeconds ?? this.clipboardClearSeconds,
      biometricUnlockEnabled:
          biometricUnlockEnabled ?? this.biometricUnlockEnabled,
      generatorLength: generatorLength ?? this.generatorLength,
      generatorUppercase: generatorUppercase ?? this.generatorUppercase,
      generatorLowercase: generatorLowercase ?? this.generatorLowercase,
      generatorDigits: generatorDigits ?? this.generatorDigits,
      generatorSymbols: generatorSymbols ?? this.generatorSymbols,
      generatorAvoidAmbiguous:
          generatorAvoidAmbiguous ?? this.generatorAvoidAmbiguous,
      generatorExcludedCharacters:
          generatorExcludedCharacters ?? this.generatorExcludedCharacters,
      passphraseWords: passphraseWords ?? this.passphraseWords,
      passphraseSeparator: passphraseSeparator ?? this.passphraseSeparator,
      passphraseCapitalize: passphraseCapitalize ?? this.passphraseCapitalize,
      passphraseIncludeNumber:
          passphraseIncludeNumber ?? this.passphraseIncludeNumber,
      localSync: localSync ?? this.localSync,
      keepConnected: keepConnected ?? this.keepConnected,
      deviceName: deviceName ?? this.deviceName,
      screenProtection: screenProtection ?? this.screenProtection,
      lockOnSystemLock: lockOnSystemLock ?? this.lockOnSystemLock,
      autoTypeShortcut: autoTypeShortcut ?? this.autoTypeShortcut,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'themeMode': themeMode.name,
        'autoLockMinutes': autoLockMinutes,
        'lockOnBackground': lockOnBackground,
        'clipboardClearSeconds': clipboardClearSeconds,
        'biometricUnlockEnabled': biometricUnlockEnabled,
        'generatorLength': generatorLength,
        'generatorUppercase': generatorUppercase,
        'generatorLowercase': generatorLowercase,
        'generatorDigits': generatorDigits,
        'generatorSymbols': generatorSymbols,
        'generatorAvoidAmbiguous': generatorAvoidAmbiguous,
        'generatorExcludedCharacters': generatorExcludedCharacters,
        'passphraseWords': passphraseWords,
        'passphraseSeparator': passphraseSeparator,
        'passphraseCapitalize': passphraseCapitalize,
        'passphraseIncludeNumber': passphraseIncludeNumber,
        'localSync': localSync,
        'keepConnected': keepConnected,
        'deviceName': deviceName,
        'screenProtection': screenProtection,
        'lockOnSystemLock': lockOnSystemLock,
        'autoTypeShortcut': autoTypeShortcut,
      };

  /// Tolerant parser: unknown or out-of-range values fall back to defaults so a
  /// corrupted preference file can never prevent the app from starting.
  factory AppSettings.fromJson(Object? raw) {
    const fallback = AppSettings();
    if (raw is! Map) {
      return fallback;
    }

    int intValue(String key, int min, int max, int defaultValue) {
      final value = raw[key];
      if (value is int && value >= min && value <= max) {
        return value;
      }
      return defaultValue;
    }

    bool boolValue(String key, bool defaultValue) {
      final value = raw[key];
      return value is bool ? value : defaultValue;
    }

    String stringValue(String key, String defaultValue, {int maxLength = 32}) {
      final value = raw[key];
      if (value is String && value.length <= maxLength) {
        return value;
      }
      return defaultValue;
    }

    return AppSettings(
      themeMode: AppThemeMode.fromName(raw['themeMode']),
      autoLockMinutes:
          intValue('autoLockMinutes', 1, 240, fallback.autoLockMinutes),
      lockOnBackground:
          boolValue('lockOnBackground', fallback.lockOnBackground),
      clipboardClearSeconds: intValue(
          'clipboardClearSeconds', 0, 600, fallback.clipboardClearSeconds),
      biometricUnlockEnabled:
          boolValue('biometricUnlockEnabled', fallback.biometricUnlockEnabled),
      generatorLength:
          intValue('generatorLength', 8, 128, fallback.generatorLength),
      generatorUppercase:
          boolValue('generatorUppercase', fallback.generatorUppercase),
      generatorLowercase:
          boolValue('generatorLowercase', fallback.generatorLowercase),
      generatorDigits: boolValue('generatorDigits', fallback.generatorDigits),
      generatorSymbols:
          boolValue('generatorSymbols', fallback.generatorSymbols),
      generatorAvoidAmbiguous: boolValue(
          'generatorAvoidAmbiguous', fallback.generatorAvoidAmbiguous),
      generatorExcludedCharacters: stringValue(
        'generatorExcludedCharacters',
        fallback.generatorExcludedCharacters,
        maxLength: 128,
      ),
      passphraseWords:
          intValue('passphraseWords', 3, 12, fallback.passphraseWords),
      passphraseSeparator: stringValue(
        'passphraseSeparator',
        fallback.passphraseSeparator,
        maxLength: 3,
      ),
      passphraseCapitalize:
          boolValue('passphraseCapitalize', fallback.passphraseCapitalize),
      passphraseIncludeNumber: boolValue(
          'passphraseIncludeNumber', fallback.passphraseIncludeNumber),
      localSync: boolValue('localSync', fallback.localSync),
      keepConnected: boolValue('keepConnected', fallback.keepConnected),
      deviceName: stringValue('deviceName', fallback.deviceName, maxLength: 40),
      screenProtection:
          boolValue('screenProtection', fallback.screenProtection),
      lockOnSystemLock:
          boolValue('lockOnSystemLock', fallback.lockOnSystemLock),
      autoTypeShortcut:
          boolValue('autoTypeShortcut', fallback.autoTypeShortcut),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.themeMode == themeMode &&
      other.autoLockMinutes == autoLockMinutes &&
      other.lockOnBackground == lockOnBackground &&
      other.clipboardClearSeconds == clipboardClearSeconds &&
      other.biometricUnlockEnabled == biometricUnlockEnabled &&
      other.generatorLength == generatorLength &&
      other.generatorUppercase == generatorUppercase &&
      other.generatorLowercase == generatorLowercase &&
      other.generatorDigits == generatorDigits &&
      other.generatorSymbols == generatorSymbols &&
      other.generatorAvoidAmbiguous == generatorAvoidAmbiguous &&
      other.generatorExcludedCharacters == generatorExcludedCharacters &&
      other.passphraseWords == passphraseWords &&
      other.passphraseSeparator == passphraseSeparator &&
      other.passphraseCapitalize == passphraseCapitalize &&
      other.passphraseIncludeNumber == passphraseIncludeNumber &&
      other.localSync == localSync &&
      other.keepConnected == keepConnected &&
      other.deviceName == deviceName &&
      other.screenProtection == screenProtection &&
      other.lockOnSystemLock == lockOnSystemLock &&
      other.autoTypeShortcut == autoTypeShortcut;

  @override
  int get hashCode => Object.hash(
        themeMode,
        autoLockMinutes,
        lockOnBackground,
        clipboardClearSeconds,
        biometricUnlockEnabled,
        generatorLength,
        generatorUppercase,
        generatorLowercase,
        generatorDigits,
        generatorSymbols,
        generatorAvoidAmbiguous,
        generatorExcludedCharacters,
        passphraseWords,
        passphraseSeparator,
        passphraseCapitalize,
        passphraseIncludeNumber,
        localSync,
        keepConnected,
        deviceName,
        Object.hash(screenProtection, lockOnSystemLock, autoTypeShortcut),
      );
}
