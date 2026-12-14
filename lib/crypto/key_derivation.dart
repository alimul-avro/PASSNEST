import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/errors/app_exception.dart';
import 'crypto_constants.dart';
import 'kdf_parameters.dart';

/// Argon2id key derivation.
///
/// The master passphrase is converted to UTF-8 bytes and passed to Argon2id
/// with the stored salt and cost parameters. The resulting 32-byte key is used
/// only as a key-encryption key (KEK) for wrapping the random vault data key;
/// the master passphrase itself is never stored or used as an encryption key
/// directly.
class KeyDerivation {
  const KeyDerivation();

  Future<Uint8List> deriveKey({
    required String passphrase,
    required KdfParameters parameters,
  }) async {
    if (passphrase.isEmpty) {
      throw const InvalidPassphraseException('Enter your master passphrase.');
    }
    final algorithm = Argon2id(
      memory: parameters.memoryKib,
      parallelism: parameters.parallelism,
      iterations: parameters.iterations,
      hashLength: parameters.keyLengthBytes,
    );
    // UTF-8 encoding is required for cross-platform consistency: Windows and
    // Android must derive identical keys from the same passphrase.
    final passwordBytes = Uint8List.fromList(utf8.encode(passphrase));
    try {
      final derived = await algorithm.deriveKey(
        secretKey: SecretKey(passwordBytes),
        nonce: parameters.salt,
      );
      final bytes = await derived.extractBytes();
      if (bytes.length != CryptoConstants.keyEncryptionKeyLengthBytes) {
        throw const InternalException(
            'Key derivation returned an unexpected key length.');
      }
      return Uint8List.fromList(bytes);
    } finally {
      passwordBytes.fillRange(0, passwordBytes.length, 0);
    }
  }
}
