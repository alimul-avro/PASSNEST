import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import 'crypto_constants.dart';

/// Output of an AEAD encryption: ciphertext plus the nonce and tag that must be
/// stored alongside it.
class AeadOutput {
  const AeadOutput({
    required this.ciphertext,
    required this.nonce,
    required this.tag,
  });

  final Uint8List ciphertext;
  final Uint8List nonce;
  final Uint8List tag;
}

/// AES-256-GCM wrapper.
///
/// Security properties relied upon by the rest of the app:
///  * Confidentiality + integrity in one primitive (AEAD).
///  * A fresh 96-bit random nonce for every encryption under a given key.
///  * Caller-supplied associated data binds the header (format version, KDF
///    parameters, schema version) to the ciphertext, so tampering with any of
///    them makes decryption fail.
class AeadCipher {
  const AeadCipher();

  static final AesGcm _algorithm = AesGcm.with256bits();

  static Uint8List newNonce() =>
      SecureRandomSource.bytes(CryptoConstants.nonceLengthBytes);

  Future<AeadOutput> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
    required Uint8List associatedData,
    Uint8List? nonce,
  }) async {
    _validateKey(key, 'encryption key');
    final nonceBytes = nonce ?? newNonce();
    if (nonceBytes.length != CryptoConstants.nonceLengthBytes) {
      throw const InternalException('Invalid nonce length for encryption.');
    }
    final box = await _algorithm.encrypt(
      plaintext,
      secretKey: SecretKey(key),
      nonce: nonceBytes,
      aad: associatedData,
    );
    return AeadOutput(
      ciphertext: Uint8List.fromList(box.cipherText),
      nonce: Uint8List.fromList(nonceBytes),
      tag: Uint8List.fromList(box.mac.bytes),
    );
  }

  /// Decrypts and verifies the authentication tag.
  ///
  /// Throws [AuthenticationFailedException] when the tag does not verify, the
  /// nonce/tag lengths are not the expected sizes, or the key is wrong. No
  /// plaintext is ever returned for unauthenticated input.
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List ciphertext,
    required Uint8List nonce,
    required Uint8List tag,
    required Uint8List associatedData,
  }) async {
    _validateKey(key, 'decryption key');
    if (nonce.length != CryptoConstants.nonceLengthBytes) {
      throw const AuthenticationFailedException(
          'The encrypted data has an invalid nonce and was rejected.');
    }
    if (tag.length != CryptoConstants.tagLengthBytes) {
      throw const AuthenticationFailedException(
          'The encrypted data has an invalid authentication tag and was rejected.');
    }
    try {
      final clear = await _algorithm.decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
        secretKey: SecretKey(key),
        aad: associatedData,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const AuthenticationFailedException();
    } on FormatException {
      throw const AuthenticationFailedException();
    } catch (_) {
      // Any other failure means the input could not be authenticated.
      throw const AuthenticationFailedException();
    }
  }

  void _validateKey(Uint8List key, String label) {
    if (key.length != CryptoConstants.dataKeyLengthBytes) {
      throw InternalException('Invalid $label length.');
    }
  }
}
