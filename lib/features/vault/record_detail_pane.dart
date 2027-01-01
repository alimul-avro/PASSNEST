import 'dart:io';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/components/pn_qr_code.dart';
import '../../design/components/pn_sensitive_value.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_attachment.dart';
import '../../domain/models/vault_field.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/otp/otp_setup.dart';
import '../../domain/passkeys/passkey.dart';
import '../../kdbx/field_references.dart';
import '../autotype/auto_type_dialog.dart';
import 'history_page.dart';
import 'otp_widgets.dart';
import 'record_form_page.dart';
import 'record_visuals.dart';

/// Record detail used as the Windows right-hand panel and as a full page on
/// Android. Secrets are masked until explicitly revealed or copied.
class RecordDetailPane extends StatelessWidget {
  const RecordDetailPane({
    super.key,
    required this.record,
    required this.onEdit,
    this.onClose,
    this.embedded = true,
  });

  final VaultRecord record;
  final VoidCallback onEdit;
  final VoidCallback? onClose;
  final bool embedded;

  String _copyMessage(BuildContext context, String label) {
    final settings = AppScope.of(context).settings.settings;
    if (settings.clipboardClearSeconds <= 0) {
      return '$label copied';
    }
    return '$label copied · clipboard clears in ${settings.clipboardClearSeconds}s';
  }

  Future<void> _copy(
    BuildContext context,
    String value,
    String label, {
    required bool sensitive,
  }) async {
    if (value.isEmpty) {
      return;
    }
    final services = AppScope.of(context);
    await services.clipboard.copy(
      value: FieldReferences.resolve(value, services.vault.records),
      sensitive: sensitive,
    );
    if (context.mounted) {
      showPnToast(context, _copyMessage(context, label),
          kind: PnToastKind.success);
    }
  }

  Future<void> _saveFile(BuildContext context, VaultAttachment file) async {
    try {
      final path = await const FileGateway().save(
        title: 'Save a copy of the file',
        fileName: file.name,
        bytes: file.bytes,
      );
      if (path != null && context.mounted) {
        showPnToast(context, 'Saved. This copy is not encrypted.',
            kind: PnToastKind.success);
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  /// The text that phones read to join a Wi-Fi network.
  static String wifiCode(VaultRecord record) {
    String escape(String s) =>
        s.replaceAllMapped(RegExp(r'([\\;,":])'), (m) => '\\${m[1]}');
    final password = record.valueOf('password');
    return 'WIFI:T:${password.isEmpty ? 'nopass' : 'WPA'};'
        'S:${escape(record.valueOf('ssid'))};'
        '${password.isEmpty ? '' : 'P:${escape(password)};'};';
  }

  Future<void> _delete(BuildContext context) async {
    final services = AppScope.of(context);
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Delete this item?',
      message: services.vault.document.recycleBinEnabled
          ? '"${record.title}" moves to the recycle bin, where you can restore it.'
          : '"${record.title}" and all of its fields will be removed from your vault.',
      confirmLabel: 'Delete item',
      destructive: true,
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    try {
      await services.vault.deleteRecord(record.id);
      if (context.mounted) {
        showPnToast(context, 'Item deleted', kind: PnToastKind.success);
        if (onClose != null) {
          onClose!();
        } else {
          Navigator.of(context).maybePop();
        }
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, 'Could not delete the item',
            kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final category = services.vault.document.categoryPath(record.categoryId);
    final otp = OtpSetup.of(record);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            RecordTypeBadge(type: record.type, size: 42),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    record.title.isEmpty ? 'Untitled' : record.title,
                    style: Theme.of(context).textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    category.isEmpty
                        ? record.type.label
                        : '${record.type.label} · $category',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            PnIconButton(
              icon: record.favorite
                  ? Icons.star_rounded
                  : Icons.star_border_rounded,
              tooltip: record.favorite
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              color: record.favorite ? colors.warning : colors.textMuted,
              onPressed: () => services.vault.toggleFavorite(record.id),
            ),
            if (!embedded && onClose == null)
              PnIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
              )
            else if (onClose != null)
              PnIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close details',
                onPressed: onClose,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: <Widget>[
            Expanded(
              child: PnButton(
                label: 'Edit',
                icon: Icons.edit_outlined,
                variant: PnButtonVariant.secondary,
                onPressed: onEdit,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: PnButton(
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                variant: PnButtonVariant.danger,
                onPressed: () => _delete(context),
              ),
            ),
          ],
        ),
        if (record.type == RecordType.wifi ||
            record.history.isNotEmpty ||
            (Platform.isWindows &&
                record.type == RecordType.login)) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              if (Platform.isWindows && record.type == RecordType.login)
                TextButton.icon(
                  icon: const Icon(Icons.keyboard_rounded, size: 16),
                  label: const Text('Auto-type'),
                  onPressed: () => typeIntoLastWindow(context, record),
                ),
              if (record.type == RecordType.wifi)
                TextButton.icon(
                  icon: const Icon(Icons.qr_code_rounded, size: 16),
                  label: const Text('Show as QR code'),
                  onPressed: () => showQrCode(
                    context,
                    title: record.title,
                    text: wifiCode(record),
                    note: 'Scan this with a phone to join the network.',
                  ),
                ),
              if (record.history.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.history_rounded, size: 16),
                  label: Text('History (${record.history.length})'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => HistoryPage(recordId: record.id),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (record.isExpired) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          PnNotice(
            message: 'Expired ${Formats.relative(record.expiresAt)}. Change it '
                'and set a new date.',
            tone: PnToastKind.warning,
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        if (otp != null) ...<Widget>[
          OtpCodeView(
            key: ValueKey<String>(record.id),
            record: record,
            setup: otp,
            onCopy: (code) => _copy(context, code, 'Code', sensitive: true),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (Passkey.of(record) case final passkey?) ...<Widget>[
          PnInfoRow(
            label: 'Passkey',
            value: passkey.userName.isEmpty
                ? passkey.relyingParty
                : '${passkey.userName} on ${passkey.relyingParty}',
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        for (final field in record.fields.where((f) =>
            (otp == null || f.key != OtpSetup.fieldKey) &&
            !Passkey.isPasskeyField(f))) ...<Widget>[
          _DetailField(
            field: field,
            onCopy: (value) => _copy(
              context,
              value,
              field.label.isEmpty ? 'Field' : field.label,
              sensitive: field.isSecret,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (record.notes.trim().isNotEmpty) ...<Widget>[
          Text(
            'NOTES',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.7,
                  color: colors.textMuted,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: AppRadii.allSm,
              border: Border.all(color: colors.border, width: AppBorders.width),
            ),
            child: SelectableText(
              record.notes,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.textPrimary, height: 1.55),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (record.attachments.isNotEmpty) ...<Widget>[
          const PnLabel('Files'),
          for (final file in record.attachments)
            Row(
              children: <Widget>[
                Icon(Icons.insert_drive_file_outlined,
                    size: 16, color: colors.textMuted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                      '${file.name} · ${formatBytes(file.bytes.length)}',
                      overflow: TextOverflow.ellipsis),
                ),
                PnIconButton(
                  icon: Icons.save_alt_rounded,
                  tooltip: 'Save a copy',
                  onPressed: () => _saveFile(context, file),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (record.tags.isNotEmpty) ...<Widget>[
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: record.tags
                .map((tag) => PnChip(label: tag, icon: Icons.tag_rounded))
                .toList(growable: false),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: AppRadii.allSm,
            border: Border.all(color: colors.border, width: AppBorders.width),
          ),
          child: Column(
            children: <Widget>[
              PnInfoRow(
                label: 'Created',
                value: Formats.dateTime(record.createdAt),
                mono: true,
                labelWidth: 80,
              ),
              PnInfoRow(
                label: 'Modified',
                value: Formats.dateTime(record.updatedAt),
                mono: true,
                labelWidth: 80,
              ),
              if (record.expiresAt != null)
                PnInfoRow(
                  label: 'Expires',
                  value: Formats.dateTime(record.expiresAt!),
                  mono: true,
                  labelWidth: 80,
                ),
              PnInfoRow(
                label: 'Type',
                value: record.type.label,
                labelWidth: 80,
              ),
              PnInfoRow(
                label: 'Fields',
                value:
                    '${record.fields.where((f) => f.value.isNotEmpty).length} filled · '
                    '${record.secretFieldCount} secret',
                labelWidth: 80,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 12, color: colors.textMuted),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Stored encrypted in your vault. Hidden values stay masked until you reveal them.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted, height: 1.4),
              ),
            ),
          ],
        ),
      ],
    );

    if (embedded) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(record.title.isEmpty ? 'Untitled' : record.title),
        actions: <Widget>[
          PnIconButton(
            icon: record.favorite
                ? Icons.star_rounded
                : Icons.star_border_rounded,
            tooltip: 'Favorite',
            onPressed: () => services.vault.toggleFavorite(record.id),
          ),
          PnIconButton(
            icon: Icons.edit_outlined,
            tooltip: 'Edit item',
            onPressed: onEdit,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: content,
      ),
    );
  }
}

class _DetailField extends StatelessWidget {
  const _DetailField({required this.field, required this.onCopy});

  final VaultField field;
  final Future<void> Function(String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final label = field.label.isEmpty ? 'Field' : field.label;

    if (field.kind == FieldKind.codes) {
      final codes = field.value
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(growable: false);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _FieldLabel(label: label, count: codes.length),
          const SizedBox(height: AppSpacing.xs),
          if (codes.isEmpty)
            Text('No codes stored',
                style: Theme.of(context).textTheme.bodySmall)
          else
            Container(
              decoration: BoxDecoration(
                color: colors.elevated,
                borderRadius: AppRadii.allSm,
                border:
                    Border.all(color: colors.border, width: AppBorders.width),
              ),
              child: Column(
                children: codes
                    .map(
                      (code) => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                code,
                                style: AppTypography.mono(context, size: 12.5),
                              ),
                            ),
                            PnIconButton(
                              icon: Icons.copy_rounded,
                              tooltip: 'Copy this code',
                              onPressed: () => onCopy(code),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
        ],
      );
    }

    if (field.isSecret) {
      return PnSensitiveValue(
        label: label,
        value: field.value,
        large: true,
        maxLines: 1,
        onCopy: () => onCopy(field.value),
      );
    }

    if (field.kind == FieldKind.multiline) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _FieldLabel(label: label),
          const SizedBox(height: AppSpacing.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: AppRadii.allSm,
              border: Border.all(color: colors.border, width: AppBorders.width),
            ),
            child: SelectableText(
              field.value.isEmpty ? 'Not set' : field.value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: field.value.isEmpty
                        ? colors.textMuted
                        : colors.textPrimary,
                    height: 1.5,
                  ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _FieldLabel(label: label),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: <Widget>[
            Expanded(
              child: SelectableText(
                field.value.isEmpty ? 'Not set' : field.value,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: field.value.isEmpty
                          ? colors.textMuted
                          : colors.textPrimary,
                    ),
              ),
            ),
            if (field.value.isNotEmpty)
              PnIconButton(
                icon: Icons.copy_rounded,
                tooltip: 'Copy $label',
                onPressed: () => onCopy(field.value),
              ),
          ],
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, this.count});

  final String label;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: <Widget>[
        Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                letterSpacing: 0.7,
                color: colors.textMuted,
              ),
        ),
        if (count != null) ...<Widget>[
          const SizedBox(width: AppSpacing.xs),
          Text(
            '$count',
            style: AppTypography.mono(context,
                size: 10.5, color: colors.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Full-page detail used on phones and for non-wide windows.
class RecordDetailPage extends StatelessWidget {
  const RecordDetailPage({super.key, required this.recordId});

  final String recordId;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return AnimatedBuilder(
      animation: services.vault,
      builder: (context, _) {
        final record = services.vault.recordById(recordId);
        if (record == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Item')),
            body: const PnEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Item not found',
              message: 'This item was deleted or is no longer in the vault.',
            ),
          );
        }
        return RecordDetailPane(
          record: record,
          embedded: false,
          onEdit: () async {
            await Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => RecordFormPage(
                  type: record.type,
                  existing: record,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
