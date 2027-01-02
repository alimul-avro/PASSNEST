import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'package:crypto/crypto.dart';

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
  VaultStorage({
    required Directory directory,
    this.fileName = 'passnest.vault',
    Directory? backupDirectory,
  })  : _directory = directory,
        _backups = backupDirectory ??
            Directory('${directory.path}${Platform.pathSeparator}backups');

  /// A database at any place, such as one that KeePassXC also uses. Its daily
  /// copies stay in the private folder of [home].
  VaultStorage.at(String path, {required VaultStorage home})
      : _directory = File(path).parent,
        fileName = path.split(RegExp(r'[\\/]')).last,
        _backups = Directory(<String>[
          home.directory.path,
          'backups',
          sha256
              .convert(path.toLowerCase().codeUnits)
              .toString()
              .substring(0, 16),
        ].join(Platform.pathSeparator));

  static const String defaultFileName = 'passnest.vault';

  /// The name of a new vault in the private folder.
  static const String newVaultName = 'PASSNEST.kdbx';

  /// The vault of an older version, after it was turned into a KDBX file.
  static const String convertedName = 'passnest-before-kdbx.vault';
  static const int _backupCount = 7;

  final Directory _directory;
  final Directory _backups;
  final String fileName;

  String get path => vaultFile.path;

  /// KDBX files have one daily copy in the private folder. Files of the older
  /// format have a `.bak` file next to them.
  bool get isKdbx => !isLegacy && !fileName.toLowerCase().endsWith(ownEnding);

  /// The vault of an older version, which can still be turned into KDBX.
  bool get isLegacy => fileName.endsWith('.vault');

  /// The files of PASSNEST's own format.
  static const String ownEnding = '.passnest';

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
      return !isKdbx && await backupFile.exists();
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
    final backupBytes =
        isKdbx ? null : await AtomicFileWriter.readIfExists(backupFile);
    if (backupBytes != null) {
      candidates.add(VaultFileCandidate(bytes: backupBytes, isBackup: true));
    }
    return candidates;
  }

  Future<void> writeBytes(Uint8List bytes) async {
    try {
      if (isKdbx) {
        await _keepDailyCopy();
      }
      await AtomicFileWriter.write(vaultFile, bytes, keepPrevious: !isKdbx);
    } catch (error) {
      throw StorageException(
        'The vault could not be saved. Check that the disk has free space.',
        error,
      );
    }
  }

  /// Copies the file as it was before the first change of a day.
  Future<void> _keepDailyCopy() async {
    try {
      if (!await vaultFile.exists()) {
        return;
      }
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final copy =
          File('${_backups.path}${Platform.pathSeparator}$day $fileName');
      if (await copy.exists()) {
        return;
      }
      await _backups.create(recursive: true);
      await vaultFile.copy(copy.path);
      final all = await dailyCopies();
      for (final old in all.skip(_backupCount)) {
        await old.delete();
      }
    } catch (_) {
      // A full disk is reported by the write that follows.
    }
  }

  /// Encrypted copies of this file from earlier days, newest first.
  Future<List<File>> dailyCopies() async {
    try {
      final files = <File>[
        await for (final entry in _backups.list())
          if (entry is File && entry.path.endsWith(' $fileName')) entry,
      ];
      return files..sort((a, b) => b.path.compareTo(a.path));
    } catch (_) {
      return <File>[];
    }
  }

  Future<void> deleteVault() async {
    try {
      if (await vaultFile.exists()) {
        await vaultFile.delete();
      }
      if (!isKdbx && await backupFile.exists()) {
        await backupFile.delete();
      }
      for (final copy in await dailyCopies()) {
        await copy.delete();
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
