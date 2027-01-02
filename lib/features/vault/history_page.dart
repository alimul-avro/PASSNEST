import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_sensitive_value.dart';
import '../../design/layout/responsive.dart';
import '../../domain/models/vault_record.dart';

/// The earlier versions of an item.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.recordId});

  final String recordId;

  /// What [before] had different from [after].
  static List<({String label, String value, bool secret})> differences(
      VaultRecord before, VaultRecord after) {
    final labels = <String>{};
    return <({String label, String value, bool secret})>[
      if (before.title != after.title)
        (label: 'Name', value: before.title, secret: false),
      for (final field in before.fields)
        if (labels.add(field.key) && field.value != after.valueOf(field.key))
          (label: field.label, value: field.value, secret: field.isSecret),
      for (final field in after.fields)
        if (field.value.isNotEmpty && before.field(field.key) == null)
          (label: field.label, value: '', secret: field.isSecret),
      if (before.notes != after.notes)
        (label: 'Notes', value: before.notes, secret: false),
      if (before.attachments.length != after.attachments.length)
        (
          label: 'Files',
          value: before.attachments.map((a) => a.name).join(', '),
          secret: false
        ),
    ];
  }

  Future<void> _restore(BuildContext context, VaultRecord version) async {
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Go back to this version?',
      message: 'The current version stays in the history.',
      confirmLabel: 'Restore',
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    try {
      await AppScope.of(context).vault.restoreVersion(recordId, version);
      if (context.mounted) {
        showPnToast(context, 'Version restored', kind: PnToastKind.success);
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return AnimatedBuilder(
      animation: services.vault,
      builder: (context, _) {
        final record = services.vault.recordById(recordId);
        final versions = record?.history.reversed.toList() ?? <VaultRecord>[];
        return PnPageScaffold(
          title: 'History',
          subtitle: record?.title,
          maxWidth: 760,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (versions.isEmpty)
                const PnEmptyState(
                  icon: Icons.history_rounded,
                  title: 'No earlier versions',
                  message: 'Each time you edit this item, the version before '
                      'appears here.',
                ),
              for (var i = 0; i < versions.length; i++) ...<Widget>[
                PnCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      PnSectionHeader(
                        title: Formats.dateTime(versions[i].updatedAt),
                        subtitle: 'What was different from the next version',
                        trailing: PnButton(
                          label: 'Restore',
                          compact: true,
                          variant: PnButtonVariant.secondary,
                          onPressed: () => _restore(context, versions[i]),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      for (final change in differences(
                          versions[i], i == 0 ? record! : versions[i - 1]))
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: change.secret
                              ? PnSensitiveValue(
                                  label: change.label,
                                  value: change.value,
                                  onCopy: () => services.clipboard.copy(
                                      value: change.value, sensitive: true),
                                )
                              : PnInfoRow(
                                  label: change.label,
                                  value: change.value.isEmpty
                                      ? 'Empty'
                                      : change.value,
                                ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        );
      },
    );
  }
}
