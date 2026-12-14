import 'dart:convert';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../core/utils/canonical_json.dart';
import '../crypto/crypto_constants.dart';
import '../crypto/kdf_parameters.dart';
import '../crypto/vault_crypto_engine.dart';

/// On-disk vault envelope.
///
/// Everything outside `payload` is public metadata. It is bound to the
/// ciphertext through authenticated associated data, so editing the format
/// version, KDF costs, schema version or write counter makes decryption fail
/// instead of silently changing behaviour.
///
/// The master passphrase never touches the file. It derives a KEK that wraps a
/// random 32-byte data key; that data key encrypts the vault payload.
class EncryptedVaultFile {
  const EncryptedVaultFile({
    required this.schemaVersion,
    required this.writeCounter,
    required this.kdf,
    required this.wrappedKey,
    required this.payload,
    this.formatVersion = currentFormatVersion,
    this.cryptoVersion = CryptoConstants.cryptoVersion,
  });

  static const String format = 'passnest.vault';
  static const int currentFormatVersion = 1;

  final int formatVersion;
  final int cryptoVersion;
  final int schemaVersion;
  final int writeCounter;
  final KdfParameters kdf;
  final WrappedKey wrappedKey;
  final EncryptedPayload payload;

  /// Associated data for wrapping/unwrapping the data key. Deliberately
  /// excludes the schema version and write counter: those change as the vault
  /// evolves, while the wrapped key must stay valid for the vault lifetime.
  Uint8List get keyWrapAssociatedData => keyWrapAssociatedDataFor(kdf,
      formatVersion: formatVersion, cryptoVersion: cryptoVersion);

  /// Associated data for the payload. Includes the schema version and write
  /// counter so a downgrade or a replayed older body is detectable.
  Uint8List get payloadAssociatedData => payloadAssociatedDataFor(
        kdf: kdf,
        schemaVersion: schemaVersion,
        writeCounter: writeCounter,
        formatVersion: formatVersion,
        cryptoVersion: cryptoVersion,
      );

  static Uint8List keyWrapAssociatedDataFor(
    KdfParameters kdf, {
    int formatVersion = currentFormatVersion,
    int cryptoVersion = CryptoConstants.cryptoVersion,
  }) {
    return Uint8List.fromList(utf8.encode(canonicalJson(<String, Object?>{
      'format': format,
      'formatVersion': formatVersion,
      'cryptoVersion': cryptoVersion,
      'kdf': kdf.toJson(),
    })));
  }

  static Uint8List payloadAssociatedDataFor({
    required KdfParameters kdf,
    required int schemaVersion,
    required int writeCounter,
    int formatVersion = currentFormatVersion,
    int cryptoVersion = CryptoConstants.cryptoVersion,
  }) {
    return Uint8List.fromList(utf8.encode(canonicalJson(<String, Object?>{
      'format': format,
      'formatVersion': formatVersion,
      'cryptoVersion': cryptoVersion,
      'schemaVersion': schemaVersion,
      'writeCounter': writeCounter,
      'kdf': kdf.toJson(),
    })));
  }

  EncryptedVaultFile copyWith({
    int? schemaVersion,
    int? writeCounter,
    EncryptedPayload? payload,
    WrappedKey? wrappedKey,
    KdfParameters? kdf,
  }) {
    return EncryptedVaultFile(
      formatVersion: formatVersion,
      cryptoVersion: cryptoVersion,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      writeCounter: writeCounter ?? this.writeCounter,
      kdf: kdf ?? this.kdf,
      wrappedKey: wrappedKey ?? this.wrappedKey,
      payload: payload ?? this.payload,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'format': format,
        'formatVersion': formatVersion,
        'cryptoVersion': cryptoVersion,
        'schemaVersion': schemaVersion,
        'writeCounter': writeCounter,
        'kdf': kdf.toJson(),
        'wrappedKey': wrappedKey.toJson(),
        'payload': payload.toJson(),
      };

  Uint8List toBytes() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));

  /// Parses untrusted bytes, rejecting anything that does not match the
  /// PASSNEST vault format exactly.
  static EncryptedVaultFile parse(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const CorruptedVaultException('The vault file is empty.');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const CorruptedVaultException(
          'The vault file is not readable. It may be damaged.');
    }
    if (decoded is! Map) {
      throw const UnsupportedFormatException();
    }
    if (decoded['format'] != format) {
      throw const UnsupportedFormatException(
          'This file is not a PASSNEST vault.');
    }
    final formatVersion = decoded['formatVersion'];
    if (formatVersion is! int) {
      throw const CorruptedVaultException(
          'The vault file has no format version.');
    }
    if (formatVersion > currentFormatVersion) {
      throw const UnsupportedVersionException();
    }
    if (formatVersion != currentFormatVersion) {
      throw const UnsupportedVersionException(
          'This vault uses an old format that this build cannot open.');
    }
    final cryptoVersion = decoded['cryptoVersion'];
    if (cryptoVersion is! int ||
        cryptoVersion != CryptoConstants.cryptoVersion) {
      throw const UnsupportedVersionException(
          'This vault uses an unsupported cryptographic version.');
    }
    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int || schemaVersion < 1) {
      throw const CorruptedVaultException(
          'The vault has an invalid schema version.');
    }
    if (schemaVersion > 1000) {
      throw const UnsupportedVersionException();
    }
    final writeCounter = decoded['writeCounter'];
    if (writeCounter is! int ||
        writeCounter < 0 ||
        writeCounter > CryptoConstants.maxWritesPerDataKey) {
      throw const CorruptedVaultException(
          'The vault has an invalid write counter.');
    }

    return EncryptedVaultFile(
      formatVersion: formatVersion,
      cryptoVersion: cryptoVersion,
      schemaVersion: schemaVersion,
      writeCounter: writeCounter,
      kdf: KdfParameters.fromJson(decoded['kdf']),
      wrappedKey: WrappedKey.fromJson(decoded['wrappedKey']),
      payload: EncryptedPayload.fromJson(decoded['payload']),
    );
  }
}
