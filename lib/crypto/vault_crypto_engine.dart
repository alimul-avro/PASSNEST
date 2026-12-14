import 'dart:convert';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import 'aead_cipher.dart';
import 'crypto_constants.dart';
import 'kdf_parameters.dart';
import 'key_derivation.dart';

/// Wrapped data key: the random vault key encrypted under the passphrase KEK.
class WrappedKey {
  const WrappedKey({
    required this.ciphertext,
    required this.nonce,
    required this.tag,
  });

  final Uint8List ciphertext;
  final Uint8List nonce;
  final Uint8List tag;

  Map<String, Object?> toJson() => <String, Object?>{
        'algorithm': CryptoConstants.aeadAlgorithm,
        'ciphertext': base64Encode(ciphertext),
        'nonce': base64Encode(nonce),
        'tag': base64Encode(tag),
      };

  static WrappedKey fromJson(Object? raw) {
    if (raw is! Map) {
      throw const CorruptedVaultException('The wrapped vault key is missing.');
    }
    if (raw['algorithm'] != CryptoConstants.aeadAlgorithm) {
      throw const UnsupportedFormatException(
          'Unsupported vault key wrapping algorithm.');
    }
    return WrappedKey(
      ciphertext: _decodeBytes(raw['ciphertext'], 'wrapped key'),
      nonce: _decodeBytes(raw['nonce'], 'wrapped key nonce'),
      tag: _decodeBytes(raw['tag'], 'wrapped key tag'),
    );
  }
}

/// Encrypted vault payload.
class EncryptedPayload {
  const EncryptedPayload({
    required this.ciphertext,
    required this.nonce,
    required this.tag,
  });

  final Uint8List ciphertext;
  final Uint8List nonce;
  final Uint8List tag;

  Map<String, Object?> toJson() => <String, Object?>{
        'algorithm': CryptoConstants.aeadAlgorithm,
        'ciphertext': base64Encode(ciphertext),
        'nonce': base64Encode(nonce),
        'tag': base64Encode(tag),
      };

  static EncryptedPayload fromJson(Object? raw) {
    if (raw is! Map) {
      throw const CorruptedVaultException(
          'The encrypted vault payload is missing.');
    }
    if (raw['algorithm'] != CryptoConstants.aeadAlgorithm) {
      throw const UnsupportedFormatException(
          'Unsupported vault payload encryption algorithm.');
    }
    return EncryptedPayload(
      ciphertext: _decodeBytes(raw['ciphertext'], 'payload'),
      nonce: _decodeBytes(raw['nonce'], 'payload nonce'),
      tag: _decodeBytes(raw['tag'], 'payload tag'),
    );
  }
}

Uint8List _decodeBytes(Object? value, String label) {
  if (value is! String) {
    throw CorruptedVaultException('Missing $label in the vault file.');
  }
  try {
    return base64Decode(value);
  } on FormatException {
    throw CorruptedVaultException('Malformed $label in the vault file.');
  }
}

/// The complete cryptographic surface used by the application layer.
///
/// It is an interface so tests can exercise the real implementation and, in
/// fault-injection tests, deliberately return tampered values.
abstract class VaultCryptoEngine {
  KdfParameters newVaultKdfParameters();

  KdfParameters newBackupKdfParameters();

  Future<Uint8List> deriveKeyEncryptionKey({
    required String passphrase,
    required KdfParameters parameters,
  });

  Uint8List generateDataKey();

  Future<WrappedKey> wrapDataKey({
    required Uint8List keyEncryptionKey,
    required Uint8List dataKey,
    required Uint8List associatedData,
  });

  Future<Uint8List> unwrapDataKey({
    required Uint8List keyEncryptionKey,
    required WrappedKey wrappedKey,
    required Uint8List associatedData,
  });

  Future<EncryptedPayload> encryptPayload({
    required Uint8List dataKey,
    required Uint8List plaintext,
    required Uint8List associatedData,
  });

  Future<Uint8List> decryptPayload({
    required Uint8List dataKey,
    required EncryptedPayload payload,
    required Uint8List associatedData,
  });
}

/// Production implementation. One instance is shared by the whole app so that
/// Windows and Android execute exactly the same code path.
class PassNestCryptoEngine implements VaultCryptoEngine {
  PassNestCryptoEngine({
    KeyDerivation? keyDerivation,
    AeadCipher? aead,
  })  : _keyDerivation = keyDerivation ?? const KeyDerivation(),
        _aead = aead ?? const AeadCipher();

  final KeyDerivation _keyDerivation;
  final AeadCipher _aead;

  @override
  KdfParameters newVaultKdfParameters() => KdfParameters.vaultDefaults();

  @override
  KdfParameters newBackupKdfParameters() => KdfParameters.backupDefaults();

  @override
  Future<Uint8List> deriveKeyEncryptionKey({
    required String passphrase,
    required KdfParameters parameters,
  }) {
    return _keyDerivation.deriveKey(
      passphrase: passphrase,
      parameters: parameters,
    );
  }

  @override
  Uint8List generateDataKey() =>
      SecureRandomSource.bytes(CryptoConstants.dataKeyLengthBytes);

  @override
  Future<WrappedKey> wrapDataKey({
    required Uint8List keyEncryptionKey,
    required Uint8List dataKey,
    required Uint8List associatedData,
  }) async {
    if (dataKey.length != CryptoConstants.dataKeyLengthBytes) {
      throw const InternalException('Invalid vault data key length.');
    }
    final output = await _aead.encrypt(
      key: keyEncryptionKey,
      plaintext: dataKey,
      associatedData: associatedData,
    );
    return WrappedKey(
      ciphertext: output.ciphertext,
      nonce: output.nonce,
      tag: output.tag,
    );
  }

  @override
  Future<Uint8List> unwrapDataKey({
    required Uint8List keyEncryptionKey,
    required WrappedKey wrappedKey,
    required Uint8List associatedData,
  }) async {
    try {
      final dataKey = await _aead.decrypt(
        key: keyEncryptionKey,
        ciphertext: wrappedKey.ciphertext,
        nonce: wrappedKey.nonce,
        tag: wrappedKey.tag,
        associatedData: associatedData,
      );
      if (dataKey.length != CryptoConstants.dataKeyLengthBytes) {
        throw const CorruptedVaultException('Invalid vault key length.');
      }
      return dataKey;
    } on AuthenticationFailedException {
      // A failed unwrap means the passphrase did not produce the right KEK
      // (or the header was modified). Surface it as an incorrect passphrase
      // without revealing which of the two happened.
      throw const InvalidPassphraseException();
    }
  }

  @override
  Future<EncryptedPayload> encryptPayload({
    required Uint8List dataKey,
    required Uint8List plaintext,
    required Uint8List associatedData,
  }) async {
    final output = await _aead.encrypt(
      key: dataKey,
      plaintext: plaintext,
      associatedData: associatedData,
    );
    return EncryptedPayload(
      ciphertext: output.ciphertext,
      nonce: output.nonce,
      tag: output.tag,
    );
  }

  @override
  Future<Uint8List> decryptPayload({
    required Uint8List dataKey,
    required EncryptedPayload payload,
    required Uint8List associatedData,
  }) {
    return _aead.decrypt(
      key: dataKey,
      ciphertext: payload.ciphertext,
      nonce: payload.nonce,
      tag: payload.tag,
      associatedData: associatedData,
    );
  }
}
