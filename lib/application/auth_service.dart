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

  /// The waits after the third wrong passphrase and each one after it, like a
  /// locked iPhone. They survive a restart.
  static const List<Duration> waits = <Duration>[
    Duration(seconds: 5),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(hours: 1),
  ];

  /// Runs since the last failure in this run of the app. Unlike the clock of
  /// the device, nobody can set it forward.
  Stopwatch? _sinceFailure;

  /// Throws when too many failed attempts happened recently.
  Future<void> enforceThrottle() async {
    final remaining = remainingCooldown();
    if (remaining != null) {
      throw AppException(
        AppErrorCode.invalidPassphrase,
        'Too many failed attempts. Try again in ${describe(remaining)}.',
      );
    }
  }

  static String describe(Duration wait) {
    final seconds = wait.inSeconds + 1;
    if (seconds < 120) {
      return '$seconds seconds';
    }
    return '${(seconds / 60).ceil()} minutes';
  }

  /// Also called before an attempt, so that ending the app doesn't undo it.
  Future<void> recordFailure() async {
    final attempts = _preferences.readFailedUnlockAttempts() + 1;
    _sinceFailure = Stopwatch()..start();
    await _preferences.writeFailedUnlockAttempts(attempts);
    await _preferences.writeLastUnlockAttemptAt(DateTime.now().toUtc());
  }

  /// The attempt ended for another reason, such as an unreadable file.
  Future<void> takeBackFailure() => _preferences.writeFailedUnlockAttempts(
      max(0, _preferences.readFailedUnlockAttempts() - 1));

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
    final required = waits[min(attempts - warningThreshold, waits.length - 1)];
    final elapsed =
        _sinceFailure?.elapsed ?? DateTime.now().toUtc().difference(last);
    if (elapsed >= required) {
      return null;
    }
    // A clock that was set back must not lock the owner out for longer.
    return elapsed.isNegative ? required : required - elapsed;
  }
}
