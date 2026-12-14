import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/security/secret_bytes.dart';
import '../../core/utils/id_generator.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../import/csv_format_detector.dart';
import '../../import/csv_parser.dart';
import '../../import/import_models.dart';
import '../../import/import_service.dart';

/// Multi-step CSV & Browser Password Import wizard:
/// File selection -> Format detection & manual column mapping -> Preview &
/// duplicate resolution -> Master passphrase verification -> Encrypted import
/// -> Summary + plaintext deletion reminder.
class ImportWizardPage extends StatefulWidget {
  const ImportWizardPage({
    super.key,
    this.preferredFormat,
    this.initialFilePath,
  });

  final ImportSourceFormat? preferredFormat;
  final String? initialFilePath;

  @override
  State<ImportWizardPage> createState() => _ImportWizardPageState();
}

enum _WizardStep { selectFile, mappingAndPreview, summary }

class _ImportWizardPageState extends State<ImportWizardPage> {
  final ImportService _importService = const ImportService();

  _WizardStep _step = _WizardStep.selectFile;
  bool _loading = false;
  bool _importing = false;
  String? _error;

  String _fileName = '';
  CsvParseResult? _parsed;
  ImportPreview? _preview;
  CsvColumnMapping? _mapping;
  DuplicateStrategy _duplicateStrategy = DuplicateStrategy.skip;
  ImportRowStatus? _statusFilter;
  ImportSummary? _summary;
  ImportCancellationToken? _cancellationToken;

  @override
  void initState() {
    super.initState();
    final initialPath = widget.initialFilePath;
    if (initialPath != null && initialPath.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadFromPath(initialPath);
      });
    }
  }

  @override
  void dispose() {
    _cancellationToken?.cancel();
    _parsed = null;
    _preview = null;
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select exported password CSV file',
        type: FileType.custom,
        allowedExtensions: const <String>['csv', 'txt'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty || !mounted) {
        return;
      }
      final file = picked.files.single;
      Uint8List? bytes = file.bytes;
      if ((bytes == null || bytes.isEmpty) &&
          file.path != null &&
          file.path!.isNotEmpty) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        setState(() => _error = 'The selected file is empty or unreadable.');
        return;
      }
      await _analyzeBytes(
        bytes: bytes,
        fileName: ImportService.sanitizeFileName(file.name),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _error = safeErrorMessage(error));
      }
    }
  }

  Future<void> _loadFromPath(String path) async {
    setState(() {
      _error = null;
    });
    try {
      final file = File(path);
      if (!await file.exists()) {
        setState(() => _error = 'That CSV file could not be found.');
        return;
      }
      final bytes = await file.readAsBytes();
      await _analyzeBytes(
        bytes: bytes,
        fileName: ImportService.sanitizeFileName(path),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _error = safeErrorMessage(error));
      }
    }
  }

  Future<void> _analyzeBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final copy = Uint8List.fromList(bytes);
    try {
      ImportService.validateFileSize(copy.length);
      final parsed = await CsvParser.parseBytesAsync(copy);
      if (!mounted) {
        return;
      }
      if (parsed.headers.isEmpty) {
        setState(() {
          _error = 'No CSV header row was detected in this file.';
          _loading = false;
        });
        return;
      }
      final services = AppScope.of(context);
      final preview = _importService.buildPreview(
        parsed: parsed,
        existingVault: services.vault.document,
        preferredHint: widget.preferredFormat,
      );
      setState(() {
        _fileName = fileName;
        _parsed = parsed;
        _preview = preview;
        _mapping = preview.mapping;
        _statusFilter = null;
        _step = _WizardStep.mappingAndPreview;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = safeErrorMessage(error);
          _loading = false;
        });
      }
    } finally {
      wipeBytes(copy);
      wipeBytes(bytes);
    }
  }

  void _updateMapping(ImportTargetField field, int? columnIndex) {
    final parsed = _parsed;
    final current = _mapping;
    if (parsed == null || current == null) {
      return;
    }
    final nextMapping = current.withField(field, columnIndex);
    final services = AppScope.of(context);
    final nextPreview = _importService.buildPreview(
      parsed: parsed,
      existingVault: services.vault.document,
      preferredHint: widget.preferredFormat,
      mappingOverride: nextMapping,
    );
    setState(() {
      _mapping = nextMapping;
      _preview = nextPreview;
    });
  }

  Future<bool> _confirmMasterPassphrase() async {
    final controller = TextEditingController();
    String? dialogError;
    var verifying = false;
    var revealed = false;

    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Verify master passphrase'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Confirm your PASSNEST master passphrase before encrypting and saving imported entries into your vault.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                PnTextField(
                  controller: controller,
                  label: 'Master passphrase',
                  obscure: !revealed,
                  mono: true,
                  autofocus: true,
                  errorText: dialogError,
                  suffix: PnIconButton(
                    icon: revealed
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    tooltip: revealed ? 'Hide' : 'Show',
                    onPressed: () => setDialogState(() => revealed = !revealed),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: verifying
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: verifying
                  ? null
                  : () async {
                      final pass = controller.text;
                      if (pass.isEmpty) {
                        setDialogState(() =>
                            dialogError = 'Enter your master passphrase.');
                        return;
                      }
                      setDialogState(() {
                        verifying = true;
                        dialogError = null;
                      });
                      try {
                        final services = AppScope.of(this.context);
                        final ok =
                            await services.session.verifyPassphrase(pass);
                        if (!dialogContext.mounted) {
                          return;
                        }
                        if (ok) {
                          controller.clear();
                          Navigator.of(dialogContext).pop(true);
                        } else {
                          setDialogState(() {
                            verifying = false;
                            dialogError =
                                'That master passphrase is not correct.';
                          });
                        }
                      } catch (error) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            verifying = false;
                            dialogError = safeErrorMessage(error);
                          });
                        }
                      }
                    },
              child: Text(verifying ? 'Verifying…' : 'Confirm & import'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return verified == true;
  }

  Future<void> _executeImport() async {
    final preview = _preview;
    if (preview == null || _importing) {
      return;
    }

    if (_duplicateStrategy == DuplicateStrategy.updateExisting &&
        preview.duplicateCount > 0) {
      final confirmed = await showPnConfirmDialog(
        context,
        title: 'Update existing entries?',
        message:
            '${preview.duplicateCount} matching vault item(s) will be updated with imported values. '
            'Existing vault IDs, creation dates, favorites and custom fields are preserved.',
        confirmLabel: 'Continue',
      );
      if (!confirmed || !mounted) {
        return;
      }
    }

    final authenticated = await _confirmMasterPassphrase();
    if (!authenticated || !mounted) {
      return;
    }

    final token = ImportCancellationToken();
    _cancellationToken = token;
    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      final services = AppScope.of(context);
      final staged = _importService.stageImport(
        preview: preview,
        existingVault: services.vault.document,
        duplicateStrategy: _duplicateStrategy,
        fileName: _fileName,
        cancellationToken: token,
      );

      if (staged.summary.cancelled || token.isCancelled) {
        if (mounted) {
          setState(() {
            _importing = false;
          });
          showPnToast(context, 'Import cancelled. Vault was not modified.');
        }
        return;
      }

      await services.vault.applyImportBatch(
        categoriesToAdd: staged.categoriesToAdd,
        recordsToAdd: staged.recordsToAdd,
        recordsToUpdate: staged.recordsToUpdate,
      );

      await services.preferences.addImportHistory(ImportHistoryEntry(
        id: IdGenerator.newId(),
        timestamp: staged.summary.completedAt,
        sourceLabel: staged.summary.sourceFormat.label,
        fileName: staged.summary.fileName,
        totalDetected: staged.summary.totalDetected,
        importedCount: staged.summary.importedCount,
        updatedCount: staged.summary.updatedCount,
        skippedCount: staged.summary.skippedCount,
        failedCount: staged.summary.failedCount,
      ));

      if (!mounted) {
        return;
      }
      setState(() {
        _summary = staged.summary;
        _parsed = null;
        _preview = null;
        _importing = false;
        _step = _WizardStep.summary;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = safeErrorMessage(error);
          _importing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.preferredFormat != null
        ? 'Import from ${widget.preferredFormat!.label}'
        : 'Import CSV passwords';

    return PnPageScaffold(
      title: title,
      maxWidth: 960,
      actions: <Widget>[
        if (_step == _WizardStep.mappingAndPreview && !_importing)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
      ],
      child: SingleChildScrollView(
        padding: PageInsets.all(context),
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_step) {
      case _WizardStep.selectFile:
        return _buildSelectFileStep(context);
      case _WizardStep.mappingAndPreview:
        return _buildMappingAndPreviewStep(context);
      case _WizardStep.summary:
        return _buildSummaryStep(context);
    }
  }

  Widget _buildSelectFileStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PnNotice(
          title: 'Local-only processing · plaintext CSV security warning',
          message:
              'Browser and password-manager CSV exports contain unencrypted plaintext passwords. '
              'PASSNEST reads your file strictly locally without any network access, encrypts imported entries '
              'with AES-256-GCM inside your vault, and never logs credentials. Delete the exported CSV file '
              'permanently as soon as import completes.',
          tone: PnToastKind.warning,
          icon: Icons.warning_amber_rounded,
        ),
        const SizedBox(height: AppSpacing.lg),
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PnSectionHeader(
                title: 'Select exported CSV file',
                subtitle: widget.preferredFormat != null
                    ? 'Choose the CSV file exported from ${widget.preferredFormat!.label}.'
                    : 'Choose a CSV file from Chrome, Edge, Firefox, Brave, Opera, Bitwarden, 1Password, KeePass, LastPass, Dashlane, or any generic CSV.',
              ),
              const SizedBox(height: AppSpacing.lg),
              if (_error != null) ...<Widget>[
                PnNotice(
                  message: _error!,
                  tone: PnToastKind.error,
                  icon: Icons.error_outline_rounded,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              Row(
                children: <Widget>[
                  PnButton(
                    label: _loading ? 'Analyzing CSV…' : 'Choose CSV file',
                    icon: Icons.upload_file_rounded,
                    loading: _loading,
                    onPressed: _loading ? null : _pickFile,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  PnButton(
                    label: 'Cancel',
                    variant: PnButtonVariant.secondary,
                    onPressed:
                        _loading ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMappingAndPreviewStep(BuildContext context) {
    final preview = _preview!;
    final colors = context.colors;
    final filteredRows = _statusFilter == null
        ? preview.rows
        : preview.rows
            .where((row) => row.status == _statusFilter)
            .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // File & format banner
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PnSectionHeader(
                title: _fileName,
                subtitle: 'Detected format: ${preview.detectedFormat.label}'
                    '${preview.hasBom ? ' · UTF-8 BOM' : ' · UTF-8'}'
                    ' · ${preview.headers.length} columns',
                trailing: PnBadge(
                  label: preview.formatConfident
                      ? 'Auto-detected'
                      : 'Check column mapping',
                  color:
                      preview.formatConfident ? colors.success : colors.warning,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: <Widget>[
                  PnButton(
                    label: 'Choose another file',
                    icon: Icons.folder_open_rounded,
                    variant: PnButtonVariant.secondary,
                    compact: true,
                    onPressed: _importing ? null : _pickFile,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Manual column mapping
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const PnSectionHeader(
                title: 'Column mapping',
                subtitle:
                    'Columns were matched automatically. Adjust any mapping below if your CSV uses custom headers.',
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: ImportTargetField.values.map((field) {
                  final selected = _mapping?.indexFor(field);
                  return SizedBox(
                    width: 210,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        PnLabel(
                          field.label,
                          required: field == ImportTargetField.password,
                        ),
                        Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: colors.fieldFill,
                            borderRadius: AppRadii.allSm,
                            border: Border.all(
                              color: colors.border,
                              width: AppBorders.width,
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int?>(
                              value: selected,
                              isExpanded: true,
                              isDense: true,
                              dropdownColor: colors.surface,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.textPrimary),
                              onChanged: _importing
                                  ? null
                                  : (value) => _updateMapping(field, value),
                              items: <DropdownMenuItem<int?>>[
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('Not mapped'),
                                ),
                                for (var i = 0; i < preview.headers.length; i++)
                                  DropdownMenuItem<int?>(
                                    value: i,
                                    child: Text(
                                      preview.headers[i].isEmpty
                                          ? 'Column ${i + 1}'
                                          : preview.headers[i],
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(growable: false),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Preview summary tiles
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            _CountChip(
              label: 'Total',
              count: preview.totalDetected,
              color: colors.info,
              selected: _statusFilter == null,
              onTap: () => setState(() => _statusFilter = null),
            ),
            _CountChip(
              label: 'Valid',
              count: preview.validCount,
              color: colors.success,
              selected: _statusFilter == ImportRowStatus.valid,
              onTap: () =>
                  setState(() => _statusFilter = ImportRowStatus.valid),
            ),
            _CountChip(
              label: 'Duplicates',
              count: preview.duplicateCount,
              color: colors.warning,
              selected: _statusFilter == ImportRowStatus.duplicate,
              onTap: () =>
                  setState(() => _statusFilter = ImportRowStatus.duplicate),
            ),
            _CountChip(
              label: 'Invalid / incomplete',
              count: preview.invalidCount,
              color: colors.danger,
              selected: _statusFilter == ImportRowStatus.invalid,
              onTap: () =>
                  setState(() => _statusFilter = ImportRowStatus.invalid),
            ),
            _CountChip(
              label: 'Cannot import',
              count: preview.unimportableCount,
              color: colors.textMuted,
              selected: _statusFilter == ImportRowStatus.unimportable,
              onTap: () =>
                  setState(() => _statusFilter = ImportRowStatus.unimportable),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // Duplicate strategy
        if (preview.duplicateCount > 0) ...<Widget>[
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const PnSectionHeader(
                  title: 'Duplicate handling',
                  subtitle:
                      'Existing passwords are never overwritten silently. Choose how to handle matching items.',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: DuplicateStrategy.values.map((strategy) {
                    return PnChip(
                      label: strategy.label,
                      selected: _duplicateStrategy == strategy,
                      onTap: _importing
                          ? null
                          : () => setState(() => _duplicateStrategy = strategy),
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _duplicateStrategy.description,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // Preview rows list (capped visually to 200 items with count note for huge CSVs)
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PnSectionHeader(
                title: 'Import preview (${filteredRows.length})',
                subtitle: filteredRows.length > 200
                    ? 'Showing first 200 rows. All ${preview.totalDetected} rows will be processed.'
                    : 'Passwords stay masked in this preview.',
              ),
              const SizedBox(height: AppSpacing.md),
              if (filteredRows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Text('No rows match the selected filter.'),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount:
                        filteredRows.length > 200 ? 200 : filteredRows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = filteredRows[index];
                      return _PreviewRowTile(
                        row: row,
                        askIndividually: _duplicateStrategy ==
                            DuplicateStrategy.askIndividually,
                        onActionChanged: (action) =>
                            setState(() => row.individualAction = action),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),

        if (_error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          PnNotice(
            message: _error!,
            tone: PnToastKind.error,
            icon: Icons.error_outline_rounded,
          ),
        ],

        const SizedBox(height: AppSpacing.xl),
        Row(
          children: <Widget>[
            Expanded(
              child: PnButton(
                label: 'Cancel import',
                variant: PnButtonVariant.secondary,
                onPressed: _importing
                    ? () => _cancellationToken?.cancel()
                    : () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: PnButton(
                label: _importing
                    ? 'Encrypting & importing…'
                    : 'Import into encrypted vault',
                icon: Icons.lock_outline_rounded,
                loading: _importing,
                onPressed: _importing ||
                        (preview.validCount == 0 && preview.duplicateCount == 0)
                    ? null
                    : _executeImport,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSummaryStep(BuildContext context) {
    final summary = _summary!;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PnNotice(
          title: 'Import completed and encrypted',
          message:
              'All imported entries have been encrypted with AES-256-GCM inside your local PASSNEST vault.',
          tone: PnToastKind.success,
          icon: Icons.check_circle_outline_rounded,
        ),
        const SizedBox(height: AppSpacing.md),
        PnNotice(
          title: 'Action required: delete the plaintext CSV file',
          message:
              'The exported file "${summary.fileName}" is unencrypted plaintext on disk. '
              'Permanently delete it (and empty your Recycle Bin / Trash) so your passwords do not remain exposed.',
          tone: PnToastKind.warning,
          icon: Icons.delete_sweep_outlined,
        ),
        const SizedBox(height: AppSpacing.lg),
        PnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PnSectionHeader(
                title: 'Import summary',
                subtitle: '${summary.sourceFormat.label} · ${summary.fileName}',
              ),
              const SizedBox(height: AppSpacing.md),
              PnInfoRow(
                label: 'Total records detected',
                value: '${summary.totalDetected}',
                mono: true,
              ),
              PnInfoRow(
                label: 'New entries imported',
                value: '${summary.importedCount}',
                mono: true,
              ),
              PnInfoRow(
                label: 'Existing entries updated',
                value: '${summary.updatedCount}',
                mono: true,
              ),
              PnInfoRow(
                label: 'Skipped (duplicates)',
                value: '${summary.skippedCount}',
                mono: true,
              ),
              PnInfoRow(
                label: 'Invalid / not imported',
                value: '${summary.failedCount}',
                mono: true,
              ),
              if (summary.createdCategories.isNotEmpty)
                PnInfoRow(
                  label: 'Categories created',
                  value: summary.createdCategories.join(', '),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Row(
          children: <Widget>[
            Expanded(
              child: PnButton(
                label: 'Done',
                icon: Icons.check_rounded,
                onPressed: () => Navigator.of(context).pop(summary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Sensitive import buffers were cleared from memory.',
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: colors.textMuted),
        ),
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.count,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PnChip(
      label: '$label · $count',
      selected: selected,
      onTap: onTap,
    );
  }
}

class _PreviewRowTile extends StatelessWidget {
  const _PreviewRowTile({
    required this.row,
    required this.askIndividually,
    required this.onActionChanged,
  });

  final ImportCandidateRow row;
  final bool askIndividually;
  final ValueChanged<IndividualDuplicateAction> onActionChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Color badgeColor;
    switch (row.status) {
      case ImportRowStatus.valid:
        badgeColor = colors.success;
      case ImportRowStatus.duplicate:
        badgeColor = colors.warning;
      case ImportRowStatus.invalid:
        badgeColor = colors.danger;
      case ImportRowStatus.unimportable:
        badgeColor = colors.textMuted;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '#${row.lineNumber}',
                style: AppTypography.mono(
                  context,
                  size: 11,
                  color: colors.textMuted,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  row.title,
                  style: Theme.of(context).textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PnBadge(label: row.status.label, color: badgeColor),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${row.primaryIdentifier}'
            '${row.website.isNotEmpty ? ' · ${row.website}' : ''}'
            '${row.password.isNotEmpty ? ' · ••••••••' : ''}',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (row.issues.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              row.issues.join(' '),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: badgeColor),
            ),
          ],
          if (askIndividually &&
              row.status == ImportRowStatus.duplicate) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              children: IndividualDuplicateAction.values.map((action) {
                return PnChip(
                  label: action.label,
                  selected: row.individualAction == action,
                  onTap: () => onActionChanged(action),
                );
              }).toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }
}
