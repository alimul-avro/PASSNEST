import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../core/errors/app_exception.dart';
import '../core/platform/system_bridge.dart';

/// Abstraction over the platform file dialogs so backup flows can be tested
/// without showing UI.
abstract class BackupFileGateway {
  /// Saves encrypted backup bytes. Returns the chosen path, or null if the
  /// user cancelled.
  Future<String?> saveBackup({
    required String suggestedFileName,
    required Uint8List bytes,
  });

  /// Lets the user choose an encrypted backup file. Returns its bytes, or null
  /// if cancelled. Only encrypted `.pnvault` bytes are read.
  Future<Uint8List?> pickBackup();
}

/// File-picker implementation for Windows and Android.
///
/// No network access is involved: both dialogs are local OS pickers.
class FilePickerBackupGateway implements BackupFileGateway {
  const FilePickerBackupGateway();

  static const String _extension = 'pnvault';

  @override
  Future<String?> saveBackup({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    try {
      final path =
          await OutsideScreen.during(() => FilePicker.platform.saveFile(
                dialogTitle: 'Save encrypted PASSNEST backup',
                fileName: suggestedFileName,
                // Android knows no type for this ending and would refuse it.
                type: Platform.isAndroid ? FileType.any : FileType.custom,
                allowedExtensions:
                    Platform.isAndroid ? null : const <String>[_extension],
                bytes: bytes,
              ));
      if (path == null || path.isEmpty) {
        return null;
      }
      // On desktop the picker returns a path and expects the caller to write;
      // on Android/iOS the bytes are written by the picker itself.
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await File(path).writeAsBytes(bytes, flush: true);
      }
      return path;
    } catch (error) {
      throw BackupException(
        'The backup file could not be saved to that location.',
        cause: error,
      );
    }
  }

  @override
  Future<Uint8List?> pickBackup() async {
    try {
      final result =
          await OutsideScreen.during(() => FilePicker.platform.pickFiles(
                dialogTitle: 'Open encrypted PASSNEST backup',
                type: Platform.isAndroid ? FileType.any : FileType.custom,
                allowedExtensions:
                    Platform.isAndroid ? null : const <String>[_extension],
                withData: true,
              ));
      if (result == null || result.files.isEmpty) {
        return null;
      }
      final file = result.files.single;
      final data = file.bytes;
      if (data != null && data.isNotEmpty) {
        return data;
      }
      final path = file.path;
      if (path != null && path.isNotEmpty) {
        return await File(path).readAsBytes();
      }
      throw const BackupException('That file could not be read.');
    } on AppException {
      rethrow;
    } catch (error) {
      throw BackupException(
        'That file could not be read. Choose a PASSNEST backup file.',
        cause: error,
      );
    }
  }
}
