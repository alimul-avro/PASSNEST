import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/models/vault_document.dart';
import '../../import/file_reader.dart';
import '../onboarding/create_passphrase_screen.dart';
import 'import_wizard_page.dart';

/// Asks for a passphrase. With [twice], for a new one that is typed two times.
/// Returns null when the person cancelled.
Future<String?> askFilePassphrase(
  BuildContext context, {
  required String title,
  required String message,
  bool twice = false,
}) {
  final first = TextEditingController();
  final second = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final ready = first.text.isNotEmpty &&
            (!twice || (first.text == second.text && first.text.length >= 12));
        void done() {
          if (ready) {
            Navigator.of(context).pop(first.text);
          }
        }

        Widget field(TextEditingController controller, String label) =>
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: controller == first,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(labelText: label),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => done(),
            );

        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(message),
              const SizedBox(height: AppSpacing.md),
              field(first, twice ? 'New passphrase' : 'Passphrase'),
              if (twice) field(second, 'Repeat it (at least 12 characters)'),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: ready ? done : null,
              child: const Text('Continue'),
            ),
          ],
        );
      },
    ),
  );
}

/// Takes the items of a password file of another app, or of another database,
/// into the open database or into a new one.
Future<void> importPasswordFile(BuildContext context) async {
  final services = AppScope.of(context);
  try {
    final file = await const FileGateway().pick(title: 'Import a file');
    if (file == null || !context.mounted) {
      return;
    }
    final kind = FileReader.kindOf(file.name, file.bytes);
    if (kind == PasswordFileKind.csv) {
      // CSV files have their own preview, where columns can be matched.
      await Navigator.of(context).push(MaterialPageRoute<Object?>(
        builder: (_) => ImportWizardPage(initialFilePath: file.path),
      ));
      return;
    }
    final VaultDocument document;
    if (kind.isEncrypted) {
      final passphrase = await askFilePassphrase(
        context,
        title: 'Open ${file.name}',
        message: 'Enter the passphrase of this ${kind.label}. A database that '
            'also needs a key file has to be opened from the lock screen.',
      );
      if (passphrase == null || !context.mounted) {
        return;
      }
      document = kind == PasswordFileKind.backup
          ? (await services.backup
                  .validateBytes(bytes: file.bytes, passphrase: passphrase))
              .document
          : await services.session.readDatabase(file.bytes, passphrase);
    } else {
      document = FileReader.read(kind, file.bytes);
    }
    if (!context.mounted) {
      return;
    }
    final count = document.records.length;
    final intoNew = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$count items in ${file.name}'),
        content: Text(
            '${kind.label}. Add them to the database that is open, or '
            'make a new PASSNEST file from them?'
            '${kind.isEncrypted ? '' : '\n\nThis file is not encrypted. Delete it after the import.'}'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('New PASSNEST file'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Add here'),
          ),
        ],
      ),
    );
    if (intoNew == null || !context.mounted) {
      return;
    }
    if (intoNew) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CreatePassphraseScreen(
          another: true,
          contents: document,
          suggestedName: file.name.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), ''),
        ),
      ));
      return;
    }
    final added = await services.vault.addFrom(document);
    if (context.mounted) {
      showPnToast(
          context,
          added == count
              ? '$added items added'
              : '$added items added, ${count - added} were here already',
          kind: PnToastKind.success);
    }
  } catch (error) {
    if (context.mounted) {
      showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
    }
  }
}

/// Saves the open database as another file, in PASSNEST's format or as .kdbx.
Future<void> saveDatabaseCopy(BuildContext context,
    {required bool ownFormat}) async {
  final services = AppScope.of(context);
  final ending = ownFormat ? 'passnest' : 'kdbx';
  try {
    // A KDBX database keeps its passphrase and key file in a .kdbx copy.
    final same = !ownFormat && services.session.isKdbx;
    String? passphrase;
    if (!same) {
      passphrase = await askFilePassphrase(
        context,
        title: 'Passphrase for the copy',
        message: 'The .$ending file gets its own passphrase. It may be the one '
            'you use now.',
        twice: true,
      );
      if (passphrase == null) {
        return;
      }
    }
    final bytes = same
        ? await services.session.exportKdbx()
        : await services.session
            .exportCopy(ownFormat: ownFormat, passphrase: passphrase!);
    final path = await const FileGateway().save(
      title: 'Save a copy of the database',
      fileName: '${services.databases.current.name}.$ending',
      bytes: bytes,
    );
    if (path != null && context.mounted) {
      showPnToast(context, 'Copy saved', kind: PnToastKind.success);
    }
  } catch (error) {
    if (context.mounted) {
      showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
    }
  }
}

/// The note under the button that starts an import.
class ImportFileCard extends StatelessWidget {
  const ImportFileCard({super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(Icons.file_open_outlined, color: context.colors.accent),
          title: const Text('Import a password file'),
          subtitle: const Text(
              '.kdbx, .passnest, .pnvault, CSV, KeePass XML, Bitwarden, '
              '1Password, Proton Pass or Enpass'),
          onTap: () => importPasswordFile(context),
        ),
      );
}
