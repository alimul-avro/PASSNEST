import 'dart:io';
import 'dart:typed_data';

import '../core/security/secure_random.dart';

/// Crash-safe file writes.
///
/// Strategy: write the complete payload to a unique temporary file, flush it,
/// rotate the current file to `.bak`, then rename the temporary file into
/// place. On Windows and Android `rename` replaces the target atomically on the
/// same volume. If the process dies at any point, either the previous file or
/// the new one is intact — never a half-written vault.
///
/// Only already-encrypted bytes are ever passed to this helper, so no plaintext
/// is written to temporary files.
class AtomicFileWriter {
  const AtomicFileWriter._();

  static const String backupSuffix = '.bak';

  /// With [keepPrevious] false, the new file replaces the old one in a single
  /// step and no `.bak` file is left next to it.
  static Future<void> write(File target, List<int> bytes,
      {bool keepPrevious = true}) async {
    final directory = target.parent;
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final temporary = File('${target.path}.tmp-${SecureRandomSource.hex(4)}');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (!keepPrevious) {
        await temporary.rename(target.path);
        return;
      }
      final backup = File('${target.path}$backupSuffix');
      if (await target.exists()) {
        if (await backup.exists()) {
          await backup.delete();
        }
        await target.rename(backup.path);
      }
      try {
        await temporary.rename(target.path);
      } catch (_) {
        // Restore the previous file so the vault is never left missing.
        if (await backup.exists() && !await target.exists()) {
          await backup.rename(target.path);
        }
        rethrow;
      }
    } finally {
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } catch (_) {
          // Best effort cleanup of an encrypted temporary file.
        }
      }
    }
  }

  /// Removes stale `.tmp-*` files left behind by a crashed write.
  static Future<void> cleanTemporaryFiles(File target) async {
    final directory = target.parent;
    if (!await directory.exists()) {
      return;
    }
    final prefix = '${target.uri.pathSegments.last}.tmp-';
    try {
      await for (final entity in directory.list()) {
        if (entity is File && entity.uri.pathSegments.last.startsWith(prefix)) {
          await entity.delete();
        }
      }
    } catch (_) {
      // Non-fatal: cleanup is opportunistic.
    }
  }

  static Future<Uint8List?> readIfExists(File file) async {
    try {
      if (!await file.exists()) {
        return null;
      }
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }
}
