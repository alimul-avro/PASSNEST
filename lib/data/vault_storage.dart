import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import 'atomic_file_writer.dart';

/// Location and file handling for the encrypted vault.
///
/// The vault lives in the per-user application support directory:
///  * Windows: `%APPDATA%\<app>\passnest.vault`
///  * Android: the app's private files directory
///
/// Both locations are private to the application. Nothing is written to a
/// shared or world-readable location.
class VaultStorage {
  VaultStorage({required Directory directory, this.fileName = 'passnest.vault'})
      : _directory = directory;

  static const String defaultFileName = 'passnest.vault';

  final Directory _directory;
  final String fileName;

  Directory get directory => _directory;

  File get vaultFile =>
      File('${_directory.path}${Platform.pathSeparator}$fileName');

  File get backupFile =>
      File('${vaultFile.path}${AtomicFileWriter.backupSuffix}');

  static Future<VaultStorage> openDefault() async {
    try {
      final directory = await getApplicationSupportDirectory();
      final storage = VaultStorage(directory: directory);
      await AtomicFileWriter.cleanTemporaryFiles(storage.vaultFile);
      return storage;
    } catch (error) {
      throw StorageException(
        'PASSNEST could not create its private storage folder.',
        error,
      );
    }
  }

  Future<bool> exists() async {
    try {
      return await vaultFile.exists();
    } catch (_) {
      return false;
    }
  }

  /// True when the primary vault file **or** its rotated `.bak` copy exists.
  ///
  /// A crash between the two rename steps of [AtomicFileWriter] can leave the
  /// vault only as `.bak`. That copy holds the previous, fully encrypted vault,
  /// so it must count as "a vault is present": treating it as missing would let
  /// the onboarding flow create a new empty vault over recoverable data.
  Future<bool> hasAnyVaultFile() async {
    if (await exists()) {
      return true;
    }
    try {
      return await backupFile.exists();
    } catch (_) {
      return false;
    }
  }

  /// Returns the primary file first, then the rotated `.bak` file. Callers try
  /// them in order, which lets the app recover from a crash mid-write without
  /// ever accepting unauthenticated data.
  Future<List<VaultFileCandidate>> loadCandidates() async {
    final candidates = <VaultFileCandidate>[];
    final mainBytes = await AtomicFileWriter.readIfExists(vaultFile);
    if (mainBytes != null) {
      candidates.add(VaultFileCandidate(bytes: mainBytes, isBackup: false));
    }
    final backupBytes = await AtomicFileWriter.readIfExists(backupFile);
    if (backupBytes != null) {
      candidates.add(VaultFileCandidate(bytes: backupBytes, isBackup: true));
    }
    return candidates;
  }

  Future<void> writeBytes(Uint8List bytes) async {
    try {
      await AtomicFileWriter.write(vaultFile, bytes);
    } catch (error) {
      throw StorageException(
        'The vault could not be saved. Check that the disk has free space.',
        error,
      );
    }
  }

  Future<void> deleteVault() async {
    try {
      if (await vaultFile.exists()) {
        await vaultFile.delete();
      }
      if (await backupFile.exists()) {
        await backupFile.delete();
      }
      await AtomicFileWriter.cleanTemporaryFiles(vaultFile);
      SafeLogger.debugEvent('vault_files_deleted');
    } catch (error) {
      throw StorageException('The vault files could not be removed.', error);
    }
  }

  /// Non-secret technical information for the vault settings screen.
  Future<VaultStorageInfo?> info() async {
    try {
      if (!await vaultFile.exists()) {
        return null;
      }
      final stat = await vaultFile.stat();
      return VaultStorageInfo(
        path: vaultFile.path,
        sizeBytes: stat.size,
        modifiedAt: stat.modified,
      );
    } catch (_) {
      return null;
    }
  }
}

class VaultFileCandidate {
  const VaultFileCandidate({required this.bytes, required this.isBackup});

  final Uint8List bytes;
  final bool isBackup;
}

class VaultStorageInfo {
  const VaultStorageInfo({
    required this.path,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String path;
  final int sizeBytes;
  final DateTime modifiedAt;
}
