import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../backup/backup_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/generator/password_strength.dart';

/// Encrypted backup export and restore.
///
/// A backup is protected by its own passphrase, independent of the master
/// passphrase, and contains no device-bound key material. The same file works
/// on Windows and Android.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final TextEditingController _exportPassphrase = TextEditingController();
  final TextEditingController _exportConfirm = TextEditingController();
  final TextEditingController _restorePassphrase = TextEditingController();
  bool _reveal = false;
  bool _exportBusy = false;
  bool _restoreBusy = false;
  String? _exportError;
  String? _restoreError;
  Uint8List? _pickedBytes;
  RestorePlan? _plan;

  @override
  void initState() {
    super.initState();
    _exportPassphrase.addListener(_onChanged);
    _exportConfirm.addListener(_onChanged);
    _restorePassphrase.addListener(_onChanged);
  }

  @override
  void dispose() {
    _exportPassphrase
      ..removeListener(_onChanged)
      ..dispose();
    _exportConfirm
      ..removeListener(_onChanged)
      ..dispose();
    _restorePassphrase
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  String? get _exportPassphraseError {
    final value = _exportPassphrase.text;
    if (value.isEmpty) {
      return null;
    }
    return Validators.masterPassphrase(value, minLength: 10);
  }

  String? get _exportConfirmError {
    if (_exportConfirm.text.isEmpty ||
        _exportConfirm.text == _exportPassphrase.text) {
      return null;
    }
    return 'The passphrases do not match.';
  }

  bool get _canExport =>
      !_exportBusy &&
      _exportPassphrase.text.length >= 10 &&
      _exportPassphrase.text == _exportConfirm.text &&
      _exportPassphraseError == null;

  Future<void> _export() async {
    if (!_canExport) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _exportBusy = true;
      _exportError = null;
    });
    try {
      final path = await services.backup.saveEncryptedBackup(
        document: services.vault.document,
        passphrase: _exportPassphrase.text,
      );
      if (!mounted) {
        return;
      }
      if (path == null) {
        // The user cancelled the save dialog; nothing was written.
        return;
      }
      await services.settings.markBackupCompleted(DateTime.now());
      _exportPassphrase.clear();
      _exportConfirm.clear();
      if (!mounted) {
        return;
      }
      showPnToast(
        context,
        'Encrypted backup saved. Store it somewhere you can reach without this device.',
        kind: PnToastKind.success,
      );
    } catch (error) {
      if (mounted) {
        setState(() => _exportError = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _exportBusy = false);
      }
    }
  }

  Future<void> _pick() async {
    final services = AppScope.of(context);
    setState(() {
      _restoreBusy = true;
      _restoreError = null;
      _plan = null;
    });
    try {
      final bytes = await services.backup.pickBackupBytes();
      if (mounted) {
        setState(() => _pickedBytes = bytes);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _restoreError = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _restoreBusy = false);
      }
    }
  }

  Future<void> _verify() async {
    final bytes = _pickedBytes;
    if (bytes == null) {
      setState(() => _restoreError = 'Choose a backup file first.');
      return;
    }
    if (_restorePassphrase.text.isEmpty) {
      setState(() => _restoreError =
          'Enter the passphrase that was used for this backup.');
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _restoreBusy = true;
      _restoreError = null;
    });
    try {
      final plan = await services.backup.validateBytes(
        bytes: bytes,
        passphrase: _restorePassphrase.text,
      );
      if (mounted) {
        setState(() => _plan = plan);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _plan = null;
          _restoreError = safeErrorMessage(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _restoreBusy = false);
      }
    }
  }

  Future<void> _restore() async {
    final plan = _plan;
    if (plan == null) {
      return;
    }
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Restore this backup?',
      message: 'Your current vault will be replaced by the backup contents '
          '(${plan.recordCount} ${Formats.plural(plan.recordCount, 'item')}). '
          'Export a backup of the current vault first if you may need it.',
      confirmLabel: 'Restore vault',
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _restoreBusy = true;
      _restoreError = null;
    });
    try {
      await services.vault.restoreDocument(plan.document);
      // The device key belongs to the previous vault contents.
      await services.biometrics.removeEnrollment();
      await services.settings.setBiometricUnlockEnabled(false);
      if (!mounted) {
        return;
      }
      setState(() {
        _plan = null;
        _pickedBytes = null;
      });
      _restorePassphrase.clear();
      showPnToast(context, 'Vault restored from encrypted backup',
          kind: PnToastKind.success);
    } catch (error) {
      if (mounted) {
        setState(() => _restoreError = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _restoreBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final lastBackup = services.settings.lastBackupAt;
    final strength = PasswordStrength.evaluate(_exportPassphrase.text);

    final children = <Widget>[
      if (!widget.embedded) ...<Widget>[
        Text('Backup & restore',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'One encrypted file, portable between Windows and Android.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
      const PnNotice(
        title: 'Two different passphrases',
        message:
            'A backup has its own passphrase. Your master passphrase is not used, and the backup '
            'does not contain biometric keys, device identifiers or file paths. Keep the backup '
            'passphrase somewhere separate from the file.',
        tone: PnToastKind.info,
        icon: Icons.shield_outlined,
      ),
      const SizedBox(height: AppSpacing.md),
      PnCard(
        child: Row(
          children: <Widget>[
            Icon(Icons.schedule_rounded, size: 15, color: colors.textMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                lastBackup == null
                    ? 'No backup has been created on this device yet.'
                    : 'Last backup created ${Formats.relative(lastBackup)}.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
            ),
            if (lastBackup != null)
              PnBadge(
                label: 'Saved',
                color: colors.success,
                icon: Icons.check_rounded,
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.xl),
      PnCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const PnSectionHeader(
              title: 'Export an encrypted backup',
              subtitle:
                  'Creates a .pnvault file protected with Argon2id and AES-256-GCM.',
            ),
            const SizedBox(height: AppSpacing.lg),
            PnTextField(
              controller: _exportPassphrase,
              label: 'Backup passphrase',
              hint:
                  'At least 10 characters, different from your master passphrase',
              obscure: !_reveal,
              mono: true,
              required: true,
              errorText: _exportPassphraseError,
            ),
            if (_exportPassphrase.text.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              PnStrengthMeter(
                score: strength.score,
                label: strength.level.label,
                entropyBits: strength.entropyBits,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            PnTextField(
              controller: _exportConfirm,
              label: 'Confirm backup passphrase',
              obscure: !_reveal,
              mono: true,
              required: true,
              errorText: _exportConfirmError,
              onSubmitted: (_) => _export(),
            ),
            const SizedBox(height: AppSpacing.sm),
            PnCheckRow(
              title: 'Show passphrases',
              value: _reveal,
              onChanged: (value) => setState(() => _reveal = value),
            ),
            if (_exportError != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              PnNotice(
                message: _exportError!,
                tone: PnToastKind.error,
                icon: Icons.error_outline_rounded,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'The file is written only after it is fully encrypted.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                PnButton(
                  label: _exportBusy ? 'Encrypting…' : 'Export backup',
                  icon: Icons.save_alt_rounded,
                  loading: _exportBusy,
                  onPressed: _canExport ? _export : null,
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
              title: 'Restore from a backup',
              subtitle:
                  'Restoring replaces the vault on this device after you confirm.',
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: <Widget>[
                PnButton(
                  label: _pickedBytes == null
                      ? 'Choose backup file'
                      : 'Choose another file',
                  icon: Icons.folder_open_rounded,
                  variant: PnButtonVariant.secondary,
                  onPressed: _restoreBusy ? null : _pick,
                ),
                if (_pickedBytes != null) ...<Widget>[
                  const SizedBox(width: AppSpacing.md),
                  PnBadge(
                    label: '${_pickedBytes!.length} bytes selected',
                    color: colors.success,
                    icon: Icons.check_rounded,
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            PnTextField(
              controller: _restorePassphrase,
              label: 'Backup passphrase',
              obscure: !_reveal,
              mono: true,
              required: true,
              onSubmitted: (_) => _verify(),
            ),
            const SizedBox(height: AppSpacing.md),
            PnButton(
              label: _restoreBusy ? 'Checking…' : 'Verify backup',
              icon: Icons.verified_outlined,
              variant: PnButtonVariant.secondary,
              loading: _restoreBusy,
              onPressed: _restoreBusy ? null : _verify,
            ),
            if (_plan != null) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: AppRadii.allSm,
                  border: Border.all(
                      color: colors.accent.withValues(alpha: 0.4),
                      width: AppBorders.width),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.verified_rounded,
                            size: 16, color: colors.success),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          'Backup verified',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: colors.success),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    PnInfoRow(
                      label: 'Items',
                      value: '${_plan!.recordCount}',
                      labelWidth: 100,
                    ),
                    PnInfoRow(
                      label: 'Categories',
                      value: '${_plan!.categoryCount}',
                      labelWidth: 100,
                    ),
                    PnInfoRow(
                      label: 'Created',
                      value: Formats.dateTime(_plan!.metadata.createdAt),
                      labelWidth: 100,
                    ),
                    PnInfoRow(
                      label: 'From',
                      value: _plan!.metadata.sourcePlatform,
                      labelWidth: 100,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              PnButton(
                label: 'Restore this backup',
                icon: Icons.settings_backup_restore_rounded,
                variant: PnButtonVariant.danger,
                onPressed: _restoreBusy ? null : _restore,
              ),
            ],
            if (_restoreError != null) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              PnNotice(
                message: _restoreError!,
                tone: PnToastKind.error,
                icon: Icons.error_outline_rounded,
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      PnCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const PnSectionHeader(
              title: 'About the backup format',
              subtitle: 'passnest.backup · format version 1',
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'The file is a JSON envelope whose payload is sealed with AES-256-GCM. Its header '
              '(format version, schema version, platform, record count and KDF parameters) is '
              'authenticated, so any modification is detected and rejected. Restoring on the '
              'other platform re-encrypts the vault with a fresh key and your new master '
              'passphrase.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textSecondary, height: 1.55),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Keep at least two copies in different places. An encrypted backup is only useful '
              'if you can still find it and remember its passphrase.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textMuted, height: 1.5),
            ),
          ],
        ),
      ),
    ];

    if (widget.embedded) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }

    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}
