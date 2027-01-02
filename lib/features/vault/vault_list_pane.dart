import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/models/vault_document.dart';
import '../../domain/vault/site_name.dart';
import '../../domain/vault/vault_query.dart';
import 'record_visuals.dart';

/// Searchable, filterable record list. Used by All items, Favorites and the
/// filtered views. Never renders a secret value.
class VaultListPane extends StatefulWidget {
  const VaultListPane({
    super.key,
    required this.title,
    required this.query,
    required this.onQueryChanged,
    required this.onSelect,
    required this.onNewItem,
    this.selectedId,
    this.showTypeFilters = true,
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage =
        'Add your first item. Everything you save is encrypted before it touches the disk.',
  });

  final String title;
  final VaultQuery query;
  final ValueChanged<VaultQuery> onQueryChanged;
  final ValueChanged<VaultRecord> onSelect;
  final VoidCallback onNewItem;
  final String? selectedId;
  final bool showTypeFilters;
  final String emptyTitle;
  final String emptyMessage;

  @override
  State<VaultListPane> createState() => _VaultListPaneState();
}

class _VaultListPaneState extends State<VaultListPane> {
  late final TextEditingController _searchController;

  /// The websites whose items are shown.
  final Set<String> _opened = <String>{};

  /// The records, or with [VaultQuery.bySite] the name of each website, in
  /// order, followed by its records when it is open.
  List<Object> _rows(List<VaultRecord> records) {
    if (!widget.query.bySite) {
      return records;
    }
    final sites = <String, List<VaultRecord>>{};
    for (final record in records) {
      (sites[siteName(record)] ??= <VaultRecord>[]).add(record);
    }
    final names = sites.keys.toList()
      ..sort((a, b) => a == noSite
          ? 1
          : b == noSite
              ? -1
              : a.compareTo(b));
    // What was searched for is shown without another tap.
    final all = widget.query.search.trim().isNotEmpty || names.length == 1;
    return <Object>[
      for (final name in names) ...<Object>[
        (name, sites[name]!.length, all || _opened.contains(name)),
        if (all || _opened.contains(name)) ...sites[name]!,
      ],
    ];
  }

  Widget _groupButton(BuildContext context, VaultDocument document) {
    final groups = <(String, String)>[];
    for (final c in document.visibleCategories) {
      var path = c.name;
      var parent = document.categoryById(c.parentId);
      for (var depth = 0; parent != null && depth < 20; depth++) {
        path = '${parent.name} / $path';
        parent = document.categoryById(parent.parentId);
      }
      groups.add((c.id, path));
    }
    groups.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return PopupMenuButton<String>(
      tooltip: 'Filter by group',
      onSelected: (id) => _update(id.isEmpty
          ? widget.query.copyWith(clearCategory: true)
          : widget.query.copyWith(categoryId: id)),
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: '', child: Text('All groups')),
        for (final (id, path) in groups)
          PopupMenuItem<String>(value: id, child: Text(path)),
      ],
      child: IgnorePointer(
        child: PnChip(
          label: widget.query.categoryId == null
              ? 'Group: all'
              : 'Group: ${document.categoryName(widget.query.categoryId)}',
          icon: Icons.folder_outlined,
          selected: widget.query.categoryId != null,
          onTap: () {},
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.query.search);
  }

  @override
  void didUpdateWidget(covariant VaultListPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query.search != _searchController.text) {
      _searchController.text = widget.query.search;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _update(VaultQuery next) => widget.onQueryChanged(next);

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final mobile = context.isMobileLayout;
    final padding = mobile
        ? const EdgeInsets.symmetric(horizontal: AppSpacing.lg)
        : const EdgeInsets.symmetric(horizontal: AppSpacing.xxl);

    return AnimatedBuilder(
      animation: services.vault,
      builder: (context, _) {
        final records = services.vault.applyQuery(widget.query);
        final total = services.vault.records.length;
        final rows = _rows(records);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                padding.left,
                mobile ? AppSpacing.md : AppSpacing.xxl,
                padding.right,
                AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              widget.title,
                              style: Theme.of(context).textTheme.headlineSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              '${records.length} of $total '
                              '${Formats.plural(total, 'item')}'
                              '${widget.query.isFiltering ? ' · filtered' : ''}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      PnButton(
                        label: mobile ? 'New' : 'New item',
                        icon: Icons.add_rounded,
                        compact: mobile,
                        onPressed: widget.onNewItem,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: PnSearchField(
                          controller: _searchController,
                          hint: widget.query.categoryId == null
                              ? 'Search by name, username, tag…'
                              : 'Search in this group…',
                          onChanged: (value) =>
                              _update(widget.query.copyWith(search: value)),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      _SortButton(
                        sort: widget.query.sort,
                        onChanged: (sort) =>
                            _update(widget.query.copyWith(sort: sort)),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: <Widget>[
                      _groupButton(context, services.vault.document),
                      PnChip(
                        label: 'By website',
                        icon: Icons.language_rounded,
                        selected: widget.query.bySite,
                        onTap: () => _update(widget.query
                            .copyWith(bySite: !widget.query.bySite)),
                      ),
                    ],
                  ),
                  if (widget.showTypeFilters) ...<Widget>[
                    const SizedBox(height: AppSpacing.md),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          Padding(
                            padding:
                                const EdgeInsets.only(right: AppSpacing.xs),
                            child: PnChip(
                              label: 'All',
                              selected: widget.query.types.isEmpty,
                              onTap: () => _update(
                                widget.query
                                    .copyWith(types: const <RecordType>{}),
                              ),
                            ),
                          ),
                          ...RecordType.values.map(
                            (type) => Padding(
                              padding:
                                  const EdgeInsets.only(right: AppSpacing.xs),
                              child: PnChip(
                                label: type.label,
                                icon: iconForRecordType(type),
                                selected: widget.query.types.contains(type),
                                onTap: () {
                                  final types = widget.query.types.toSet();
                                  if (!types.remove(type)) {
                                    types.add(type);
                                  }
                                  _update(widget.query.copyWith(types: types));
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (widget.query.isFiltering) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: <Widget>[
                        TextButton.icon(
                          onPressed: () {
                            _searchController.clear();
                            _update(VaultQuery(bySite: widget.query.bySite));
                          },
                          icon: const Icon(Icons.filter_alt_off_outlined,
                              size: 15),
                          label: const Text('Clear filters'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                ],
              ),
            ),
            Expanded(
              child: records.isEmpty
                  ? PnEmptyState(
                      icon: Icons.lock_outline_rounded,
                      title: widget.query.isFiltering
                          ? 'No matches'
                          : widget.emptyTitle,
                      message: widget.query.isFiltering
                          ? 'No item matches this search or filter. Try a different term.'
                          : widget.emptyMessage,
                      action: widget.query.isFiltering
                          ? PnButton(
                              label: 'Clear filters',
                              variant: PnButtonVariant.secondary,
                              icon: Icons.filter_alt_off_outlined,
                              onPressed: () {
                                _searchController.clear();
                                _update(const VaultQuery());
                              },
                            )
                          : PnButton(
                              label: 'Add an item',
                              icon: Icons.add_rounded,
                              onPressed: widget.onNewItem,
                            ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        padding.left,
                        AppSpacing.xs,
                        padding.right,
                        AppSpacing.xxl,
                      ),
                      itemCount: rows.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppSpacing.xs),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        if (row is (String, int, bool)) {
                          final (name, count, open) = row;
                          return ListTile(
                            dense: true,
                            leading: Icon(open
                                ? Icons.expand_more_rounded
                                : Icons.chevron_right_rounded),
                            title: Text(name,
                                style: Theme.of(context).textTheme.titleSmall),
                            trailing: Text('$count'),
                            onTap: () => setState(() {
                              if (!_opened.remove(name)) {
                                _opened.add(name);
                              }
                            }),
                          );
                        }
                        final record = row as VaultRecord;
                        return _RecordRow(
                          record: record,
                          selected: record.id == widget.selectedId,
                          onTap: () => widget.onSelect(record),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.record,
    required this.selected,
    required this.onTap,
  });

  final VaultRecord record;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected ? colors.elevated : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.allSm,
        side: BorderSide(
          color:
              selected ? colors.accent.withValues(alpha: 0.45) : colors.border,
          width: AppBorders.width,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          child: Row(
            children: <Widget>[
              RecordTypeBadge(type: record.type),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            record.title.isEmpty ? 'Untitled' : record.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(color: colors.textPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (record.favorite) ...<Widget>[
                          const SizedBox(width: AppSpacing.xs),
                          Icon(Icons.star_rounded,
                              size: 13, color: colors.warning),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      record.subtitle,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    Formats.date(record.updatedAt),
                    style: AppTypography.mono(
                      context,
                      size: 10.5,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    record.type.label,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort, required this.onChanged});

  final VaultSort sort;
  final ValueChanged<VaultSort> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PopupMenuButton<VaultSort>(
      tooltip: 'Sort items',
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.allSm,
        side: BorderSide(color: colors.border, width: AppBorders.width),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => VaultSort.values
          .map((value) => PopupMenuItem<VaultSort>(
                value: value,
                child: Row(
                  children: <Widget>[
                    Icon(
                      value == sort
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 14,
                      color: value == sort ? colors.accent : colors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(value.label),
                  ],
                ),
              ))
          .toList(growable: false),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.fieldFill,
          borderRadius: AppRadii.allSm,
          border: Border.all(color: colors.border, width: AppBorders.width),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.sort_rounded, size: 16, color: colors.textMuted),
            const SizedBox(width: AppSpacing.xs + 2),
            Text(
              sort.label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
