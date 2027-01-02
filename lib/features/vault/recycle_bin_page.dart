import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../domain/models/vault_record.dart';
import 'record_visuals.dart';

/// Deleted items, until they are deleted for good.
class RecycleBinPage extends StatelessWidget {
  const RecycleBinPage({super.key, this.embedded = false});

  final bool embedded;

  Future<void> _run(
      BuildContext context, Future<void> Function() action, String done) async {
    try {
      await action();
      if (context.mounted) {
        showPnToast(context, done, kind: PnToastKind.success);
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  Future<void> _purge(BuildContext context, [VaultRecord? record]) async {
    final vault = AppScope.of(context).vault;
    final confirmed = await showPnConfirmDialog(
      context,
      title: record == null
          ? 'Empty the recycle bin?'
          : 'Delete "${record.title}" for good?',
      message: 'This can\'t be undone here. With local sync, your other '
          'devices delete it as well.',
      confirmLabel: 'Delete for good',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await _run(context, () => vault.purgeTrash(record?.id), 'Deleted');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = AppScope.of(context).vault;
    final content = AnimatedBuilder(
      animation: vault,
      builder: (context, _) {
        final items = List<VaultRecord>.of(vault.trash)
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: embedded
                      ? const SizedBox.shrink()
                      : Text('Recycle bin',
                          style: Theme.of(context).textTheme.headlineSmall),
                ),
                if (items.isNotEmpty)
                  PnButton(
                    label: 'Empty recycle bin',
                    variant: PnButtonVariant.danger,
                    compact: true,
                    onPressed: () => _purge(context),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (items.isEmpty)
              const PnEmptyState(
                icon: Icons.delete_outline_rounded,
                title: 'The recycle bin is empty',
                message: 'Deleted items wait here until you delete them for '
                    'good.',
              ),
            for (final record in items) ...<Widget>[
              PnCard(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                child: Row(
                  children: <Widget>[
                    RecordTypeBadge(type: record.type, size: 34),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(record.title.isEmpty ? 'Untitled' : record.title,
                              style: Theme.of(context).textTheme.titleSmall),
                          Text(
                            'Deleted ${Formats.relative(record.updatedAt)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    PnIconButton(
                      icon: Icons.restore_rounded,
                      tooltip: 'Restore',
                      onPressed: () => _run(
                          context,
                          () => vault.restoreRecord(record.id),
                          'Item restored'),
                    ),
                    PnIconButton(
                      icon: Icons.delete_forever_outlined,
                      tooltip: 'Delete for good',
                      onPressed: () => _purge(context, record),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ],
        );
      },
    );
    if (embedded) {
      return content;
    }
    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: content,
          ),
        ),
      ],
    );
  }
}
