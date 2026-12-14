import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/core/security/random_source.dart';
import 'package:passnest/domain/generator/password_generator.dart';

void main() {
  final generator = PasswordGenerator();

  test('honours the requested length', () {
    for (final length in <int>[8, 12, 20, 32, 64]) {
      final value = generator.generate(
        PasswordGeneratorOptions(length: length),
      );
      expect(value.length, length);
    }
  });

  test('contains at least one character from every selected class', () {
    for (var attempt = 0; attempt < 25; attempt++) {
      final value =
          generator.generate(const PasswordGeneratorOptions(length: 12));
      expect(value.contains(RegExp(r'[A-Z]')), isTrue, reason: value);
      expect(value.contains(RegExp(r'[a-z]')), isTrue, reason: value);
      expect(value.contains(RegExp(r'[0-9]')), isTrue, reason: value);
      expect(
        value.contains(RegExp(r'[!@#$%^&*()\-_=+\[\]{};:,.?/]')),
        isTrue,
        reason: value,
      );
    }
  });

  test('respects disabled character classes', () {
    const options = PasswordGeneratorOptions(
      length: 40,
      useUppercase: false,
      useSymbols: false,
      useDigits: false,
    );
    final value = generator.generate(options);
    expect(value.contains(RegExp(r'[A-Z]')), isFalse);
    expect(value.contains(RegExp(r'[0-9]')), isFalse);
    expect(value.contains(RegExp(r'[a-z]')), isTrue);
  });

  test('never emits excluded characters', () {
    const options = PasswordGeneratorOptions(
      length: 60,
      excludedCharacters: 'aeiou13579',
    );
    for (var attempt = 0; attempt < 15; attempt++) {
      final value = generator.generate(options);
      for (final character in 'aeiou13579'.split('')) {
        expect(value.contains(character), isFalse,
            reason: 'found "$character" in $value');
      }
    }
  });

  test('never emits ambiguous characters when avoidance is on', () {
    const options = PasswordGeneratorOptions(length: 64, avoidAmbiguous: true);
    for (var attempt = 0; attempt < 15; attempt++) {
      final value = generator.generate(options);
      for (final character in '0OoIl1|'.split('')) {
        expect(value.contains(character), isFalse);
      }
    }
  });

  test('can emit ambiguous characters when avoidance is off', () {
    const options = PasswordGeneratorOptions(
      length: 64,
      avoidAmbiguous: false,
      useSymbols: false,
      useUppercase: false,
      useLowercase: false,
    );
    expect(generator.generate(options).contains('0'), isTrue);
  });

  test('rejects an impossible configuration', () {
    const options = PasswordGeneratorOptions(
      length: 4,
      useUppercase: false,
      useLowercase: false,
      useDigits: true,
      useSymbols: true,
      customCharacters: '~',
    );
    expect(options.validationMessage(), isNotNull);
    expect(
        () => generator.generate(options), throwsA(isA<ValidationException>()));
  });

  test('rejects a configuration where every character is excluded', () {
    const options = PasswordGeneratorOptions(
      useUppercase: false,
      useLowercase: false,
      useDigits: true,
      useSymbols: false,
      excludedCharacters: '0123456789',
    );
    expect(options.activePools(), isEmpty);
    expect(
        options.validationMessage(), contains('No characters are available'));
  });

  test('rejects a length outside the supported range', () {
    expect(
      const PasswordGeneratorOptions(length: 4).validationMessage(),
      isNotNull,
    );
    expect(
      const PasswordGeneratorOptions(length: 200).validationMessage(),
      isNotNull,
    );
  });

  test('a five-class configuration still observes the length minimum', () {
    // Four classes plus a custom set would need five characters, but the global
    // minimum length is higher, so the length rule is the one reported.
    const options = PasswordGeneratorOptions(
      length: 4,
      customCharacters: '~',
    );
    expect(options.activePools().length, 5);
    expect(options.validationMessage(), contains('at least 8'));
  });

  test('supports custom character sets', () {
    const options = PasswordGeneratorOptions(
      length: 30,
      useUppercase: false,
      useLowercase: false,
      useDigits: false,
      useSymbols: false,
      customCharacters: 'XYZ',
    );
    final value = generator.generate(options);
    expect(value.length, 30);
    expect(RegExp(r'^[XYZ]+$').hasMatch(value), isTrue);
  });

  test('generates several independent values', () {
    final values = generator.generateMany(
      const PasswordGeneratorOptions(length: 16),
      5,
    );
    expect(values.length, 5);
    expect(values.toSet().length, 5);
    expect(
        () => generator.generateMany(
              const PasswordGeneratorOptions(),
              0,
            ),
        throwsA(isA<ValidationException>()));
  });

  test('is deterministic with a fixed random source (test double only)', () {
    final a = PasswordGenerator(random: SequenceRandomSource(7))
        .generate(const PasswordGeneratorOptions(length: 20));
    final b = PasswordGenerator(random: SequenceRandomSource(7))
        .generate(const PasswordGeneratorOptions(length: 20));
    expect(a, b);
  });

  test('produces a different value on each call in production mode', () {
    final values = <String>{
      for (var i = 0; i < 10; i++)
        generator.generate(const PasswordGeneratorOptions(length: 24)),
    };
    expect(values.length, 10);
  });
}
