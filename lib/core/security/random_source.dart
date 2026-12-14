import 'dart:math';
import 'dart:typed_data';

import '../security/secure_random.dart';

/// Abstraction over randomness so generators can be tested deterministically
/// while production code always uses the platform CSPRNG.
abstract class RandomSource {
  int intBelow(int max);

  void shuffle<T>(List<T> items);
}

/// Production implementation backed by [SecureRandomSource].
class SecureRandomAdapter implements RandomSource {
  const SecureRandomAdapter();

  @override
  int intBelow(int max) => SecureRandomSource.intBelow(max);

  @override
  void shuffle<T>(List<T> items) => SecureRandomSource.shuffle<T>(items);
}

/// Deterministic source for unit tests only. It is never referenced by
/// application code; production wiring always uses [SecureRandomAdapter].
class SequenceRandomSource implements RandomSource {
  SequenceRandomSource(int seed) : _random = Random(seed);

  final Random _random;

  @override
  int intBelow(int max) {
    if (max <= 0) {
      throw ArgumentError.value(max, 'max', 'must be > 0');
    }
    return _random.nextInt(max);
  }

  @override
  void shuffle<T>(List<T> items) {
    for (var i = items.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }
}

/// Exposed for completeness: converts bytes to a hex string.
String bytesToHex(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
