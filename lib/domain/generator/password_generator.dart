import '../../core/errors/app_exception.dart';
import '../../core/security/random_source.dart';

/// Character pools used by the password generator.
class CharacterPools {
  const CharacterPools._();

  static const String uppercase = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String lowercase = 'abcdefghijklmnopqrstuvwxyz';
  static const String digits = '0123456789';
  static const String symbols = r'!@#$%^&*()-_=+[]{};:,.?/';

  /// Characters that are easy to confuse when read aloud or typed by hand.
  static const String ambiguous = '0OoIl1|`\'"';

  static const List<String> all = <String>[
    uppercase,
    lowercase,
    digits,
    symbols,
  ];
}

/// Immutable generator configuration.
class PasswordGeneratorOptions {
  const PasswordGeneratorOptions({
    this.length = 20,
    this.useUppercase = true,
    this.useLowercase = true,
    this.useDigits = true,
    this.useSymbols = true,
    this.avoidAmbiguous = true,
    this.excludedCharacters = '',
    this.customCharacters = '',
  });

  static const int minLength = 8;
  static const int maxLength = 128;

  final int length;
  final bool useUppercase;
  final bool useLowercase;
  final bool useDigits;
  final bool useSymbols;
  final bool avoidAmbiguous;
  final String excludedCharacters;
  final String customCharacters;

  bool get hasAnySelectedSet =>
      useUppercase || useLowercase || useDigits || useSymbols;

  Set<String> get _excludedSet {
    final excluded = <String>{};
    for (final rune in excludedCharacters.runes) {
      excluded.add(String.fromCharCode(rune));
    }
    if (avoidAmbiguous) {
      for (final rune in CharacterPools.ambiguous.runes) {
        excluded.add(String.fromCharCode(rune));
      }
    }
    return excluded;
  }

  String _filter(String source) {
    final excluded = _excludedSet;
    final buffer = StringBuffer();
    for (final rune in source.runes) {
      final character = String.fromCharCode(rune);
      if (!excluded.contains(character)) {
        buffer.write(character);
      }
    }
    return buffer.toString();
  }

  /// Pools that remain non-empty after applying exclusions, in a stable order.
  /// Every pool yields at least one character in a generated password.
  List<String> activePools() {
    final pools = <String>[];
    if (useUppercase) {
      final pool = _filter(CharacterPools.uppercase);
      if (pool.isNotEmpty) {
        pools.add(pool);
      }
    }
    if (useLowercase) {
      final pool = _filter(CharacterPools.lowercase);
      if (pool.isNotEmpty) {
        pools.add(pool);
      }
    }
    if (useDigits) {
      final pool = _filter(CharacterPools.digits);
      if (pool.isNotEmpty) {
        pools.add(pool);
      }
    }
    if (useSymbols) {
      final pool = _filter(CharacterPools.symbols);
      if (pool.isNotEmpty) {
        pools.add(pool);
      }
    }
    final custom = _filter(customCharacters);
    if (custom.isNotEmpty) {
      pools.add(custom);
    }
    return pools;
  }

  String get combinedPool => activePools().join();

  /// Returns a clear, user-facing message when the configuration cannot
  /// produce a password that honours every requirement.
  String? validationMessage() {
    if (length < minLength) {
      return 'Use at least $minLength characters.';
    }
    if (length > maxLength) {
      return 'Use at most $maxLength characters.';
    }
    if (!hasAnySelectedSet && customCharacters.isEmpty) {
      return 'Select at least one character type.';
    }
    final pools = activePools();
    if (pools.isEmpty) {
      return 'No characters are available. Re-enable a character type or remove some exclusions.';
    }
    return null;
  }

  bool get isValid => validationMessage() == null;

  PasswordGeneratorOptions copyWith({
    int? length,
    bool? useUppercase,
    bool? useLowercase,
    bool? useDigits,
    bool? useSymbols,
    bool? avoidAmbiguous,
    String? excludedCharacters,
    String? customCharacters,
  }) {
    return PasswordGeneratorOptions(
      length: length ?? this.length,
      useUppercase: useUppercase ?? this.useUppercase,
      useLowercase: useLowercase ?? this.useLowercase,
      useDigits: useDigits ?? this.useDigits,
      useSymbols: useSymbols ?? this.useSymbols,
      avoidAmbiguous: avoidAmbiguous ?? this.avoidAmbiguous,
      excludedCharacters: excludedCharacters ?? this.excludedCharacters,
      customCharacters: customCharacters ?? this.customCharacters,
    );
  }
}

/// Random password generation.
///
/// Guarantees:
///  * Every selected character type appears at least once.
///  * Every character is drawn uniformly (modulo-bias-free sampler).
///  * The final order is shuffled with the same unbiased sampler, so the
///    guaranteed characters are not always in the first positions.
///  * Excluded and ambiguous characters never appear.
class PasswordGenerator {
  PasswordGenerator({RandomSource? random})
      : _random = random ?? const SecureRandomAdapter();

  final RandomSource _random;

  String generate(PasswordGeneratorOptions options) {
    final error = options.validationMessage();
    if (error != null) {
      throw ValidationException(error);
    }
    final pools = options.activePools();
    final combined = pools.join();
    final characters = <String>[];

    for (final pool in pools) {
      characters.add(pool[_random.intBelow(pool.length)]);
    }
    while (characters.length < options.length) {
      characters.add(combined[_random.intBelow(combined.length)]);
    }
    _random.shuffle(characters);
    return characters.join();
  }

  /// Generates several independent passwords in one pass, useful for the
  /// multi-result view in the generator screen.
  List<String> generateMany(PasswordGeneratorOptions options, int count) {
    if (count < 1 || count > 20) {
      throw const ValidationException('Choose between 1 and 20 passwords.');
    }
    return List<String>.generate(count, (_) => generate(options),
        growable: false);
  }
}
