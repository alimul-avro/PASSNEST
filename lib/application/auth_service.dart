import 'dart:math';

import '../core/errors/app_exception.dart';
import '../core/utils/validators.dart';
import '../data/preferences_store.dart';
import '../domain/generator/password_strength.dart';

/// Result of assessing a master passphrase before it is used.
class PassphraseAssessment {
  const PassphraseAssessment({
    this.blockingError,
    required this.strength,
    required this.warnings,
  });

  /// Hard requirement that prevents vault creation.
  final String? blockingError;

  final PasswordStrengthResult strength;

  /// Advisory messages. They never block, but they are always shown.
  final List<String> warnings;

  bool get isValid => blockingError == null;
}

/// Master passphrase policy plus unlock throttling.
///
/// PASSNEST cannot verify a passphrase without attempting decryption, so this
/// service deliberately contains no password store and no reset mechanism.
class AuthService {
  AuthService({required PreferencesStore preferences})
      : _preferences = preferences;

  static const int warningThreshold = 3;

  final PreferencesStore _preferences;

  static const Set<String> _veryCommon = <String>{
    'password',
    'password1',
    'passw0rd',
    'qwerty',
    'letmein',
    'welcome',
    'admin',
    'iloveyou',
    'trustno1',
    '12345678',
    '123456789',
    'correcthorsebatterystaple',
  };

  PassphraseAssessment assess(String passphrase) {
    final strength = PasswordStrength.evaluate(passphrase);
    final warnings = <String>[];
    if (_veryCommon.contains(passphrase.toLowerCase())) {
      warnings.add(
          'This passphrase is one of the most commonly used. Choose something unique.');
    }
    if (strength.level == StrengthLevel.veryWeak ||
        strength.level == StrengthLevel.weak) {
      warnings.add(
          'This is weak for a master passphrase. A passphrase of several words is stronger and easier to remember.');
    }
    if (passphrase.trim() != passphrase) {
      warnings.add('Leading or trailing spaces are easy to mistype.');
    }
    return PassphraseAssessment(
      blockingError: Validators.masterPassphrase(passphrase),
      strength: strength,
      warnings: warnings,
    );
  }

  /// Throws when too many failed attempts happened recently.
  Future<void> enforceThrottle() async {
    final attempts = _preferences.readFailedUnlockAttempts();
    if (attempts < warningThreshold) {
      return;
    }
    final last = _preferences.readLastUnlockAttemptAt();
    if (last == null) {
      return;
    }
    final required = _cooldownFor(attempts);
    final elapsed = DateTime.now().toUtc().difference(last);
    if (elapsed < required) {
      final remaining = required - elapsed;
      throw AppException(
        AppErrorCode.invalidPassphrase,
        'Too many failed attempts. Try again in ${remaining.inSeconds + 1} seconds.',
      );
    }
  }

  Duration _cooldownFor(int attempts) {
    final exponent = min(attempts - warningThreshold, 5);
    return Duration(seconds: 1 << exponent);
  }

  Future<void> recordFailure() async {
    final attempts = _preferences.readFailedUnlockAttempts() + 1;
    await _preferences.writeFailedUnlockAttempts(attempts);
    await _preferences.writeLastUnlockAttemptAt(DateTime.now().toUtc());
  }

  Future<void> recordSuccess() async {
    await _preferences.writeFailedUnlockAttempts(0);
    await _preferences.writeLastUnlockAttemptAt(DateTime.now().toUtc());
  }

  int get failedAttempts => _preferences.readFailedUnlockAttempts();

  /// The UI uses this to show how long the cooldown still lasts.
  Duration? remainingCooldown() {
    final attempts = _preferences.readFailedUnlockAttempts();
    if (attempts < warningThreshold) {
      return null;
    }
    final last = _preferences.readLastUnlockAttemptAt();
    if (last == null) {
      return null;
    }
    final required = _cooldownFor(attempts);
    final elapsed = DateTime.now().toUtc().difference(last);
    return elapsed >= required ? null : required - elapsed;
  }
}
