import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../application/database_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/theme/app_colors.dart';
import '../onboarding/create_passphrase_screen.dart';

/// Lets the person choose a database file, and shows its lock screen.
Future<void> openDatabaseFile(BuildContext context) async {
  final databases = AppScope.of(context).databases;
  try {
    final file = await const FileGateway().pick(
      title: 'Open a database',
      extensions: const <String>['kdbx', 'passnest'],
    );
    if (file == null) {
      return;
    }
    await databases.openFile(
        name: file.name, bytes: file.bytes, path: file.path);
  } catch (error) {
    if (context.mounted) {
      showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
    }
  }
}

/// Shows which database the lock screen belongs to, and switches to others.
class DatabaseSwitcher extends StatelessWidget {
  const DatabaseSwitcher({super.key, this.enabled = true});

  final bool enabled;

  Future<void> _forget(BuildContext context, KnownDatabase database) async {
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Take "${database.name}" off the list?',
      message: 'The file stays where it is: ${database.path}',
      confirmLabel: 'Take off the list',
    );
    if (confirmed && context.mounted) {
      await AppScope.of(context).databases.forget(database);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final databases = services.databases;
    final colors = context.colors;
    return AnimatedBuilder(
      animation: databases,
      builder: (context, _) {
        final current = databases.current;
        return PopupMenuButton<VoidCallback>(
          enabled: enabled,
          tooltip: 'Choose a database',
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.allSm,
            side: BorderSide(color: colors.border, width: AppBorders.width),
          ),
          onSelected: (action) => action(),
          itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
            for (final database in databases.known)
              PopupMenuItem<VoidCallback>(
                value: () async {
                  try {
                    await databases.select(database);
                  } catch (_) {
                    if (context.mounted) {
                      await _forget(context, database);
                    }
                  }
                },
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    database.path == current.path
                        ? Icons.check_rounded
                        : Icons.storage_rounded,
                    size: 18,
                  ),
                  title: Text(database.name),
                  subtitle: Text(
                    database.exists ? database.path : 'File not found',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            const PopupMenuDivider(),
            PopupMenuItem<VoidCallback>(
              value: () => openDatabaseFile(context),
              child: const Text('Open another database…'),
            ),
            PopupMenuItem<VoidCallback>(
              value: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CreatePassphraseScreen(another: true),
                ),
              ),
              child: const Text('New database…'),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: AppRadii.allSm,
              border: Border.all(color: colors.border, width: AppBorders.width),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.storage_rounded, size: 16, color: colors.accent),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    current.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Icon(Icons.expand_more_rounded,
                    size: 18, color: colors.textMuted),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Turns the vault of an older version into a KDBX database.
Future<void> convertVault(BuildContext context) async {
  final services = AppScope.of(context);
  final controller = TextEditingController();
  var busy = false;
  String? problem;
  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        Future<void> run() async {
          setDialogState(() {
            busy = true;
            problem = null;
          });
          try {
            await services.databases.convert(controller.text);
            await services.settings.setBiometricUnlockEnabled(false);
            if (dialogContext.mounted) {
              Navigator.of(dialogContext).pop(true);
            }
          } catch (error) {
            if (dialogContext.mounted) {
              setDialogState(() {
                busy = false;
                problem = safeErrorMessage(error);
              });
            }
          }
        }

        return AlertDialog(
          title: const Text('Switch to the KeePass format'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Your vault becomes a .kdbx file with the same passphrase. '
                  'KeePassXC and other KeePass apps can open it too. Your old '
                  'vault file stays in the folder of the app.',
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: controller,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Master passphrase',
                    errorText: problem,
                    errorMaxLines: 3,
                  ),
                  onSubmitted: busy ? null : (_) => run(),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed:
                  busy ? null : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: busy ? null : run,
              child: Text(busy ? 'Converting…' : 'Convert'),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
  if (done == true && context.mounted) {
    showPnToast(context, 'Your vault is now a .kdbx database',
        kind: PnToastKind.success);
  }
}

/// Offers the conversion while the vault has the older format.
class ConvertNotice extends StatelessWidget {
  const ConvertNotice({super.key});

  @override
  Widget build(BuildContext context) => PnCard(
        child: Row(
          children: <Widget>[
            const Expanded(
              child: PnSectionHeader(
                title: 'Use your vault with KeePassXC',
                subtitle:
                    'Switch to the .kdbx format. It also keeps the history of '
                    'your items and a recycle bin that other apps understand.',
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            PnButton(
              label: 'Switch',
              compact: true,
              onPressed: () => convertVault(context),
            ),
          ],
        ),
      );
}
