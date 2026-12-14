import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/crypto/crypto_constants.dart';
import 'package:passnest/crypto/kdf_parameters.dart';

void main() {
  Map<String, Object?> validJson({
    int memoryKib = 19456,
    int iterations = 2,
    int parallelism = 1,
    String algorithm = 'argon2id',
    int version = 1,
    int saltLength = 16,
  }) {
    return <String, Object?>{
      'algorithm': algorithm,
      'version': version,
      'memoryKib': memoryKib,
      'iterations': iterations,
      'parallelism': parallelism,
      'keyLengthBytes': 32,
      'salt': base64Encode(List<int>.generate(saltLength, (i) => i + 1)),
    };
  }

  test('parses a valid header', () {
    final params = KdfParameters.fromJson(validJson());
    expect(params.algorithm, CryptoConstants.kdfAlgorithm);
    expect(params.memoryKib, 19456);
    expect(params.salt.length, 16);
    expect(params.summaryLabel, contains('Argon2id'));
  });

  test('rejects an unknown algorithm', () {
    expect(
      () => KdfParameters.fromJson(validJson(algorithm: 'pbkdf2')),
      throwsA(isA<UnsupportedFormatException>()),
    );
  });

  test('rejects a future version', () {
    expect(
      () => KdfParameters.fromJson(validJson(version: 2)),
      throwsA(isA<UnsupportedVersionException>()),
    );
  });

  test('rejects a memory cost below the floor (DoS guard)', () {
    expect(
      () => KdfParameters.fromJson(validJson(memoryKib: 512)),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects an absurd memory cost', () {
    expect(
      () => KdfParameters.fromJson(validJson(memoryKib: 4 * 1024 * 1024)),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects too many iterations', () {
    expect(
      () => KdfParameters.fromJson(validJson(iterations: 500)),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects an oversized parallelism value', () {
    expect(
      () => KdfParameters.fromJson(validJson(parallelism: 64)),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects a salt that is too short', () {
    expect(
      () => KdfParameters.fromJson(validJson(saltLength: 4)),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects a missing salt', () {
    final json = validJson()..remove('salt');
    expect(
      () => KdfParameters.fromJson(json),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('rejects malformed base64', () {
    final json = validJson()..['salt'] = '***not base64***';
    expect(
      () => KdfParameters.fromJson(json),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('generates a fresh random salt per call', () {
    final first = KdfParameters.vaultDefaults();
    final second = KdfParameters.vaultDefaults();
    expect(first.salt, isNot(equals(second.salt)));
    expect(first.salt.length, CryptoConstants.saltLengthBytes);
    expect(first.memoryKib, CryptoConstants.vaultMemoryKib);
    expect(first.iterations, CryptoConstants.vaultIterations);
    expect(KdfParameters.backupDefaults().iterations,
        CryptoConstants.backupIterations);
  });
}
