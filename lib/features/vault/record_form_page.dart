import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/id_generator.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/generator/password_strength.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_attachment.dart';
import '../../domain/models/vault_field.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/otp/otp_setup.dart';
import '../../domain/passkeys/passkey.dart';
import '../generator/generator_screen.dart';
import 'otp_widgets.dart';
import 'record_visuals.dart';

/// Create or edit any record type using its template plus custom fields.
class RecordFormPage extends StatefulWidget {
  const RecordFormPage({super.key, required this.type, this.existing});

  final RecordType type;
  final VaultRecord? existing;

  @override
  State<RecordFormPage> createState() => _RecordFormPageState();
}

class _RecordFormPageState extends State<RecordFormPage> {
  late VaultRecord _base;
  late final TextEditingController _titleController;
  late final TextEditingController _notesController;
  late final TextEditingController _tagController;
  final Map<String, TextEditingController> _fieldControllers =
      <String, TextEditingController>{};
  final Set<String> _revealed = <String>{};
  final Map<String, String> _errors = <String, String>{};
  List<VaultField> _customFields = <VaultField>[];
  late List<String> _tags;
  late bool _favorite;
  String? _categoryId;
  String _otp = '';
  DateTime? _expiresAt;
  List<VaultAttachment> _attachments = <VaultAttachment>[];
  bool _saving = false;
  String? _formError;
  bool _dirty = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    _base = widget.existing ?? VaultRecord.create(type: widget.type);
    // Make sure every current template field exists, so records created by an
    // older build still open with the full form.
    final fields = List<VaultField>.from(_base.fields);
    for (final spec in widget.type.template) {
      if (!fields.any((field) => field.key == spec.key)) {
        fields.add(spec.create());
      }
    }
    _base = _base.copyWith(fields: fields);
    for (final field in fields) {
      _fieldControllers[field.key] = TextEditingController(text: field.value);
    }
    _customFields = fields
        .where((field) => field.isCustom && !Passkey.isPasskeyField(field))
        .toList(growable: true);
    _titleController = TextEditingController(text: _base.title);
    _notesController = TextEditingController(text: _base.notes);
    _tagController = TextEditingController();
    _tags = List<String>.from(_base.tags);
    _favorite = _base.favorite;
    _categoryId = _base.categoryId;
    _otp = _base.valueOf(OtpSetup.fieldKey);
    _expiresAt = _base.expiresAt;
    _attachments = List<VaultAttachment>.of(_base.attachments);
    _titleController.addListener(_markDirty);
    _notesController.addListener(_markDirty);
  }

  @override
  void dispose() {
    _titleController
      ..removeListener(_markDirty)
      ..dispose();
    _notesController
      ..removeListener(_markDirty)
      ..dispose();
    _tagController.dispose();
    for (final controller in _fieldControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty) {
      setState(() => _dirty = true);
    }
  }

  Future<void> _copyValue(String value, String label) async {
    if (value.isEmpty) {
      return;
    }
    final services = AppScope.of(context);
    await services.clipboard.copy(value: value, sensitive: true);
    if (!mounted) {
      return;
    }
    showPnToast(context, '$label copied', kind: PnToastKind.success);
  }

  Future<void> _generateInto(String key) async {
    final generated = await showGeneratorDialog(context);
    if (generated == null || !mounted) {
      return;
    }
    _fieldControllers[key]?.text = generated;
    setState(() {
      _revealed.add(key);
      _dirty = true;
    });
  }

  Future<void> _addCustomField() async {
    final labelController = TextEditingController();
    final valueController = TextEditingController();
    var secret = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add custom field'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PnTextField(
                  controller: labelController,
                  label: 'Field name',
                  hint: 'PIN, security answer, account number…',
                  autofocus: true,
                ),
                const SizedBox(height: AppSpacing.md),
                PnTextField(
                  controller: valueController,
                  label: 'Value',
                  maxLines: 3,
                  minLines: 1,
                ),
                const SizedBox(height: AppSpacing.sm),
                PnCheckRow(
                  title: 'Hide this value by default',
                  subtitle: 'Masks the field and excludes it from search.',
                  value: secret,
                  onChanged: (next) => setDialogState(() => secret = next),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (labelController.text.trim().isEmpty) {
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Add field'),
            ),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      final label = labelController.text.trim();
      final value = valueController.text;
      final key = 'custom_${IdGenerator.newId()}';
      final field = VaultField(
        key: key,
        label: label,
        value: value,
        kind: secret ? FieldKind.secret : FieldKind.text,
        sensitive: secret,
        isCustom: true,
      );
      setState(() {
        _customFields.add(field);
        _fieldControllers[key] = TextEditingController(text: value);
        _dirty = true;
      });
    }
    labelController.dispose();
    valueController.dispose();
  }

  void _removeCustomField(VaultField field) {
    setState(() {
      _customFields.removeWhere((item) => item.key == field.key);
      _fieldControllers.remove(field.key)?.dispose();
      _dirty = true;
    });
  }

  Future<void> _addFile() async {
    try {
      final file = await const FileGateway().pick(title: 'Add a file');
      if (file == null || !mounted) {
        return;
      }
      if (file.bytes.length > VaultAttachment.maxBytes) {
        throw const ValidationException('Files can have up to 10 MB.');
      }
      var name = file.name;
      for (var i = 2; _attachments.any((a) => a.name == name); i++) {
        name = '($i) ${file.name}';
      }
      setState(() {
        _attachments.add(VaultAttachment(name: name, bytes: file.bytes));
        _dirty = true;
      });
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _expiresAt?.toLocal() ?? now.add(const Duration(days: 90)),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 50),
    );
    if (date != null) {
      setState(() {
        _expiresAt = DateTime(date.year, date.month, date.day, 23, 59).toUtc();
        _dirty = true;
      });
    }
  }

  void _addTag() {
    final raw = _tagController.text.trim();
    if (raw.isEmpty) {
      return;
    }
    final normalized = raw.length > 24 ? raw.substring(0, 24) : raw;
    final exists =
        _tags.any((tag) => tag.toLowerCase() == normalized.toLowerCase());
    if (!exists) {
      setState(() {
        _tags.add(normalized);
        _dirty = true;
      });
    }
    _tagController.clear();
  }

  String? _validateField(VaultFieldSpec spec, String value) {
    switch (spec.kind) {
      case FieldKind.email:
        return Validators.email(value);
      case FieldKind.url:
        return Validators.url(value);
      case FieldKind.phone:
        return Validators.phone(value);
      case FieldKind.date:
        return Validators.isoDate(value);
      case FieldKind.text:
      case FieldKind.secret:
      case FieldKind.multiline:
      case FieldKind.codes:
      case FieldKind.otp:
        return null;
    }
  }

  VaultRecord _buildRecord() {
    final fields = <VaultField>[];
    for (final spec in widget.type.template) {
      final existing = _base.field(spec.key) ?? spec.create();
      fields.add(existing.copyWith(
        value: _fieldControllers[spec.key]?.text ?? existing.value,
      ));
    }
    for (final custom in _customFields) {
      fields.add(custom.copyWith(
        value: _fieldControllers[custom.key]?.text ?? custom.value,
      ));
    }
    if (_otp.isNotEmpty) {
      fields.add(OtpSetup.toField(_otp));
    }
    // Fields that this form doesn't show must not get lost.
    for (final field in _base.fields) {
      if (!field.isCustom &&
          field.key != OtpSetup.fieldKey &&
          !fields.any((f) => f.key == field.key)) {
        fields.add(field);
      }
    }
    return _base.copyWith(
      title: _titleController.text.trim(),
      fields: fields,
      notes: _notesController.text,
      tags: List<String>.from(_tags),
      favorite: _favorite,
      categoryId: _categoryId,
      clearCategory: _categoryId == null,
      expiresAt: _expiresAt,
      clearExpiry: _expiresAt == null,
      attachments: List<VaultAttachment>.of(_attachments),
      updatedAt: DateTime.now().toUtc(),
    );
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final services = AppScope.of(context);
    final errors = <String, String>{};
    final titleError = Validators.title(_titleController.text);
    if (titleError != null) {
      errors['__title'] = titleError;
    }
    for (final spec in widget.type.template) {
      final error =
          _validateField(spec, _fieldControllers[spec.key]?.text ?? '');
      if (error != null) {
        errors[spec.key] = error;
      }
    }
    if (errors.isNotEmpty) {
      setState(() {
        _errors
          ..clear()
          ..addAll(errors);
      });
      return;
    }
    setState(() {
      _errors.clear();
      _formError = null;
    });

    final candidate = _buildRecord();
    final duplicates = services.vault.duplicatesOf(candidate);
    if (duplicates.isNotEmpty) {
      final proceed = await showPnConfirmDialog(
        context,
        title: 'Possible duplicate',
        message:
            'A similar item already exists: "${duplicates.first.title}". Save this one anyway?',
        confirmLabel: 'Save anyway',
      );
      if (!proceed || !mounted) {
        return;
      }
    }

    setState(() => _saving = true);
    try {
      if (_isNew) {
        await services.vault.addRecord(candidate);
      } else {
        await services.vault.updateRecord(candidate);
      }
      if (!mounted) {
        return;
      }
      showPnToast(context, _isNew ? 'Item added' : 'Changes saved',
          kind: PnToastKind.success);
      Navigator.of(context).pop(candidate);
    } catch (error) {
      if (mounted) {
        setState(() => _formError = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmDiscard() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await showPnConfirmDialog(
      context,
      title: 'Discard changes?',
      message: 'Your edits to this item have not been saved.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (discard && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final services = AppScope.of(context);
    final document = services.vault.document;
    final categories = document.visibleCategories.toList()
      ..sort((a, b) => document
          .categoryPath(a.id)
          .toLowerCase()
          .compareTo(document.categoryPath(b.id).toLowerCase()));
    final strength = _passwordStrength();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmDiscard();
        }
      },
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: _confirmDiscard,
          ),
          title: Text(
              _isNew ? 'New ${widget.type.label.toLowerCase()}' : 'Edit item'),
          actions: <Widget>[
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.lg),
              child: Center(
                child: PnButton(
                  label: _saving ? 'Saving…' : 'Save',
                  icon: Icons.check_rounded,
                  loading: _saving,
                  compact: true,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.xxl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        RecordTypeBadge(type: widget.type, size: 42),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(widget.type.label,
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 2),
                              Text(
                                widget.type.description,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    PnCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          PnTextField(
                            controller: _titleController,
                            label: 'Name',
                            hint: 'Example: ProtonMail, Home Wi-Fi',
                            required: true,
                            errorText: _errors['__title'],
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const PnLabel('Category'),
                                    Container(
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.md),
                                      decoration: BoxDecoration(
                                        color: colors.fieldFill,
                                        borderRadius: AppRadii.allSm,
                                        border: Border.all(
                                          color: colors.border,
                                          width: AppBorders.width,
                                        ),
                                      ),
                                      child: DropdownButtonHideUnderline(
                                        child: DropdownButton<String?>(
                                          value: categories.any(
                                                  (c) => c.id == _categoryId)
                                              ? _categoryId
                                              : null,
                                          isExpanded: true,
                                          isDense: true,
                                          dropdownColor: colors.surface,
                                          icon: Icon(Icons.expand_more_rounded,
                                              size: 18,
                                              color: colors.textMuted),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                  color: colors.textPrimary),
                                          onChanged: (value) => setState(() {
                                            _categoryId = value;
                                            _dirty = true;
                                          }),
                                          items: <DropdownMenuItem<String?>>[
                                            const DropdownMenuItem<String?>(
                                              value: null,
                                              child: Text('No category'),
                                            ),
                                            ...categories.map(
                                              (category) =>
                                                  DropdownMenuItem<String?>(
                                                value: category.id,
                                                child: Text(
                                                  document.categoryPath(
                                                      category.id),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const PnLabel('Favorite'),
                                    PnCheckRow(
                                      title: 'Pin to favorites',
                                      value: _favorite,
                                      onChanged: (value) => setState(() {
                                        _favorite = value;
                                        _dirty = true;
                                      }),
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
                    PnCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const PnSectionHeader(
                            title: 'Details',
                            subtitle:
                                'Hidden fields stay masked in the vault and are excluded from search.',
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          for (final spec in widget.type.template) ...<Widget>[
                            _buildTemplateField(spec),
                            if (spec.key == widget.type.primarySecretKey &&
                                (widget.type == RecordType.login ||
                                    widget.type == RecordType.wifi) &&
                                _passwordStrengthValue()
                                    .isNotEmpty) ...<Widget>[
                              const SizedBox(height: AppSpacing.sm),
                              PnStrengthMeter(
                                score: strength.score,
                                label: strength.level.label,
                                entropyBits: strength.entropyBits,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          if (widget.type == RecordType.login ||
                              _otp.isNotEmpty) ...<Widget>[
                            const PnLabel('One-time code (2FA)'),
                            OtpSetupRow(
                              value: _otp,
                              onChanged: (value) => setState(() {
                                _otp = value;
                                _dirty = true;
                              }),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          const Divider(),
                          const SizedBox(height: AppSpacing.md),
                          PnSectionHeader(
                            title: 'Custom fields',
                            subtitle: 'Any extra information this item needs.',
                            trailing: PnButton(
                              label: 'Add field',
                              icon: Icons.add_rounded,
                              variant: PnButtonVariant.secondary,
                              compact: true,
                              onPressed: _addCustomField,
                            ),
                          ),
                          if (_customFields.isEmpty)
                            Padding(
                              padding:
                                  const EdgeInsets.only(top: AppSpacing.md),
                              child: Text(
                                'No custom fields yet.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          for (final field in _customFields) ...<Widget>[
                            const SizedBox(height: AppSpacing.md),
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              decoration: BoxDecoration(
                                color: colors.elevated,
                                borderRadius: AppRadii.allSm,
                                border: Border.all(
                                    color: colors.border,
                                    width: AppBorders.width),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        field.isSecret
                                            ? Icons.visibility_off_outlined
                                            : Icons.notes_rounded,
                                        size: 14,
                                        color: colors.textMuted,
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                      Expanded(
                                        child: Text(
                                          field.label,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                  color: colors.textMuted),
                                        ),
                                      ),
                                      PnIconButton(
                                        icon: Icons.delete_outline_rounded,
                                        tooltip: 'Remove field',
                                        onPressed: () =>
                                            _removeCustomField(field),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  PnTextField(
                                    controller: _fieldControllers[field.key]!,
                                    obscure: field.isSecret &&
                                        !_revealed.contains(field.key),
                                    mono: field.isSecret,
                                    maxLines: field.isSecret ? 1 : 3,
                                    minLines: 1,
                                    onChanged: (_) => _markDirty(),
                                    suffix: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        if (field.isSecret)
                                          PnIconButton(
                                            icon: _revealed.contains(field.key)
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                            tooltip: 'Show or hide',
                                            onPressed: () => setState(() {
                                              if (!_revealed
                                                  .remove(field.key)) {
                                                _revealed.add(field.key);
                                              }
                                            }),
                                          ),
                                        PnIconButton(
                                          icon: Icons.copy_rounded,
                                          tooltip: 'Copy value',
                                          onPressed: () => _copyValue(
                                            _fieldControllers[field.key]
                                                    ?.text ??
                                                '',
                                            field.label,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    PnCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          PnSectionHeader(
                            title: 'Files',
                            subtitle: 'Encrypted with the item, up to 10 MB '
                                'each.',
                            trailing: PnButton(
                              label: 'Add file',
                              icon: Icons.attach_file_rounded,
                              variant: PnButtonVariant.secondary,
                              compact: true,
                              onPressed: _addFile,
                            ),
                          ),
                          for (final file in _attachments)
                            Row(
                              children: <Widget>[
                                Icon(Icons.insert_drive_file_outlined,
                                    size: 16, color: colors.textMuted),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    '${file.name} · ${formatBytes(file.bytes.length)}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                PnIconButton(
                                  icon: Icons.delete_outline_rounded,
                                  tooltip: 'Remove file',
                                  onPressed: () => setState(() {
                                    _attachments.remove(file);
                                    _dirty = true;
                                  }),
                                ),
                              ],
                            ),
                          const SizedBox(height: AppSpacing.md),
                          const Divider(),
                          const SizedBox(height: AppSpacing.md),
                          PnSectionHeader(
                            title: 'Expires',
                            subtitle: _expiresAt == null
                                ? 'Never'
                                : Formats.dateTime(_expiresAt!),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (_expiresAt != null)
                                  PnIconButton(
                                    icon: Icons.close_rounded,
                                    tooltip: 'Never expires',
                                    onPressed: () => setState(() {
                                      _expiresAt = null;
                                      _dirty = true;
                                    }),
                                  ),
                                PnButton(
                                  label: 'Choose date',
                                  variant: PnButtonVariant.secondary,
                                  compact: true,
                                  onPressed: _pickExpiry,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    PnCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const PnSectionHeader(
                            title: 'Notes',
                            subtitle:
                                'Optional private notes, encrypted with the item.',
                          ),
                          const SizedBox(height: AppSpacing.md),
                          PnTextField(
                            controller: _notesController,
                            hint:
                                'Anything you want to remember about this item',
                            maxLines: 5,
                            minLines: 3,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          const PnLabel('Tags'),
                          Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            children: _tags
                                .map((tag) => PnChip(
                                      label: tag,
                                      onRemove: () => setState(() {
                                        _tags.remove(tag);
                                        _dirty = true;
                                      }),
                                    ))
                                .toList(growable: false),
                          ),
                          if (_tags.isNotEmpty)
                            const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: PnTextField(
                                  controller: _tagController,
                                  hint: 'Add a tag and press Enter',
                                  onSubmitted: (_) => _addTag(),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              PnButton(
                                label: 'Add',
                                variant: PnButtonVariant.secondary,
                                onPressed: _addTag,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_formError != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.md),
                      PnNotice(
                        message: _formError!,
                        tone: PnToastKind.error,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: PnButton(
                            label: 'Cancel',
                            variant: PnButtonVariant.secondary,
                            onPressed: _confirmDiscard,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: PnButton(
                            label: _isNew ? 'Add item' : 'Save changes',
                            icon: Icons.check_rounded,
                            loading: _saving,
                            onPressed: _saving ? null : _save,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _passwordStrengthValue() {
    final key = widget.type.primarySecretKey;
    if (key == null) {
      return '';
    }
    return _fieldControllers[key]?.text ?? '';
  }

  PasswordStrengthResult _passwordStrength() =>
      PasswordStrength.evaluate(_passwordStrengthValue());

  Widget _buildTemplateField(VaultFieldSpec spec) {
    final controller = _fieldControllers[spec.key]!;
    final error = _errors[spec.key];
    if (spec.kind == FieldKind.secret) {
      final revealed = _revealed.contains(spec.key);
      return PnTextField(
        controller: controller,
        label: spec.label,
        hint: spec.hint,
        obscure: !revealed,
        mono: true,
        errorText: error,
        onChanged: (_) => _markDirty(),
        suffix: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PnIconButton(
              icon: revealed
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              tooltip: revealed ? 'Hide' : 'Show',
              onPressed: () => setState(() {
                if (!_revealed.remove(spec.key)) {
                  _revealed.add(spec.key);
                }
              }),
            ),
            PnIconButton(
              icon: Icons.auto_awesome_outlined,
              tooltip: 'Generate a strong value',
              onPressed: () => _generateInto(spec.key),
            ),
            PnIconButton(
              icon: Icons.copy_rounded,
              tooltip: 'Copy',
              onPressed: () => _copyValue(controller.text, spec.label),
            ),
          ],
        ),
      );
    }
    if (spec.kind == FieldKind.multiline || spec.kind == FieldKind.codes) {
      return PnTextField(
        controller: controller,
        label: spec.label,
        hint: spec.hint,
        maxLines: spec.maxLines,
        minLines: 4,
        helper: spec.kind == FieldKind.codes
            ? 'One code per line. Each line can be copied separately from the item view.'
            : null,
        errorText: error,
        onChanged: (_) => _markDirty(),
      );
    }
    final keyboardType = switch (spec.kind) {
      FieldKind.email => TextInputType.emailAddress,
      FieldKind.url => TextInputType.url,
      FieldKind.phone => TextInputType.phone,
      FieldKind.date => TextInputType.datetime,
      _ => TextInputType.text,
    };
    return PnTextField(
      controller: controller,
      label: spec.label,
      hint: spec.kind == FieldKind.date ? 'YYYY-MM-DD' : spec.hint,
      keyboardType: keyboardType,
      errorText: error,
      onChanged: (_) => _markDirty(),
    );
  }
}
