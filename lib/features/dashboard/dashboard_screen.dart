import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/security/safe_logger.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/vault/vault_query.dart';
import '../databases/open_database.dart';
import '../shell/shell_section.dart';
import '../vault/record_visuals.dart';

/// Vault overview. Deliberately exposes no secret values: only counts, health
/// signals and item names.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.onOpenSection,
    required this.onOpenRecord,
    required this.onNewItem,
    required this.onOpenVaultQuery,
  });

  final ValueChanged<ShellSection> onOpenSection;
  final ValueChanged<VaultRecord> onOpenRecord;
  final VoidCallback onNewItem;
  final ValueChanged<VaultQuery> onOpenVaultQuery;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final mobile = context.isMobileLayout;

    return AnimatedBuilder(
      animation: services.vault,
      builder: (context, _) {
        final stats = services.vault.stats;
        final categories = services.vault.document.visibleCategories;
        final recent = services.vault.recentlyUpdated;
        final lastBackup = services.settings.lastBackupAt;

        return ListView(
          padding: mobile
              ? const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xxl)
              : const EdgeInsets.all(AppSpacing.xxl),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Dashboard',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Encrypted and only on your own devices.',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                PnButton(
                  label: mobile ? 'New' : 'New item',
                  icon: Icons.add_rounded,
                  compact: mobile,
                  onPressed: onNewItem,
                ),
              ],
            ),
            if (services.session.recoveredFromBackup) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              const PnNotice(
                title: 'Recovered the last intact copy',
                message:
                    'The primary vault file was damaged, so PASSNEST opened the rotated .bak '
                    'copy. Check that your latest changes are present.',
                tone: PnToastKind.warning,
                icon: Icons.restore_rounded,
              ),
            ],
            if (services.session.storage.isLegacy) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              const ConvertNotice(),
            ],
            if (lastBackup == null) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              const PnNotice(
                title: 'No encrypted backup yet',
                message:
                    'There is no password reset. Make an encrypted backup and keep it somewhere '
                    'safe, otherwise a lost passphrase or a broken device means lost data.',
                tone: PnToastKind.warning,
                icon: Icons.backup_outlined,
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            LayoutBuilder(
              builder: (context, constraints) {
                const spacing = AppSpacing.md;
                final columns = constraints.maxWidth >= 860
                    ? 4
                    : (constraints.maxWidth >= 520 ? 2 : 2);
                final tileWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: <Widget>[
                    SizedBox(
                      width: tileWidth,
                      child: PnStatTile(
                        label: 'Items',
                        value: '${stats.total}',
                        icon: Icons.key_rounded,
                        onTap: () => onOpenSection(ShellSection.vault),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PnStatTile(
                        label: 'Favorites',
                        value: '${stats.favorites}',
                        icon: Icons.star_border_rounded,
                        tint: colors.warning,
                        onTap: () => onOpenSection(ShellSection.favorites),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PnStatTile(
                        label: 'Categories',
                        value: '${stats.categories}',
                        icon: Icons.folder_outlined,
                        tint: colors.secondary,
                        onTap: () => onOpenSection(ShellSection.categories),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PnStatTile(
                        label: 'Tags',
                        value: '${stats.tags}',
                        icon: Icons.tag_rounded,
                        tint: colors.info,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.xl),
            _SecurityCard(
              weak: stats.weakSecrets,
              reused: stats.reusedSecrets,
              duplicates: stats.duplicates,
              onReviewDuplicates: () => _showDuplicates(context),
            ),
            const SizedBox(height: AppSpacing.xl),
            PnCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PnSectionHeader(
                    title: 'By type',
                    subtitle: 'Tap a type to filter the vault.',
                    trailing: TextButton(
                      onPressed: () => onOpenSection(ShellSection.vault),
                      child: const Text('View all'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: RecordType.values
                        .map(
                          (type) => PnChip(
                            label:
                                '${type.pluralLabel} · ${stats.countOf(type)}',
                            icon: iconForRecordType(type),
                            onTap: () => onOpenVaultQuery(
                              VaultQuery(types: <RecordType>{type}),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('Recently modified',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton(
                  onPressed: () => onOpenSection(ShellSection.vault),
                  child: const Text('Open vault'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (recent.isEmpty)
              const PnCard(
                child: PnEmptyState(
                  icon: Icons.add_circle_outline_rounded,
                  title: 'Your vault is empty',
                  message:
                      'Add your first password, Wi-Fi credential, note or license key.',
                ),
              )
            else
              PnCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Column(
                  children: recent
                      .map(
                        (record) => _RecentRow(
                          record: record,
                          onTap: () => onOpenRecord(record),
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            const SizedBox(height: AppSpacing.xl),
            const PnSectionHeader(
              title: 'Quick actions',
              subtitle: 'Everything here works without internet access.',
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: <Widget>[
                _QuickAction(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Password health',
                  subtitle: 'What to change first',
                  onTap: () => onOpenSection(ShellSection.health),
                ),
                _QuickAction(
                  icon: Icons.sync_lock_rounded,
                  title: 'Local sync',
                  subtitle: services.sync.enabled
                      ? '${services.sync.connectedCount} connected now'
                      : 'PC and phone, without a cloud',
                  onTap: () => onOpenSection(ShellSection.sync),
                ),
                _QuickAction(
                  icon: Icons.delete_outline_rounded,
                  title: 'Recycle bin',
                  subtitle: '${services.vault.trash.length} deleted',
                  onTap: () => onOpenSection(ShellSection.recycleBin),
                ),
                _QuickAction(
                  icon: Icons.file_download_outlined,
                  title: 'Import',
                  subtitle: 'Browser & CSV import',
                  onTap: () => onOpenSection(ShellSection.importData),
                ),
                _QuickAction(
                  icon: Icons.phonelink_lock_rounded,
                  title: 'Autofill',
                  subtitle: 'Android & Windows setup',
                  onTap: () => onOpenSection(ShellSection.autofill),
                ),
                _QuickAction(
                  icon: Icons.settings_backup_restore_rounded,
                  title: 'Backup & restore',
                  subtitle: lastBackup == null
                      ? 'No backup created yet'
                      : 'Last backup ${Formats.relative(lastBackup)}',
                  onTap: () => onOpenSection(ShellSection.backup),
                ),
                _QuickAction(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Generator',
                  subtitle: 'Passwords and passphrases',
                  onTap: () => onOpenSection(ShellSection.generator),
                ),
                _QuickAction(
                  icon: Icons.sticky_note_2_outlined,
                  title: 'Secure notes',
                  subtitle: '${stats.countOf(RecordType.secureNote)} notes',
                  onTap: () => onOpenSection(ShellSection.secureNotes),
                ),
                _QuickAction(
                  icon: Icons.folder_outlined,
                  title: 'Categories',
                  subtitle: '${categories.length} categories',
                  onTap: () => onOpenSection(ShellSection.categories),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: <Widget>[
                Icon(Icons.wifi_off_rounded, size: 12, color: colors.textMuted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    AppServices.tagline,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.textMuted),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _showDuplicates(BuildContext context) async {
    final services = AppScope.of(context);
    final groups = services.vault.document.duplicateGroups;
    SafeLogger.debugEvent('duplicates_reviewed', fields: <String, Object?>{
      'count': groups.length,
    });
    if (groups.isEmpty) {
      showPnToast(context, 'No duplicate items found',
          kind: PnToastKind.success);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Possible duplicates'),
        content: SizedBox(
          width: 460,
          child: ListView(
            shrinkWrap: true,
            children: groups.values
                .map(
                  (group) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          group.first.title,
                          style: Theme.of(dialogContext).textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        ...group.map(
                          (record) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading:
                                RecordTypeBadge(type: record.type, size: 28),
                            title: Text(record.subtitle),
                            subtitle: Text(
                                'Updated ${Formats.date(record.updatedAt)}'),
                            onTap: () {
                              Navigator.of(dialogContext).pop();
                              onOpenRecord(record);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SecurityCard extends StatelessWidget {
  const _SecurityCard({
    required this.weak,
    required this.reused,
    required this.duplicates,
    required this.onReviewDuplicates,
  });

  final int weak;
  final int reused;
  final int duplicates;
  final VoidCallback onReviewDuplicates;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final healthy = weak == 0 && reused == 0 && duplicates == 0;

    Widget row(IconData icon, String label, int count, Color tint,
        {VoidCallback? onTap}) {
      return InkWell(
        onTap: onTap,
        borderRadius: AppRadii.allXs,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 16, color: count == 0 ? colors.success : tint),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  style:
                      textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
                ),
              ),
              PnBadge(
                label: count == 0 ? 'None' : '$count',
                color: count == 0 ? colors.success : tint,
              ),
            ],
          ),
        ),
      );
    }

    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(
            title: 'Security check',
            subtitle:
                'Calculated locally from your vault. No values are displayed.',
            trailing: PnBadge(
              label: healthy ? 'All clear' : 'Review',
              color: healthy ? colors.success : colors.warning,
              icon: healthy
                  ? Icons.check_circle_outline_rounded
                  : Icons.warning_amber_rounded,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          row(Icons.trending_down_rounded, 'Weak passwords', weak,
              colors.warning, onTap: () {
            showPnToast(
              context,
              'Weak values are marked in the detail view of each item.',
            );
          }),
          row(Icons.content_copy_rounded, 'Reused passwords', reused,
              colors.warning),
          row(Icons.filter_none_rounded, 'Possible duplicates', duplicates,
              colors.info,
              onTap: onReviewDuplicates),
          if (healthy) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'No weak, reused or duplicate values detected by the offline checks.',
              style: textTheme.bodySmall?.copyWith(color: colors.success),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.record, required this.onTap});

  final VaultRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.allXs,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: <Widget>[
            RecordTypeBadge(type: record.type, size: 32),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    record.title.isEmpty ? 'Untitled' : record.title,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(color: colors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    record.subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Text(
              Formats.relative(record.updatedAt),
              style: AppTypography.mono(
                context,
                size: 10.5,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: 220,
      child: PnCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: onTap,
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.elevated,
                borderRadius: AppRadii.allSm,
                border:
                    Border.all(color: colors.border, width: AppBorders.width),
              ),
              child: Icon(icon, size: 15, color: colors.accent),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: Theme.of(context).textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
