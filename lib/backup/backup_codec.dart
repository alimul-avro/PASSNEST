import 'dart:convert';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import '../core/utils/canonical_json.dart';
import '../crypto/crypto_constants.dart';
import '../crypto/kdf_parameters.dart';
import '../crypto/vault_crypto_engine.dart';
import '../domain/models/vault_document.dart';

/// Metadata describing an encrypted backup.
class BackupMetadata {
  const BackupMetadata({
    required this.formatVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.sourcePlatform,
    required this.appVersion,
    required this.recordCount,
    required this.kdf,
  });

  final int formatVersion;
  final int schemaVersion;
  final DateTime createdAt;
  final String sourcePlatform;
  final String appVersion;
  final int recordCount;
  final KdfParameters kdf;
}

class BackupContents {
  const BackupContents({required this.document, required this.metadata});

  final VaultDocument document;
  final BackupMetadata metadata;
}

/// Portable encrypted backup format shared by Windows and Android.
///
/// Envelope (single UTF-8 JSON file, `*.pnvault`):
/// ```
/// {
///   "format": "passnest.backup",
///   "formatVersion": 1,
///   "cryptoVersion": 1,
///   "schemaVersion": 1,
///   "createdAt": "2026-01-01T00:00:00.000Z",
///   "sourcePlatform": "windows",
///   "appVersion": "0.2.0",
///   "recordCount": 12,
///   "kdf": { "algorithm": "argon2id", ... "salt": "base64" },
///   "nonce": "base64",
///   "tag": "base64",
///   "ciphertext": "base64"
/// }
/// ```
/// All fields except nonce/tag/ciphertext are authenticated as associated data,
/// so metadata cannot be altered without detection.
///
/// Deliberately excluded: device biometric material, device keys, local paths,
/// host names, user account names. A backup can therefore move between Windows
/// and Android without carrying device-bound secrets.
class BackupCodec {
  BackupCodec({required VaultCryptoEngine engine}) : _engine = engine;

  static const String format = 'passnest.backup';
  static const int currentFormatVersion = 1;

  final VaultCryptoEngine _engine;

  static String suggestedFileName(DateTime now) {
    final utc = now.toUtc();
    final date =
        '${utc.year.toString().padLeft(4, '0')}${utc.month.toString().padLeft(2, '0')}${utc.day.toString().padLeft(2, '0')}';
    final time =
        '${utc.hour.toString().padLeft(2, '0')}${utc.minute.toString().padLeft(2, '0')}';
    return 'passnest-backup-$date-$time.pnvault';
  }

  Future<Uint8List> create({
    required VaultDocument document,
    required String passphrase,
    required String sourcePlatform,
    required String appVersion,
    DateTime? now,
  }) async {
    if (passphrase.isEmpty) {
      throw const ValidationException('Enter a passphrase for this backup.');
    }
    final createdAt = (now ?? DateTime.now()).toUtc();
    final kdf = _engine.newBackupKdfParameters();
    final keyEncryptionKey = await _engine.deriveKeyEncryptionKey(
      passphrase: passphrase,
      parameters: kdf,
    );
    final plaintext = Uint8List.fromList(
      utf8.encode(canonicalJson(document.toJson())),
    );

    final header = <String, Object?>{
      'format': format,
      'formatVersion': currentFormatVersion,
      'cryptoVersion': CryptoConstants.cryptoVersion,
      'schemaVersion': VaultDocument.currentSchemaVersion,
      'createdAt': createdAt.toIso8601String(),
      'sourcePlatform': sourcePlatform,
      'appVersion': appVersion,
      'recordCount': document.records.length,
      'kdf': kdf.toJson(),
    };
    final associatedData =
        Uint8List.fromList(utf8.encode(canonicalJson(header)));
    final payload = await _engine.encryptPayload(
      dataKey: keyEncryptionKey,
      plaintext: plaintext,
      associatedData: associatedData,
    );
    keyEncryptionKey.fillRange(0, keyEncryptionKey.length, 0);
    plaintext.fillRange(0, plaintext.length, 0);

    final envelope = <String, Object?>{
      ...header,
      'nonce': base64Encode(payload.nonce),
      'tag': base64Encode(payload.tag),
      'ciphertext': base64Encode(payload.ciphertext),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  /// Opens and validates a backup.
  ///
  /// Every failure mode has a distinct, non-secret error:
  /// wrong passphrase, corrupted file, unsupported version, or tampering.
  Future<BackupContents> open({
    required Uint8List bytes,
    required String passphrase,
  }) async {
    if (bytes.isEmpty) {
      throw const BackupException('That backup file is empty.');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupException(
          'That file is not a readable PASSNEST backup.');
    }
    if (decoded is! Map) {
      throw const BackupException('That file is not a PASSNEST backup.');
    }
    if (decoded['format'] != format) {
      throw const UnsupportedFormatException(
          'That file is not a PASSNEST backup.');
    }
    final formatVersion = decoded['formatVersion'];
    if (formatVersion is! int) {
      throw const BackupException('The backup is missing its format version.');
    }
    if (formatVersion > currentFormatVersion) {
      throw const UnsupportedVersionException(
          'This backup was made by a newer version of PASSNEST.');
    }
    if (formatVersion != currentFormatVersion) {
      throw const UnsupportedVersionException(
          'This backup uses an old format that this build cannot open.');
    }
    final cryptoVersion = decoded['cryptoVersion'];
    if (cryptoVersion is! int ||
        cryptoVersion != CryptoConstants.cryptoVersion) {
      throw const UnsupportedVersionException(
          'This backup uses an unsupported cryptographic version.');
    }
    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int || schemaVersion < 1 || schemaVersion > 1000) {
      throw const BackupException('The backup has an invalid schema version.');
    }
    if (schemaVersion > VaultDocument.currentSchemaVersion) {
      throw const UnsupportedVersionException(
          'This backup contains a newer vault schema than this build supports.');
    }
    final createdAtRaw = decoded['createdAt'];
    final createdAt =
        DateTime.tryParse(createdAtRaw is String ? createdAtRaw : '')?.toUtc();
    if (createdAt == null) {
      throw const BackupException('The backup has an invalid creation date.');
    }
    final sourcePlatform = decoded['sourcePlatform'];
    final appVersion = decoded['appVersion'];
    if (sourcePlatform is! String || sourcePlatform.length > 32) {
      throw const BackupException(
          'The backup is missing its platform information.');
    }
    if (appVersion is! String || appVersion.length > 32) {
      throw const BackupException('The backup is missing its app version.');
    }
    final recordCount = decoded['recordCount'];
    if (recordCount is! int || recordCount < 0) {
      throw const BackupException('The backup has an invalid record count.');
    }

    final kdf = KdfParameters.fromJson(decoded['kdf']);
    final nonce = _decodeField(decoded['nonce'], 'nonce');
    final tag = _decodeField(decoded['tag'], 'authentication tag');
    final ciphertext = _decodeField(decoded['ciphertext'], 'ciphertext');

    final header = <String, Object?>{
      'format': format,
      'formatVersion': formatVersion,
      'cryptoVersion': cryptoVersion,
      'schemaVersion': schemaVersion,
      'createdAt': createdAt.toIso8601String(),
      'sourcePlatform': sourcePlatform,
      'appVersion': appVersion,
      'recordCount': recordCount,
      'kdf': kdf.toJson(),
    };
    final associatedData =
        Uint8List.fromList(utf8.encode(canonicalJson(header)));

    final keyEncryptionKey = await _engine.deriveKeyEncryptionKey(
      passphrase: passphrase,
      parameters: kdf,
    );
    final Uint8List plaintext;
    try {
      plaintext = await _engine.decryptPayload(
        dataKey: keyEncryptionKey,
        payload: EncryptedPayload(
          ciphertext: ciphertext,
          nonce: nonce,
          tag: tag,
        ),
        associatedData: associatedData,
      );
    } on AuthenticationFailedException {
      throw const InvalidBackupPassphraseException();
    } finally {
      keyEncryptionKey.fillRange(0, keyEncryptionKey.length, 0);
    }

    final Object? payloadJson;
    try {
      payloadJson = jsonDecode(utf8.decode(plaintext));
    } on FormatException {
      throw const BackupException(
          'The backup contents could not be read. The file may be damaged.');
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }

    final VaultDocument document;
    try {
      document = VaultDocument.fromJson(payloadJson);
    } on AppException {
      rethrow;
    } catch (_) {
      throw const BackupException(
          'The backup contents are damaged and cannot be restored.');
    }

    if (document.records.length != recordCount) {
      throw const BackupException(
          'The backup record count does not match its contents. The file may be damaged.');
    }

    return BackupContents(
      document: document,
      metadata: BackupMetadata(
        formatVersion: formatVersion,
        schemaVersion: schemaVersion,
        createdAt: createdAt,
        sourcePlatform: sourcePlatform,
        appVersion: appVersion,
        recordCount: recordCount,
        kdf: kdf,
      ),
    );
  }

  Uint8List _decodeField(Object? value, String label) {
    if (value is! String || value.isEmpty) {
      throw BackupException('The backup is missing its $label.');
    }
    try {
      return base64Decode(value);
    } on FormatException {
      throw BackupException('The backup has a malformed $label.');
    }
  }

  /// Random identifier used only to name temporary restore files.
  static String newRestoreId() => SecureRandomSource.hex(8);
}
