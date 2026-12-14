import 'dart:math';
import 'dart:typed_data';

/// Central cryptographically secure random source.
///
/// Every random value in PASSNEST (salts, nonces, data keys, generated
/// passwords, record identifiers) comes from here. `Random.secure()` is backed
/// by the platform CSPRNG (BCryptGenRandom on Windows, /dev/urandom on Android).
class SecureRandomSource {
  SecureRandomSource._();

  static final Random _random = Random.secure();

  /// 32-bit ceiling used by the rejection sampler.
  static const int _wordCeiling = 0x100000000;

  static Uint8List bytes(int length) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'must be >= 0');
    }
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  /// Uniform integer in [0, max) without modulo bias.
  ///
  /// Uses rejection sampling: values outside the largest multiple of [max]
  /// below 2^32 are discarded, so every remainder is equally likely.
  static int intBelow(int max) {
    if (max <= 0) {
      throw ArgumentError.value(max, 'max', 'must be > 0');
    }
    if (max == 1) {
      return 0;
    }
    if (max > _wordCeiling) {
      throw ArgumentError.value(max, 'max', 'must be <= 2^32');
    }
    final limit = _wordCeiling - (_wordCeiling % max);
    while (true) {
      final high = _random.nextInt(0x10000);
      final low = _random.nextInt(0x10000);
      final value = (high << 16) | low;
      if (value < limit) {
        return value % max;
      }
    }
  }

  /// Uniform integer in [min, maxInclusive].
  static int intInRange(int min, int maxInclusive) {
    if (maxInclusive < min) {
      throw ArgumentError('maxInclusive must be >= min');
    }
    return min + intBelow(maxInclusive - min + 1);
  }

  static bool boolValue() => intBelow(2) == 1;

  /// Cryptographically secure in-place Fisher-Yates shuffle.
  static void shuffle<T>(List<T> items) {
    for (var i = items.length - 1; i > 0; i--) {
      final j = intBelow(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }

  static String hex(int byteLength) {
    final buffer = StringBuffer();
    for (final byte in bytes(byteLength)) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
