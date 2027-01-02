import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/brand/passnest_logo.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/vault/vault_query.dart';
import '../autofill/autofill_screen.dart';
import '../backup/backup_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../generator/generator_screen.dart';
import '../health/password_health_page.dart';
import '../import/import_screen.dart';
import '../settings/settings_screen.dart';
import '../sync/local_sync_page.dart';
import '../vault/categories_pane.dart';
import '../vault/record_detail_pane.dart';
import '../vault/record_form_page.dart';
import '../vault/record_visuals.dart';
import '../vault/recycle_bin_page.dart';
import '../vault/vault_list_pane.dart';
import 'shell_section.dart';

/// Windows: sidebar + content + optional detail panel.
/// Android: app bar + bottom navigation + touch-first lists.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Another app may have changed the database in the meantime.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _services.session.isUnlocked &&
        _services.session.isKdbx) {
      unawaited(_services.vault.mergeFromFile().catchError((Object _) => 0));
    }
  }

  static const List<ShellSection> _desktopSections = <ShellSection>[
    ShellSection.dashboard,
    ShellSection.vault,
    ShellSection.favorites,
    ShellSection.categories,
    ShellSection.secureNotes,
    ShellSection.generator,
    ShellSection.health,
    ShellSection.autofill,
    ShellSection.sync,
    ShellSection.importData,
    ShellSection.backup,
    ShellSection.recycleBin,
    ShellSection.settings,
  ];

  static const List<ShellSection> _mobileSections = <ShellSection>[
    ShellSection.dashboard,
    ShellSection.vault,
    ShellSection.favorites,
    ShellSection.generator,
    ShellSection.settings,
  ];

  ShellSection _section = ShellSection.dashboard;
  VaultQuery _query = const VaultQuery();
  String? _selectedId;

  AppServices get _services => AppScope.of(context);

  VaultRecord? get _selectedRecord {
    final id = _selectedId;
    if (id == null) {
      return null;
    }
    return _services.vault.recordById(id);
  }

  Future<void> _lock() async {
    await _services.autoLock.lockNow();
  }

  Future<void> _openForm({RecordType? type, VaultRecord? existing}) async {
    final recordType = existing?.type ?? type;
    if (recordType == null) {
      return;
    }
    final saved = await Navigator.of(context).push<VaultRecord>(
      MaterialPageRoute<VaultRecord>(
        builder: (_) => RecordFormPage(
          type: recordType,
          existing: existing,
        ),
      ),
    );
    if (saved != null && mounted && context.isWideLayout) {
      setState(() => _selectedId = saved.id);
    }
  }

  Future<void> _pickTypeAndCreate() async {
    final type = await showDialog<RecordType>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          title: const Text('New item'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: RecordType.values.map((type) {
                return ListTile(
                  shape: const RoundedRectangleBorder(
                      borderRadius: AppRadii.allSm),
                  leading: Icon(
                    iconForRecordType(type),
                    size: 20,
                    color: colors.accent,
                  ),
                  title: Text(type.label),
                  subtitle: Text(type.description),
                  onTap: () => Navigator.of(dialogContext).pop(type),
                );
              }).toList(growable: false),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
    if (type != null && mounted) {
      await _openForm(type: type);
    }
  }

  void _selectRecord(VaultRecord record) {
    if (context.isWideLayout) {
      setState(() => _selectedId = record.id);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecordDetailPage(recordId: record.id),
      ),
    );
  }

  void _openSection(ShellSection section) {
    if (context.isMobileLayout && !_mobileSections.contains(section)) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _mobilePageFor(section),
        ),
      );
      return;
    }
    setState(() {
      _section = section;
      if (section != ShellSection.vault) {
        _query = const VaultQuery();
      }
    });
  }

  Widget _mobilePageFor(ShellSection section) {
    switch (section) {
      case ShellSection.categories:
        return Scaffold(
          appBar: AppBar(title: const Text('Categories')),
          body: CategoriesPane(
            onOpenCategory: (categoryId) {
              Navigator.of(context).pop();
              setState(() {
                _section = ShellSection.vault;
                _query = VaultQuery(categoryId: categoryId);
              });
            },
            onOpenRecord: _selectRecord,
          ),
        );
      case ShellSection.secureNotes:
        return _MobileVaultPage(
          title: 'Secure notes',
          types: const <RecordType>{RecordType.secureNote},
          onOpenRecord: _selectRecord,
          onNewItem: () => _openForm(type: RecordType.secureNote),
        );
      case ShellSection.importData:
        return const PnPageScaffold(
          title: 'Import',
          maxWidth: 920,
          child: ImportScreen(embedded: true),
        );
      case ShellSection.autofill:
        return const PnPageScaffold(
          title: 'Autofill',
          maxWidth: 920,
          child: AutofillScreen(embedded: true),
        );
      case ShellSection.health:
        return PnPageScaffold(
          title: 'Password health',
          maxWidth: 860,
          child:
              PasswordHealthPage(onOpenRecord: _selectRecord, embedded: true),
        );
      case ShellSection.sync:
        return const PnPageScaffold(
          title: 'Local sync',
          maxWidth: 760,
          child: LocalSyncPage(embedded: true),
        );
      case ShellSection.recycleBin:
        return const PnPageScaffold(
          title: 'Recycle bin',
          maxWidth: 760,
          child: RecycleBinPage(embedded: true),
        );
      case ShellSection.backup:
        return const PnPageScaffold(
          title: 'Backup & restore',
          maxWidth: 760,
          child: BackupScreen(embedded: true),
        );
      case ShellSection.generator:
        return const PnPageScaffold(
          title: 'Password generator',
          maxWidth: 720,
          child: GeneratorScreen(embedded: true),
        );
      default:
        return PnPageScaffold(
            title: section.label, child: const SizedBox.shrink());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMobileLayout) {
      return _buildMobile(context);
    }
    return _buildDesktop(context);
  }

  Widget _buildDesktop(BuildContext context) {
    final colors = context.colors;
    final selected = _selectedRecord;
    final showDetail = context.isWideLayout &&
        selected != null &&
        (_section == ShellSection.vault ||
            _section == ShellSection.favorites ||
            _section == ShellSection.secureNotes ||
            _section == ShellSection.health ||
            _section == ShellSection.dashboard);
    return Scaffold(
      backgroundColor: colors.background,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Sidebar(
            section: _section,
            sections: _desktopSections,
            onSelect: _openSection,
            onLock: _lock,
          ),
          Container(width: AppBorders.width, color: colors.border),
          Expanded(
            child: ClipRect(
              child: _buildSection(_section),
            ),
          ),
          if (showDetail) ...<Widget>[
            Container(width: AppBorders.width, color: colors.border),
            SizedBox(
              width: Breakpoints.detailPanelWidth,
              child: RecordDetailPane(
                record: selected,
                onEdit: () => _openForm(existing: selected),
                onClose: () => setState(() => _selectedId = null),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    final colors = context.colors;
    final index = _mobileSections.indexOf(_section);
    final selectedIndex = index < 0 ? 0 : index;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const PassNestLogo(markSize: 26),
        actions: <Widget>[
          PnIconButton(
            icon: Icons.lock_outline_rounded,
            tooltip: 'Lock vault',
            onPressed: _lock,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(AppBorders.width),
          child: Container(height: AppBorders.width, color: colors.border),
        ),
      ),
      body: _buildSection(_mobileSections[selectedIndex]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (next) {
          setState(() {
            _section = _mobileSections[next];
            _selectedId = null;
          });
        },
        destinations: _mobileSections
            .map((section) => NavigationDestination(
                  icon: Icon(section.icon),
                  selectedIcon: Icon(section.icon),
                  label:
                      section == ShellSection.vault ? 'Vault' : section.label,
                ))
            .toList(growable: false),
      ),
    );
  }

  Widget _buildSection(ShellSection section) {
    switch (section) {
      case ShellSection.dashboard:
        return DashboardScreen(
          onOpenSection: _openSection,
          onOpenRecord: _selectRecord,
          onNewItem: _pickTypeAndCreate,
          onOpenVaultQuery: (query) => setState(() {
            _section = ShellSection.vault;
            _query = query;
          }),
        );
      case ShellSection.vault:
        return VaultListPane(
          title: _query.categoryId == null
              ? 'All items'
              : (_services.vault.document.categoryPath(_query.categoryId)),
          query: _query,
          onQueryChanged: (query) => setState(() => _query = query),
          onSelect: _selectRecord,
          onNewItem: _pickTypeAndCreate,
          selectedId: _selectedId,
          showTypeFilters: true,
        );
      case ShellSection.favorites:
        return VaultListPane(
          title: 'Favorites',
          query: _query.copyWith(favoritesOnly: true),
          onQueryChanged: (query) => setState(() => _query = query),
          onSelect: _selectRecord,
          onNewItem: _pickTypeAndCreate,
          selectedId: _selectedId,
          showTypeFilters: false,
          emptyTitle: 'No favorites yet',
          emptyMessage:
              'Star an item to keep it within easy reach. Favorites stay encrypted like everything else.',
        );
      case ShellSection.categories:
        return CategoriesPane(
          onOpenCategory: (categoryId) {
            setState(() {
              _section = ShellSection.vault;
              _query = VaultQuery(categoryId: categoryId);
            });
          },
          onOpenRecord: _selectRecord,
        );
      case ShellSection.secureNotes:
        return VaultListPane(
          title: 'Secure notes',
          query:
              _query.copyWith(types: const <RecordType>{RecordType.secureNote}),
          onQueryChanged: (query) => setState(() => _query = query),
          onSelect: _selectRecord,
          onNewItem: () => _openForm(type: RecordType.secureNote),
          selectedId: _selectedId,
          showTypeFilters: false,
          emptyTitle: 'No secure notes',
          emptyMessage:
              'Keep private text — recovery instructions, PINs, contracts — encrypted alongside your passwords.',
        );
      case ShellSection.generator:
        return const GeneratorScreen();
      case ShellSection.health:
        return PasswordHealthPage(onOpenRecord: _selectRecord);
      case ShellSection.sync:
        return const LocalSyncPage();
      case ShellSection.recycleBin:
        return const RecycleBinPage();
      case ShellSection.importData:
        return const ImportScreen();
      case ShellSection.autofill:
        return const AutofillScreen();
      case ShellSection.backup:
        return const BackupScreen();
      case ShellSection.settings:
        return SettingsScreen(onOpenSection: _openSection);
    }
  }
}

/// Full-screen filtered list used for secure notes on phones.
class _MobileVaultPage extends StatefulWidget {
  const _MobileVaultPage({
    required this.title,
    required this.types,
    required this.onOpenRecord,
    required this.onNewItem,
  });

  final String title;
  final Set<RecordType> types;
  final ValueChanged<VaultRecord> onOpenRecord;
  final VoidCallback onNewItem;

  @override
  State<_MobileVaultPage> createState() => _MobileVaultPageState();
}

class _MobileVaultPageState extends State<_MobileVaultPage> {
  VaultQuery _query = const VaultQuery();

  @override
  void initState() {
    super.initState();
    _query = VaultQuery(types: widget.types);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: VaultListPane(
        title: widget.title,
        query: _query,
        onQueryChanged: (query) => setState(() => _query = query),
        onSelect: widget.onOpenRecord,
        onNewItem: widget.onNewItem,
        showTypeFilters: false,
      ),
    );
  }
}

/// Windows sidebar. Dark navy in both themes, matching the brand sheet.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.section,
    required this.sections,
    required this.onSelect,
    required this.onLock,
  });

  final ShellSection section;
  final List<ShellSection> sections;
  final ValueChanged<ShellSection> onSelect;
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return Container(
      width: Breakpoints.sidebarWidth,
      color: colors.navSurface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xl,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: PassNestLogo(markSize: 30, onDarkSurface: true),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text(
                'Private password manager',
                style: TextStyle(
                  fontSize: 11,
                  color: colors.navMuted,
                  letterSpacing: 0.3,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                children: sections.map((item) {
                  final selected = item == section;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: selected ? colors.navSelected : Colors.transparent,
                      borderRadius: AppRadii.allSm,
                      child: InkWell(
                        borderRadius: AppRadii.allSm,
                        onTap: () => onSelect(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm + 2,
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                item.icon,
                                size: 17,
                                color: selected
                                    ? colors.navSelectedText
                                    : colors.navMuted,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  item.label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: selected
                                        ? colors.navSelectedText
                                        : colors.navText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Material(
                    color: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadii.allSm,
                      side: BorderSide(
                        color: colors.navMuted.withValues(alpha: 0.35),
                        width: AppBorders.width,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onLock,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm + 2,
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(Icons.lock_outline_rounded,
                                size: 16, color: colors.navText),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              'Lock vault',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.navText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: <Widget>[
                      Icon(Icons.shield_outlined,
                          size: 12, color: colors.navMuted),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'No account · no cloud · no tracking',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.navMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
