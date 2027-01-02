import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../core/errors/app_exception.dart';
import '../core/platform/system_bridge.dart';

/// A file that the person chose. [path] is null on Android, where apps get the
/// contents only.
class PickedFile {
  const PickedFile({required this.name, required this.bytes, this.path});

  final String name;
  final Uint8List bytes;
  final String? path;
}

/// The file dialogs of the system.
class FileGateway {
  const FileGateway();

  static const int _largest = 256 * 1024 * 1024;

  Future<PickedFile?> pick({
    required String title,
    List<String> extensions = const <String>[],
  }) async {
    try {
      // Android knows no type for most of these endings and would refuse them.
      final any = Platform.isAndroid || extensions.isEmpty;
      final result =
          await OutsideScreen.during(() => FilePicker.platform.pickFiles(
                dialogTitle: title,
                type: any ? FileType.any : FileType.custom,
                allowedExtensions: any ? null : extensions,
                withData: Platform.isAndroid,
              ));
      final file = result?.files.singleOrNull;
      if (file == null) {
        return null;
      }
      if (file.size > _largest) {
        throw const ValidationException('That file is too large.');
      }
      final path = Platform.isAndroid ? null : file.path;
      final bytes = file.bytes ?? await File(file.path!).readAsBytes();
      return PickedFile(name: file.name, bytes: bytes, path: path);
    } on AppException {
      rethrow;
    } catch (error) {
      throw StorageException('That file could not be read.', error);
    }
  }

  /// Returns where the file was saved, or null when the person cancelled.
  Future<String?> save({
    required String title,
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final path =
          await OutsideScreen.during(() => FilePicker.platform.saveFile(
                dialogTitle: title,
                fileName: fileName,
                bytes: bytes,
              ));
      if (path == null || path.isEmpty) {
        return null;
      }
      if (!Platform.isAndroid) {
        await File(path).writeAsBytes(bytes, flush: true);
      }
      return path;
    } catch (error) {
      throw StorageException('The file could not be saved there.', error);
    }
  }

  /// Asks for a place for a new file without writing it. Only on computers.
  Future<String?> askPlace({
    required String title,
    required String fileName,
  }) =>
      FilePicker.platform.saveFile(dialogTitle: title, fileName: fileName);
}
