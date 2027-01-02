import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/theme/app_colors.dart';
import '../../kdbx/key_file.dart';

/// A key file that the person chose.
class ChosenKeyFile {
  const ChosenKeyFile({required this.name, required this.key, this.path});

  final String name;
  final Uint8List key;
  final String? path;

  /// The file that was used last time, or null when it isn't there now.
  static Future<ChosenKeyFile?> fromPath(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      return ChosenKeyFile(
        name: path.split(RegExp(r'[\\/]')).last,
        key: KeyFile.keyOf(bytes),
        path: path,
      );
    } on Object {
      return null;
    }
  }

  static Future<ChosenKeyFile?> pick() async {
    final file = await const FileGateway().pick(title: 'Choose a key file');
    if (file == null) {
      return null;
    }
    if (file.name.toLowerCase().endsWith('.kdbx')) {
      throw const ValidationException(
          'This is a database, not a key file. Choose the key file for it.');
    }
    return ChosenKeyFile(
      name: file.name,
      key: KeyFile.keyOf(file.bytes),
      path: file.path,
    );
  }

  /// Saves a new random key file where the person wants it.
  static Future<ChosenKeyFile?> create() async {
    final bytes = KeyFile.create();
    final path = await const FileGateway().save(
      title: 'Save the new key file',
      fileName: 'PASSNEST.keyx',
      bytes: bytes,
    );
    if (path == null) {
      return null;
    }
    return ChosenKeyFile(
      name: Platform.isAndroid
          ? 'PASSNEST.keyx'
          : path.split(RegExp(r'[\\/]')).last,
      key: KeyFile.keyOf(bytes),
      path: Platform.isAndroid ? null : path,
    );
  }
}

/// Shows the chosen key file, or buttons to choose or create one.
class KeyFileRow extends StatelessWidget {
  const KeyFileRow({
    super.key,
    required this.value,
    required this.onChanged,
    this.canCreate = false,
    this.label = 'Key file',
  });

  final ChosenKeyFile? value;
  final ValueChanged<ChosenKeyFile?> onChanged;
  final bool canCreate;
  final String label;

  Future<void> _run(
      BuildContext context, Future<ChosenKeyFile?> Function() action) async {
    try {
      final file = await action();
      if (file != null) {
        onChanged(file);
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final file = value;
    if (file == null) {
      return Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: <Widget>[
          TextButton.icon(
            icon: const Icon(Icons.key_outlined, size: 16),
            label: const Text('Use a key file'),
            onPressed: () => _run(context, ChosenKeyFile.pick),
          ),
          if (canCreate)
            TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Create a key file'),
              onPressed: () => _run(context, ChosenKeyFile.create),
            ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: colors.border, width: AppBorders.width),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.key_outlined, size: 16, color: colors.accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '$label: ${file.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          PnIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Use no key file',
            onPressed: () => onChanged(null),
          ),
        ],
      ),
    );
  }
}
