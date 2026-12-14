import '../security/secure_random.dart';

/// Random 128-bit identifiers, hex encoded. No timestamps, no counters, no
/// device identifiers, so records cannot be correlated across vaults.
class IdGenerator {
  const IdGenerator();

  static String newId() => SecureRandomSource.hex(16);

  String next() => newId();
}
