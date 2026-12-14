import 'dart:io';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../domain/models/vault_document.dart';
import 'backup_codec.dart';
import 'backup_file_gateway.dart';

/// Result of validating a backup before restoring it.
class RestorePlan {
  const RestorePlan({required this.document, required this.metadata});

  final VaultDocument document;
  final BackupMetadata metadata;

  int get recordCount => document.records.length;
  int get categoryCount => document.categories.length;
}

/// Export and import of encrypted, portable backups.
///
/// Restores never apply automatically: the caller must present the plan and get
/// explicit confirmation. The previous vault file is retained as `.bak` by the
/// atomic writer, which is the rollback path if a restore is interrupted.
class BackupService {
  BackupService({
    required BackupCodec codec,
    required BackupFileGateway fileGateway,
    required String appVersion,
  })  : _codec = codec,
        _fileGateway = fileGateway,
        _appVersion = appVersion;

  final BackupCodec _codec;
  final BackupFileGateway _fileGateway;
  final String _appVersion;

  Future<Uint8List> exportBackup({
    required VaultDocument document,
    required String passphrase,
  }) {
    return _codec.create(
      document: document,
      passphrase: passphrase,
      sourcePlatform: Platform.operatingSystem,
      appVersion: _appVersion,
    );
  }

  /// Writes the encrypted backup through the local file picker.
  Future<String?> saveEncryptedBackup({
    required VaultDocument document,
    required String passphrase,
    DateTime? now,
  }) async {
    final bytes = await exportBackup(
      document: document,
      passphrase: passphrase,
    );
    final name = BackupCodec.suggestedFileName(now ?? DateTime.now());
    final path = await _fileGateway.saveBackup(
      suggestedFileName: name,
      bytes: bytes,
    );
    if (path != null) {
      SafeLogger.debugEvent('backup_saved');
    }
    return path;
  }

  /// Lets the user choose a backup file and returns its bytes.
  Future<Uint8List?> pickBackupBytes() => _fileGateway.pickBackup();

  /// Reads and validates a backup chosen by the user.
  Future<RestorePlan?> pickAndValidate({required String passphrase}) async {
    final bytes = await _fileGateway.pickBackup();
    if (bytes == null) {
      return null;
    }
    final contents = await _codec.open(bytes: bytes, passphrase: passphrase);
    return RestorePlan(
      document: contents.document,
      metadata: contents.metadata,
    );
  }

  /// Validates bytes that did not come from the picker (used by tests and by
  /// future drag-and-drop support).
  Future<RestorePlan> validateBytes({
    required Uint8List bytes,
    required String passphrase,
  }) async {
    final contents = await _codec.open(bytes: bytes, passphrase: passphrase);
    return RestorePlan(
        document: contents.document, metadata: contents.metadata);
  }

  Future<BackupException?> deleteTemporaryFile(String? path) async {
    if (path == null) {
      return null;
    }
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      return const BackupException('A temporary file could not be removed.');
    }
    return null;
  }
}
