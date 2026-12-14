import 'dart:math';

/// Five-level strength scale used by the generator and password health checks.
enum StrengthLevel {
  veryWeak,
  weak,
  fair,
  strong,
  excellent;

  String get label {
    switch (this) {
      case StrengthLevel.veryWeak:
        return 'Very weak';
      case StrengthLevel.weak:
        return 'Weak';
      case StrengthLevel.fair:
        return 'Fair';
      case StrengthLevel.strong:
        return 'Strong';
      case StrengthLevel.excellent:
        return 'Excellent';
    }
  }
}

class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.score,
    required this.level,
    required this.entropyBits,
    required this.suggestions,
  });

  /// Normalized 0.0–1.0 value used by the meter.
  final double score;
  final StrengthLevel level;

  /// Estimated entropy in bits, assuming an attacker who knows the pattern.
  final double entropyBits;
  final List<String> suggestions;

  String get summary => '${level.label} · ~${entropyBits.round()} bits';
}

/// Offline password strength estimation.
///
/// This is a deliberately conservative heuristic, not a zxcvbn replacement:
/// it estimates the search space from the character classes actually used,
/// then applies penalties for patterns that reduce real-world entropy
/// (repeats, sequences, years, keyboard runs). It never sends the password
/// anywhere.
class PasswordStrength {
  const PasswordStrength._();

  static const String _symbols = r'!@#$%^&*()-_=+[]{};:,.?/|~';
  static const List<String> _commonPasswords = <String>[
    'password',
    'passw0rd',
    '123456',
    '12345678',
    '123456789',
    'qwerty',
    'azerty',
    'letmein',
    'welcome',
    'admin',
    'iloveyou',
    'monkey',
    'dragon',
    'football',
    'abc123',
    'trustno1',
    'master',
    'sunshine',
    'princess',
    'shadow',
    'superman',
    'michael',
    'login',
  ];

  static double _poolSize(String password) {
    var pool = 0;
    if (password.contains(RegExp(r'[a-z]'))) {
      pool += 26;
    }
    if (password.contains(RegExp(r'[A-Z]'))) {
      pool += 26;
    }
    if (password.contains(RegExp(r'[0-9]'))) {
      pool += 10;
    }
    if (password.codeUnits.any((code) => _symbols.codeUnits.contains(code))) {
      pool += _symbols.length;
    }
    if (password.codeUnits.any((code) => code > 126)) {
      pool += 60;
    }
    return pool.toDouble();
  }

  static double _penalty(String password) {
    var penalty = 0.0;
    final lower = password.toLowerCase();

    for (final common in _commonPasswords) {
      if (lower.contains(common)) {
        penalty += 22;
      }
    }

    // Repeats: "aaaa", "1111".
    var run = 1;
    for (var i = 1; i < password.length; i++) {
      if (password[i] == password[i - 1]) {
        run++;
        if (run >= 3) {
          penalty += 1.5;
        }
      } else {
        run = 1;
      }
    }

    // Ascending/descending sequences: "abcd", "9876".
    var sequence = 1;
    for (var i = 1; i < password.length; i++) {
      final delta = password.codeUnitAt(i) - password.codeUnitAt(i - 1);
      if (delta == 1 || delta == -1) {
        sequence++;
        if (sequence >= 3) {
          penalty += 1.5;
        }
      } else {
        sequence = 1;
      }
    }

    // Keyboard runs.
    for (final run in <String>['qwerty', 'asdf', 'zxcv', '1234', 'poiuy']) {
      if (lower.contains(run)) {
        penalty += 12;
      }
    }

    // Four-digit years.
    if (RegExp(r'(19|20)\d{2}').hasMatch(password)) {
      penalty += 6;
    }

    if (password.length < 8) {
      penalty += 10;
    }
    return penalty;
  }

  static StrengthLevel _levelFor(double score) {
    if (score >= 0.85) {
      return StrengthLevel.excellent;
    }
    if (score >= 0.65) {
      return StrengthLevel.strong;
    }
    if (score >= 0.45) {
      return StrengthLevel.fair;
    }
    if (score >= 0.25) {
      return StrengthLevel.weak;
    }
    return StrengthLevel.veryWeak;
  }

  static PasswordStrengthResult evaluate(String password) {
    if (password.isEmpty) {
      return const PasswordStrengthResult(
        score: 0,
        level: StrengthLevel.veryWeak,
        entropyBits: 0,
        suggestions: <String>['Enter or generate a password.'],
      );
    }

    final pool = _poolSize(password);
    final rawEntropy = password.length * (log(pool <= 1 ? 2 : pool) / ln2);
    final entropy = max(0.0, rawEntropy - _penalty(password));

    // 0 bits -> 0.0, 100 bits -> 1.0 with a mild curve so the meter moves
    // visibly for the ranges people actually use.
    final score = (entropy / 100).clamp(0.0, 1.0);
    final suggestions = <String>[];
    if (password.length < 12) {
      suggestions.add('Use at least 12 characters.');
    }
    if (!password.contains(RegExp(r'[A-Z]'))) {
      suggestions.add('Add uppercase letters.');
    }
    if (!password.contains(RegExp(r'[a-z]'))) {
      suggestions.add('Add lowercase letters.');
    }
    if (!password.contains(RegExp(r'[0-9]'))) {
      suggestions.add('Add numbers.');
    }
    if (!password.codeUnits.any((code) => _symbols.codeUnits.contains(code))) {
      suggestions.add('Add symbols.');
    }
    if (suggestions.isEmpty && score < 0.85) {
      suggestions.add('Longer is stronger: add a few more characters.');
    }

    return PasswordStrengthResult(
      score: score,
      level: _levelFor(score),
      entropyBits: entropy,
      suggestions: suggestions,
    );
  }

  /// Estimates the strength of a passphrase given its word count and the size
  /// of the word list used to build it.
  static PasswordStrengthResult evaluatePassphrase({
    required int wordCount,
    required int wordListSize,
    bool includesNumber = false,
  }) {
    if (wordCount <= 0 || wordListSize <= 1) {
      return const PasswordStrengthResult(
        score: 0,
        level: StrengthLevel.veryWeak,
        entropyBits: 0,
        suggestions: <String>['Add more words.'],
      );
    }
    final perWord = log(wordListSize.toDouble()) / ln2;
    var entropy = wordCount * perWord;
    if (includesNumber) {
      entropy += log(100) / ln2;
    }
    final score = (entropy / 100).clamp(0.0, 1.0);
    final suggestions = <String>[];
    if (wordCount < 5) {
      suggestions.add('Use at least 5 words.');
    }
    if (suggestions.isEmpty && score < 0.85) {
      suggestions.add('One or two more words make it much stronger.');
    }
    return PasswordStrengthResult(
      score: score,
      level: _levelFor(score),
      entropyBits: entropy,
      suggestions: suggestions,
    );
  }
}
