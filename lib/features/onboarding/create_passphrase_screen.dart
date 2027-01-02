import 'dart:io';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/validators.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/generator/password_strength.dart';
import '../../domain/models/vault_document.dart';
import '../../data/file_gateway.dart';
import '../auth/auth_scaffold.dart';
import '../databases/key_file_row.dart';

/// Master passphrase creation with confirmation, strength feedback and explicit
/// acknowledgement that the passphrase cannot be recovered.
class CreatePassphraseScreen extends StatefulWidget {
  const CreatePassphraseScreen({
    super.key,
    this.another = false,
    this.contents,
    this.suggestedName = '',
  });

  /// Items of an imported file, to fill the new database with.
  final VaultDocument? contents;
  final String suggestedName;

  /// Whether this device has a database already.
  final bool another;

  @override
  State<CreatePassphraseScreen> createState() => _CreatePassphraseScreenState();
}

class _CreatePassphraseScreenState extends State<CreatePassphraseScreen> {
  final TextEditingController _passphraseController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _revealed = false;
  bool _acknowledged = false;
  bool _busy = false;
  String? _error;
  late final TextEditingController _nameController =
      TextEditingController(text: widget.suggestedName);
  late bool _ownFormat = widget.contents != null;
  ChosenKeyFile? _keyFile;
  String? _place;

  Future<void> _choosePlace() async {
    final name = _nameController.text.trim();
    final place = await const FileGateway().askPlace(
      title: 'Where should the database be?',
      fileName:
          '${name.isEmpty ? 'PASSNEST' : name}.${_ownFormat ? 'passnest' : 'kdbx'}',
    );
    if (place != null && mounted) {
      setState(() => _place = place);
    }
  }

  @override
  void initState() {
    super.initState();
    _passphraseController.addListener(_onChanged);
    _confirmController.addListener(_onChanged);
  }

  @override
  void dispose() {
    _passphraseController
      ..removeListener(_onChanged)
      ..dispose();
    _confirmController
      ..removeListener(_onChanged)
      ..dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  String? get _confirmError {
    if (_confirmController.text.isEmpty) {
      return null;
    }
    if (_confirmController.text != _passphraseController.text) {
      return 'The passphrases do not match.';
    }
    return null;
  }

  bool get _canSubmit =>
      !_busy &&
      _acknowledged &&
      Validators.masterPassphrase(_passphraseController.text) == null &&
      _confirmController.text == _passphraseController.text &&
      _passphraseController.text.isNotEmpty;

  Future<void> _submit() async {
    if (!_canSubmit) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await services.databases.create(
        passphrase: _passphraseController.text,
        name: _nameController.text,
        path: _place,
        keyFileKey: _ownFormat ? null : _keyFile?.key,
        keyFilePath: _ownFormat ? null : _keyFile?.path,
        ownFormat: _ownFormat,
        document: widget.contents,
      );
      // The gate swaps to the vault; close any pushed setup routes so the
      // unlock screen can never reappear on top of the unlocked shell.
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = safeErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final services = AppScope.of(context);
    final assessment = services.authService.assess(_passphraseController.text);
    final strength = assessment.strength;
    final length = _passphraseController.text.length;

    return AuthScaffold(
      showBack: true,
      maxWidth: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AuthHeading(
            eyebrow: widget.another ? 'New database' : 'Step 1 of 1',
            title: 'Create your master passphrase',
            subtitle:
                'This one passphrase encrypts everything. It is never stored and never '
                'leaves this device, so nobody — including PASSNEST — can recover it for you.',
          ),
          const SizedBox(height: AppSpacing.xl),
          const PnNotice(
            title: 'Choose carefully',
            message:
                'Use several unrelated words, or a long unique phrase. Avoid names, dates, '
                'and anything you have used on another service.',
            tone: PnToastKind.warning,
            icon: Icons.priority_high_rounded,
          ),
          const SizedBox(height: AppSpacing.xl),
          if (widget.another) ...<Widget>[
            PnTextField(
              controller: _nameController,
              label: 'Name',
              hint: 'Example: Work',
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          Text('File format', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          PnSegmentedControl<bool>(
            value: _ownFormat,
            items: const <({bool value, String label, IconData? icon})>[
              (value: false, label: 'KeePass (.kdbx)', icon: null),
              (value: true, label: 'PASSNEST (.passnest)', icon: null),
            ],
            onChanged: (own) => setState(() {
              _ownFormat = own;
              _place = null;
            }),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _ownFormat
                ? 'PASSNEST\'s own encrypted file. Key files and new passkeys on '
                    'Android need the KeePass format.'
                : 'KeePassXC and other apps can open it too.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: AppSpacing.lg),
          PnTextField(
            controller: _passphraseController,
            label: 'Master passphrase',
            hint: 'At least ${Validators.minPassphraseLength} characters',
            obscure: !_revealed,
            mono: true,
            autofocus: true,
            textInputAction: TextInputAction.next,
            required: true,
            suffix: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PnIconButton(
                  icon: _revealed
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  tooltip: _revealed ? 'Hide passphrase' : 'Show passphrase',
                  onPressed: () => setState(() => _revealed = !_revealed),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          PnStrengthMeter(
            score: strength.score,
            label: strength.level.label,
            entropyBits: strength.entropyBits,
            suggestion: length == 0 || strength.suggestions.isEmpty
                ? null
                : strength.suggestions.first,
          ),
          const SizedBox(height: AppSpacing.lg),
          PnTextField(
            controller: _confirmController,
            label: 'Confirm master passphrase',
            obscure: !_revealed,
            mono: true,
            textInputAction: TextInputAction.done,
            required: true,
            errorText: _confirmError,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: AppSpacing.lg),
          _RequirementRow(
            met: length >= Validators.minPassphraseLength,
            label: 'At least ${Validators.minPassphraseLength} characters',
          ),
          _RequirementRow(
            met: length > 0 &&
                _confirmController.text == _passphraseController.text,
            label: 'Both entries match',
          ),
          _RequirementRow(
            met: strength.level != StrengthLevel.veryWeak &&
                strength.level != StrengthLevel.weak,
            label: 'Not weak by the offline strength estimate',
            optional: true,
          ),
          const SizedBox(height: AppSpacing.md),
          KeyFileRow(
            value: _keyFile,
            canCreate: true,
            onChanged: (file) => setState(() => _keyFile = file),
          ),
          if (_keyFile != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            const PnNotice(
              message:
                  'You need this file and your passphrase to open the database. '
                  'Keep a copy of it in a safe place.',
              tone: PnToastKind.warning,
            ),
          ],
          if (Platform.isWindows) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            TextButton.icon(
              style: TextButton.styleFrom(alignment: Alignment.centerLeft),
              icon: const Icon(Icons.folder_outlined, size: 16),
              label: Text(_place ?? 'Choose another place for the file'),
              onPressed: _choosePlace,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          PnCheckRow(
            value: _acknowledged,
            onChanged: (value) => setState(() => _acknowledged = value),
            title: 'I understand this passphrase cannot be recovered',
            subtitle:
                'If I forget it, the only way back in is an encrypted backup I made.',
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            AuthError(message: _error!),
          ],
          const SizedBox(height: AppSpacing.xl),
          PnButton(
            label: _busy ? 'Creating your vault…' : 'Create vault',
            icon: Icons.lock_outline_rounded,
            expand: true,
            loading: _busy,
            onPressed: _canSubmit ? _submit : null,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Creating the vault takes a moment on purpose: the key is derived '
            'with Argon2id, which makes guessing expensive.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({
    required this.met,
    required this.label,
    this.optional = false,
  });

  final bool met;
  final String label;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = met ? colors.success : colors.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        children: <Widget>[
          Icon(
            met ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 14,
            color: tint,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              optional ? '$label (recommended)' : label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: met ? colors.textSecondary : colors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}
