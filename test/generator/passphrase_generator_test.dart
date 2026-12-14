import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/core/security/random_source.dart';
import 'package:passnest/domain/generator/passphrase_generator.dart';
import 'package:passnest/domain/generator/passphrase_wordlist.dart';

void main() {
  final generator = PassphraseGenerator();

  test('generates the requested number of words', () {
    for (final words in <int>[3, 5, 6, 12]) {
      final value = generator.generate(
        PassphraseOptions(
          wordCount: words,
          capitalize: false,
          includeNumber: false,
        ),
      );
      expect(value.split('-').length, words);
    }
  });

  test('uses only words from the bundled list', () {
    final value = generator.generate(
      const PassphraseOptions(
        wordCount: 8,
        capitalize: false,
        includeNumber: false,
      ),
    );
    for (final word in value.split('-')) {
      expect(kPassphraseWordList.contains(word), isTrue, reason: word);
    }
  });

  test('applies the chosen separator', () {
    for (final separator in <String>['-', ' ', '.', '_']) {
      final value = generator.generate(
        PassphraseOptions(
          wordCount: 4,
          separator: separator,
          capitalize: false,
          includeNumber: false,
        ),
      );
      expect(value.contains(separator), isTrue);
      expect(value.split(separator).length, 4);
    }
  });

  test('capitalises words when requested', () {
    final value = generator.generate(
      const PassphraseOptions(
        wordCount: 5,
        capitalize: true,
        includeNumber: false,
      ),
    );
    for (final word in value.split('-')) {
      expect(word[0], word[0].toUpperCase());
    }
  });

  test('appends a two-digit number when requested', () {
    final value = generator.generate(
      const PassphraseOptions(
        wordCount: 6,
        capitalize: false,
        includeNumber: true,
      ),
    );
    expect(RegExp(r'\d{2}').hasMatch(value), isTrue);
  });

  test('rejects invalid word counts and separators', () {
    expect(
        const PassphraseOptions(wordCount: 2).validationMessage(), isNotNull);
    expect(
        const PassphraseOptions(wordCount: 40).validationMessage(), isNotNull);
    expect(const PassphraseOptions(separator: '----').validationMessage(),
        isNotNull);
    expect(
      () => generator.generate(const PassphraseOptions(wordCount: 1)),
      throwsA(isA<ValidationException>()),
    );
  });

  test('reports entropy growth with more words', () {
    final five = generator.strength(const PassphraseOptions(wordCount: 5));
    final nine = generator.strength(const PassphraseOptions(wordCount: 9));
    expect(nine.entropyBits, greaterThan(five.entropyBits));
    expect(five.entropyBits, greaterThan(35));
    expect(generator.wordListSize, greaterThan(300));
  });

  test('word list is clean: unique, lowercase ASCII, no punctuation', () {
    expect(kPassphraseWordList.toSet().length, kPassphraseWordList.length);
    for (final word in kPassphraseWordList) {
      expect(RegExp(r'^[a-z]{3,12}$').hasMatch(word), isTrue, reason: word);
    }
  });

  test('word order is randomized in production mode', () {
    final values = <String>{
      for (var i = 0; i < 8; i++)
        generator.generate(
          const PassphraseOptions(
            wordCount: 6,
            capitalize: false,
            includeNumber: false,
          ),
        ),
    };
    expect(values.length, greaterThan(1));
  });

  test('an injected random source makes output repeatable', () {
    String generate() => PassphraseGenerator(random: SequenceRandomSource(3))
            .generate(const PassphraseOptions(
          wordCount: 5,
          capitalize: false,
          includeNumber: false,
        ));
    expect(generate(), generate());
  });
}
