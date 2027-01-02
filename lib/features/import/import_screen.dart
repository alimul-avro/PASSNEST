import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../import/browser_detector.dart';
import '../../import/csv_format_detector.dart';
import '../../import/import_models.dart';
import '../../import/import_service.dart';
import 'import_file_page.dart';
import 'import_wizard_page.dart';

enum _ImportTab { browser, csv, history, instructions }

/// Import Hub: Browser Import, Universal CSV Import, Import History, and
/// step-by-step Import Instructions.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  _ImportTab _tab = _ImportTab.browser;
  List<SupportedBrowserInfo> _browsers = const <SupportedBrowserInfo>[];
  bool _loadingBrowsers = true;
  List<ImportHistoryEntry> _history = const <ImportHistoryEntry>[];
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _refreshAll();
    }
  }

  Future<void> _refreshAll() async {
    final services = AppScope.of(context);
    setState(() {
      _loadingBrowsers = true;
      _history = services.preferences.readImportHistory();
    });
    final detected = await BrowserDetector.detectInstalledBrowsers();
    if (!mounted) {
      return;
    }
    setState(() {
      _browsers = detected;
      _loadingBrowsers = false;
    });
  }

  Future<void> _openWizard({
    ImportSourceFormat? preferredFormat,
    String? initialFilePath,
  }) async {
    final result = await Navigator.of(context).push<ImportSummary>(
      MaterialPageRoute<ImportSummary>(
        builder: (_) => ImportWizardPage(
          preferredFormat: preferredFormat,
          initialFilePath: initialFilePath,
        ),
      ),
    );
    if (result != null && mounted) {
      unawaited(_refreshAll());
    }
  }

  Future<void> _clearHistory() async {
    final ok = await showPnConfirmDialog(
      context,
      title: 'Clear import history?',
      message:
          'This removes only the non-sensitive import log. Your vault items are not affected.',
      confirmLabel: 'Clear log',
      destructive: true,
    );
    if (!ok || !mounted) {
      return;
    }
    final services = AppScope.of(context);
    await services.preferences.clearImportHistory();
    unawaited(_refreshAll());
    if (mounted) {
      showPnToast(context, 'Import history cleared');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final body = ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!widget.embedded) ...<Widget>[
                  Text('Import',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Import passwords from supported browsers or any password-manager CSV — completely offline.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: colors.textMuted),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                const PnNotice(
                  title: 'Security notice: plaintext browser exports',
                  message:
                      'PASSNEST never bypasses browser or OS protections to extract passwords directly. '
                      'Use each browser\'s built-in CSV export, import locally here, and permanently delete the CSV file afterward.',
                  tone: PnToastKind.warning,
                  icon: Icons.shield_outlined,
                ),
                const SizedBox(height: AppSpacing.lg),
                const ImportFileCard(),
                const SizedBox(height: AppSpacing.lg),
                PnSegmentedControl<_ImportTab>(
                  value: _tab,
                  items: const <({
                    _ImportTab value,
                    String label,
                    IconData? icon
                  })>[
                    (
                      value: _ImportTab.browser,
                      label: 'Browser Import',
                      icon: Icons.language_rounded,
                    ),
                    (
                      value: _ImportTab.csv,
                      label: 'CSV Import',
                      icon: Icons.table_chart_outlined,
                    ),
                    (
                      value: _ImportTab.history,
                      label: 'History',
                      icon: Icons.history_rounded,
                    ),
                    (
                      value: _ImportTab.instructions,
                      label: 'Instructions',
                      icon: Icons.menu_book_outlined,
                    ),
                  ],
                  onChanged: (next) => setState(() => _tab = next),
                ),
                const SizedBox(height: AppSpacing.lg),
                _buildTabContent(context),
              ],
            ),
          ),
        ),
      ],
    );

    return body;
  }

  Widget _buildTabContent(BuildContext context) {
    switch (_tab) {
      case _ImportTab.browser:
        return _buildBrowserImport(context);
      case _ImportTab.csv:
        return _buildUniversalCsvImport(context);
      case _ImportTab.history:
        return _buildHistory(context);
      case _ImportTab.instructions:
        return _buildInstructions(context);
    }
  }

  Widget _buildBrowserImport(BuildContext context) {
    final colors = context.colors;
    if (_loadingBrowsers) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.xxl),
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: PnSectionHeader(
                title: 'Supported browsers',
                subtitle:
                    'Installed browsers detected on this device. Export a CSV from your browser, then import it below.',
              ),
            ),
            PnButton(
              label: 'Rescan',
              icon: Icons.refresh_rounded,
              variant: PnButtonVariant.secondary,
              compact: true,
              onPressed: _refreshAll,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final browser in _browsers) ...<Widget>[
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.public_rounded, size: 20, color: colors.accent),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(browser.name,
                              style: Theme.of(context).textTheme.titleMedium),
                          Text(
                            browser.installed
                                ? 'Detected locally'
                                : browser.installHint,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    PnBadge(
                      label: browser.installed ? 'Installed' : 'Supported',
                      color:
                          browser.installed ? colors.success : colors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PnButton(
                      label: 'Select CSV',
                      icon: Icons.upload_file_rounded,
                      compact: true,
                      onPressed: () =>
                          _openWizard(preferredFormat: browser.format),
                    ),
                  ],
                ),
                if (browser.detectedExportFiles.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: browser.detectedExportFiles.map((filePath) {
                      final name = ImportService.sanitizeFileName(filePath);
                      return PnChip(
                        label: 'Found in Downloads: $name',
                        icon: Icons.description_outlined,
                        onTap: () => _openWizard(
                          preferredFormat: browser.format,
                          initialFilePath: filePath,
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  title: Text(
                    'How to export passwords from ${browser.name}',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.accent),
                  ),
                  children: <Widget>[
                    for (var i = 0; i < browser.exportSteps.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${i + 1}. ',
                                style: Theme.of(context).textTheme.bodySmall),
                            Expanded(
                              child: Text(
                                browser.exportSteps[i],
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );
  }

  Widget _buildUniversalCsvImport(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const PnSectionHeader(
                title: 'Universal CSV Import',
                subtitle:
                    'Import from Bitwarden, 1Password, KeePass / KeePassXC, LastPass, Dashlane, browser CSVs, or custom spreadsheets.',
              ),
              const SizedBox(height: AppSpacing.md),
              const PnInfoRow(
                label: 'Encodings',
                value: 'UTF-8 and UTF-8 with BOM',
              ),
              const PnInfoRow(
                label: 'CSV dialect',
                value:
                    'RFC 4180 · quoted fields, embedded commas, escaped quotes, multiline notes',
              ),
              const PnInfoRow(
                label: 'Mapping',
                value:
                    'Automatic header detection + manual mapping for Title, Website, Username, Email, Password, Notes, Category',
              ),
              const PnInfoRow(
                label: 'Safety',
                value:
                    'Full preview, duplicate resolution, master passphrase confirmation, atomic encrypted save',
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: <Widget>[
                  PnButton(
                    label: 'Select CSV file to import',
                    icon: Icons.upload_file_rounded,
                    onPressed: () => _openWizard(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistory(BuildContext context) {
    final colors = context.colors;
    if (_history.isEmpty) {
      return const PnCard(
        child: PnEmptyState(
          icon: Icons.history_rounded,
          title: 'No imports recorded yet',
          message:
              'Completed browser and CSV imports will appear here with non-sensitive summary counts only.',
        ),
      );
    }

    return PnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnSectionHeader(
            title: 'Import history',
            subtitle:
                'Stores dates, source types and counts only — never credentials or file paths.',
            trailing: TextButton(
              onPressed: _clearHistory,
              child: const Text('Clear'),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < _history.length; i++) ...<Widget>[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.file_download_done_rounded,
                      size: 18, color: colors.accent),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${_history[i].sourceLabel} · ${_history[i].fileName}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_history[i].importedCount} imported · '
                          '${_history[i].updatedCount} updated · '
                          '${_history[i].skippedCount} skipped · '
                          '${_history[i].failedCount} invalid',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    Formats.dateTime(_history[i].timestamp),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInstructions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: const <Widget>[
              PnSectionHeader(
                title: 'Safe import checklist',
                subtitle:
                    'Recommended steps for migrating passwords into PASSNEST.',
              ),
              SizedBox(height: AppSpacing.md),
              PnInfoRow(
                label: '1. Export locally',
                value:
                    'Use your browser or previous password manager\'s built-in CSV export on a trusted device.',
              ),
              PnInfoRow(
                label: '2. Preview & map',
                value:
                    'Review detected columns, duplicates, and invalid rows before confirming.',
              ),
              PnInfoRow(
                label: '3. Confirm & encrypt',
                value:
                    'Verify your master passphrase. PASSNEST encrypts all entries into passnest.vault atomically.',
              ),
              PnInfoRow(
                label: '4. Delete plaintext CSV',
                value:
                    'Permanently delete the unencrypted CSV file (Shift+Delete on Windows) and empty the Recycle Bin.',
              ),
              PnInfoRow(
                label: '5. Create a backup',
                value:
                    'Export a fresh encrypted .pnvault backup from Backup & Restore after migrating.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
