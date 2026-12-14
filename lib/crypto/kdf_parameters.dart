import 'dart:convert';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import 'crypto_constants.dart';

/// Key-derivation parameters stored next to the ciphertext.
///
/// These values are authenticated as part of the file's associated data, so an
/// attacker cannot downgrade the KDF cost without breaking decryption.
class KdfParameters {
  const KdfParameters({
    required this.algorithm,
    required this.version,
    required this.memoryKib,
    required this.iterations,
    required this.parallelism,
    required this.keyLengthBytes,
    required this.salt,
  });

  final String algorithm;
  final int version;
  final int memoryKib;
  final int iterations;
  final int parallelism;
  final int keyLengthBytes;
  final Uint8List salt;

  static KdfParameters vaultDefaults() {
    return KdfParameters(
      algorithm: CryptoConstants.kdfAlgorithm,
      version: CryptoConstants.cryptoVersion,
      memoryKib: CryptoConstants.vaultMemoryKib,
      iterations: CryptoConstants.vaultIterations,
      parallelism: CryptoConstants.vaultParallelism,
      keyLengthBytes: CryptoConstants.keyEncryptionKeyLengthBytes,
      salt: SecureRandomSource.bytes(CryptoConstants.saltLengthBytes),
    );
  }

  static KdfParameters backupDefaults() {
    return KdfParameters(
      algorithm: CryptoConstants.kdfAlgorithm,
      version: CryptoConstants.cryptoVersion,
      memoryKib: CryptoConstants.backupMemoryKib,
      iterations: CryptoConstants.backupIterations,
      parallelism: CryptoConstants.backupParallelism,
      keyLengthBytes: CryptoConstants.keyEncryptionKeyLengthBytes,
      salt: SecureRandomSource.bytes(CryptoConstants.saltLengthBytes),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'algorithm': algorithm,
      'version': version,
      'memoryKib': memoryKib,
      'iterations': iterations,
      'parallelism': parallelism,
      'keyLengthBytes': keyLengthBytes,
      'salt': base64Encode(salt),
    };
  }

  /// Parses and validates untrusted parameters.
  ///
  /// Throws [UnsupportedFormatException] for unknown algorithms and
  /// [UnsupportedVersionException] for newer versions, and
  /// [CorruptedVaultException] for out-of-range or malformed values.
  static KdfParameters fromJson(Object? rawJson) {
    if (rawJson is! Map) {
      throw const CorruptedVaultException('Cryptographic metadata is missing.');
    }
    final algorithm = rawJson['algorithm'];
    final version = rawJson['version'];
    final memoryKib = rawJson['memoryKib'];
    final iterations = rawJson['iterations'];
    final parallelism = rawJson['parallelism'];
    final keyLengthBytes = rawJson['keyLengthBytes'];
    final saltValue = rawJson['salt'];

    if (algorithm is! String || algorithm != CryptoConstants.kdfAlgorithm) {
      throw const UnsupportedFormatException(
          'This file uses an unsupported key derivation algorithm.');
    }
    if (version is! int) {
      throw const CorruptedVaultException('Invalid key derivation version.');
    }
    if (version > CryptoConstants.cryptoVersion) {
      throw const UnsupportedVersionException();
    }
    if (version != CryptoConstants.cryptoVersion) {
      throw const UnsupportedVersionException(
          'This file uses an unsupported key derivation version.');
    }
    if (memoryKib is! int ||
        memoryKib < CryptoConstants.minMemoryKib ||
        memoryKib > CryptoConstants.maxMemoryKib) {
      throw const CorruptedVaultException(
          'Invalid key derivation memory cost.');
    }
    if (iterations is! int ||
        iterations < CryptoConstants.minIterations ||
        iterations > CryptoConstants.maxIterations) {
      throw const CorruptedVaultException(
          'Invalid key derivation iteration count.');
    }
    if (parallelism is! int ||
        parallelism < CryptoConstants.minParallelism ||
        parallelism > CryptoConstants.maxParallelism) {
      throw const CorruptedVaultException(
          'Invalid key derivation parallelism.');
    }
    if (keyLengthBytes is! int ||
        keyLengthBytes != CryptoConstants.keyEncryptionKeyLengthBytes) {
      throw const CorruptedVaultException('Invalid derived key length.');
    }
    if (saltValue is! String) {
      throw const CorruptedVaultException('Missing key derivation salt.');
    }
    final Uint8List salt;
    try {
      salt = base64Decode(saltValue);
    } on FormatException {
      throw const CorruptedVaultException('Malformed key derivation salt.');
    }
    if (salt.length < 16 || salt.length > 64) {
      throw const CorruptedVaultException(
          'Invalid key derivation salt length.');
    }
    return KdfParameters(
      algorithm: algorithm,
      version: version,
      memoryKib: memoryKib,
      iterations: iterations,
      parallelism: parallelism,
      keyLengthBytes: keyLengthBytes,
      salt: salt,
    );
  }

  /// Short, non-secret summary for the vault information screen.
  String get summaryLabel =>
      'Argon2id · ${memoryKib ~/ 1024} MiB · $iterations passes · p$parallelism';
}
