import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/models/vault_category.dart';
import '../../domain/models/vault_record.dart';

/// Category management. Deleting a category never deletes records: they simply
/// become uncategorized.
class CategoriesPane extends StatelessWidget {
  const CategoriesPane({
    super.key,
    required this.onOpenCategory,
    required this.onOpenRecord,
  });

  final ValueChanged<String> onOpenCategory;
  final ValueChanged<VaultRecord> onOpenRecord;

  Future<void> _create(BuildContext context, [VaultCategory? inside]) async {
    final services = AppScope.of(context);
    final name = await showPnTextPrompt(
      context,
      title:
          inside == null ? 'New category' : 'New category in "${inside.name}"',
      message: 'Group related items, for example Work, Banking or Family.',
      label: 'Category name',
      confirmLabel: 'Create',
    );
    if (name == null || !context.mounted) {
      return;
    }
    try {
      await services.vault.addCategory(name, parentId: inside?.id);
      if (context.mounted) {
        showPnToast(context, 'Category created', kind: PnToastKind.success);
      }
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  Future<void> _rename(BuildContext context, VaultCategory category) async {
    final services = AppScope.of(context);
    final name = await showPnTextPrompt(
      context,
      title: 'Rename category',
      message: 'Records stay in this category.',
      label: 'Category name',
      initialValue: category.name,
    );
    if (name == null || !context.mounted) {
      return;
    }
    try {
      await services.vault.renameCategory(category.id, name);
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  Future<void> _delete(BuildContext context, VaultCategory category) async {
    final services = AppScope.of(context);
    final count = services.vault.countForCategory(category.id);
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Delete "${category.name}"?',
      message: count == 0
          ? 'This category is empty and will be removed.'
          : '$count ${count == 1 ? 'item' : 'items'} will stay in your vault and become '
              'uncategorized. No passwords are deleted.',
      confirmLabel: 'Delete category',
      destructive: true,
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    try {
      await services.vault.deleteCategory(category.id);
      if (context.mounted) {
        showPnToast(context, 'Category deleted', kind: PnToastKind.success);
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
    final colors = context.colors;
    final mobile = context.isMobileLayout;
    final padding = mobile
        ? const EdgeInsets.all(AppSpacing.lg)
        : const EdgeInsets.all(AppSpacing.xxl);

    return AnimatedBuilder(
      animation: services.vault,
      builder: (context, _) {
        final document = services.vault.document;
        final categories = document.visibleCategories.toList()
          ..sort((a, b) => document
              .categoryPath(a.id)
              .toLowerCase()
              .compareTo(document.categoryPath(b.id).toLowerCase()));
        return ListView(
          padding: padding,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Categories',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        '${categories.length} '
                        '${categories.length == 1 ? 'category' : 'categories'} · '
                        '${services.vault.records.length} items',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                PnButton(
                  label: 'New category',
                  icon: Icons.create_new_folder_outlined,
                  onPressed: () => _create(context),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            if (categories.isEmpty)
              PnEmptyState(
                icon: Icons.folder_outlined,
                title: 'No categories yet',
                message:
                    'Categories are optional. Use them to group items like Work, Banking or Family.',
                action: PnButton(
                  label: 'Create a category',
                  icon: Icons.add_rounded,
                  onPressed: () => _create(context),
                ),
              )
            else
              for (final category in categories) ...<Widget>[
                PnCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  onTap: () => onOpenCategory(category.id),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.elevated,
                          borderRadius: AppRadii.allSm,
                          border: Border.all(
                              color: colors.border, width: AppBorders.width),
                        ),
                        child: Icon(Icons.folder_outlined,
                            size: 17, color: colors.accent),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(document.categoryPath(category.id),
                                style: Theme.of(context).textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(
                              '${services.vault.countForCategory(category.id)} '
                              '${services.vault.countForCategory(category.id) == 1 ? 'item' : 'items'}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Category actions',
                        color: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.allSm,
                          side: BorderSide(
                              color: colors.border, width: AppBorders.width),
                        ),
                        onSelected: (value) {
                          if (value == 'add') {
                            _create(context, category);
                          } else if (value == 'rename') {
                            _rename(context, category);
                          } else if (value == 'delete') {
                            _delete(context, category);
                          }
                        },
                        itemBuilder: (context) => <PopupMenuEntry<String>>[
                          const PopupMenuItem<String>(
                            value: 'add',
                            child: Text('New category inside'),
                          ),
                          const PopupMenuItem<String>(
                            value: 'rename',
                            child: Text('Rename'),
                          ),
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: Text(
                              'Delete',
                              style: TextStyle(color: colors.danger),
                            ),
                          ),
                        ],
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: colors.textMuted),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
            if (categories.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Tip: deleting a category never deletes its items. They become uncategorized and stay encrypted.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted),
              ),
            ],
          ],
        );
      },
    );
  }
}
