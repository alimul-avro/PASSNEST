import '../../core/errors/app_exception.dart';
import '../../core/security/random_source.dart';
import 'passphrase_wordlist.dart';
import 'password_strength.dart';

/// Passphrase configuration.
class PassphraseOptions {
  const PassphraseOptions({
    this.wordCount = 6,
    this.separator = '-',
    this.capitalize = true,
    this.includeNumber = true,
  });

  static const int minWords = 3;
  static const int maxWords = 12;

  final int wordCount;
  final String separator;
  final bool capitalize;
  final bool includeNumber;

  String? validationMessage() {
    if (wordCount < minWords || wordCount > maxWords) {
      return 'Choose between $minWords and $maxWords words.';
    }
    if (separator.length > 3) {
      return 'Use a separator of at most 3 characters.';
    }
    return null;
  }

  PassphraseOptions copyWith({
    int? wordCount,
    String? separator,
    bool? capitalize,
    bool? includeNumber,
  }) {
    return PassphraseOptions(
      wordCount: wordCount ?? this.wordCount,
      separator: separator ?? this.separator,
      capitalize: capitalize ?? this.capitalize,
      includeNumber: includeNumber ?? this.includeNumber,
    );
  }
}

/// Memorable passphrase generation from a bundled word list.
///
/// Words are selected independently and uniformly from [kPassphraseWordList].
/// The optional number is a two-digit suffix on a randomly chosen word, which
/// keeps the phrase readable while adding roughly 6.6 bits.
class PassphraseGenerator {
  PassphraseGenerator({
    RandomSource? random,
    List<String>? wordList,
  })  : _random = random ?? const SecureRandomAdapter(),
        _wordList = wordList ?? kPassphraseWordList;

  final RandomSource _random;
  final List<String> _wordList;

  int get wordListSize => _wordList.length;

  String generate(PassphraseOptions options) {
    final error = options.validationMessage();
    if (error != null) {
      throw ValidationException(error);
    }
    if (_wordList.isEmpty) {
      throw const InternalException('The passphrase word list is empty.');
    }

    final words = <String>[];
    for (var i = 0; i < options.wordCount; i++) {
      var word = _wordList[_random.intBelow(_wordList.length)];
      if (options.capitalize) {
        word = word.substring(0, 1).toUpperCase() + word.substring(1);
      }
      words.add(word);
    }

    if (options.includeNumber) {
      final index = _random.intBelow(words.length);
      final number = _random.intBelow(100).toString().padLeft(2, '0');
      words[index] = '${words[index]}$number';
    }

    return words.join(options.separator);
  }

  PasswordStrengthResult strength(PassphraseOptions options) {
    return PasswordStrength.evaluatePassphrase(
      wordCount: options.wordCount,
      wordListSize: _wordList.length,
      includesNumber: options.includeNumber,
    );
  }
}
