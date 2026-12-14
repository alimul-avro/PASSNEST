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
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/generator/password_strength.dart';

enum RestoreFlowMode {
  /// No vault exists yet: restore creates the first vault.
  freshInstall,

  /// A vault exists but is locked: restoring replaces it after confirmation.
  replaceLockedVault,
}

/// Two-step restore: open the encrypted backup, then choose the master
/// passphrase that will protect the restored vault on this device.
///
/// The backup passphrase is only used to decrypt the backup. The restored
/// document is always re-encrypted with a fresh data key and the new master
/// passphrase, so device-specific key material never crosses platforms.
class RestoreFlowPage extends StatefulWidget {
  const RestoreFlowPage({super.key, required this.mode});

  final RestoreFlowMode mode;

  @override
  State<RestoreFlowPage> createState() => _RestoreFlowPageState();
}

class _RestoreFlowPageState extends State<RestoreFlowPage> {
  final TextEditingController _backupPassphraseController =
      TextEditingController();
  final TextEditingController _masterController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  Uint8List? _bytes;
  RestorePlan? _plan;
  bool _busy = false;
  bool _reveal = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _backupPassphraseController.addListener(_onChanged);
    _masterController.addListener(_onChanged);
    _confirmController.addListener(_onChanged);
  }

  @override
  void dispose() {
    _backupPassphraseController
      ..removeListener(_onChanged)
      ..dispose();
    _masterController
      ..removeListener(_onChanged)
      ..dispose();
    _confirmController
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _destructive => widget.mode == RestoreFlowMode.replaceLockedVault;

  Future<void> _pickFile() async {
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _plan = null;
    });
    try {
      final bytes = await services.backup.pickBackupBytes();
      if (!mounted) {
        return;
      }
      setState(() => _bytes = bytes);
    } catch (error) {
      if (mounted) {
        setState(() => _error = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _readBackup() async {
    final bytes = _bytes;
    if (bytes == null) {
      setState(() => _error = 'Choose the encrypted backup file first.');
      return;
    }
    final passphrase = _backupPassphraseController.text;
    if (passphrase.isEmpty) {
      setState(() =>
          _error = 'Enter the passphrase used when the backup was created.');
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = await services.backup.validateBytes(
        bytes: bytes,
        passphrase: passphrase,
      );
      if (mounted) {
        setState(() => _plan = plan);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _plan = null;
          _error = safeErrorMessage(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  bool get _canRestore {
    final plan = _plan;
    if (plan == null || _busy) {
      return false;
    }
    if (Validators.masterPassphrase(_masterController.text) != null) {
      return false;
    }
    return _confirmController.text == _masterController.text;
  }

  Future<void> _restore() async {
    final plan = _plan;
    if (plan == null || !_canRestore) {
      return;
    }
    final confirmed = await showPnConfirmDialog(
      context,
      title: _destructive ? 'Replace this vault?' : 'Create this vault?',
      message: _destructive
          ? 'The vault on this device will be replaced by the backup contents. Anything '
              'stored only in the current vault will no longer be reachable. This cannot be undone.'
          : 'PASSNEST will create a vault on this device from ${plan.recordCount} '
              '${Formats.plural(plan.recordCount, 'item')}.',
      confirmLabel: _destructive ? 'Replace vault' : 'Restore vault',
      destructive: _destructive,
    );
    if (!confirmed || !mounted) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await services.session.createVaultFromRestore(
        masterPassphrase: _masterController.text,
        document: plan.document,
        replaceExisting: _destructive,
      );
      // Device-bound biometric keys belong to the previous vault; remove them
      // so an old key can never be used against the restored vault.
      await services.biometrics.removeEnrollment();
      await services.settings.setBiometricUnlockEnabled(false);
      if (!mounted) {
        return;
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
      showPnToast(
          context, 'Vault restored. Edit anything that needs attention.',
          kind: PnToastKind.success);
    } catch (error) {
      if (mounted) {
        setState(() => _error = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final assessment =
        AppScope.of(context).authService.assess(_masterController.text);
    final PasswordStrengthResult strength = assessment.strength;

    return PnPageScaffold(
      title: 'Restore encrypted backup',
      subtitle:
          'A backup from Windows can be restored on Android, and the reverse.',
      maxWidth: 680,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PnNotice(
            title: _destructive
                ? 'This replaces the current vault'
                : 'Restoring a backup',
            message: _destructive
                ? 'The current vault cannot be unlocked, so restoring will replace it. Your '
                    'current vault file is kept as a .bak copy on disk until the next write.'
                : 'You will need the passphrase that was set when the backup was exported. '
                    'The backup passphrase is separate from your master passphrase.',
            tone: _destructive ? PnToastKind.warning : PnToastKind.info,
            icon: _destructive
                ? Icons.warning_amber_rounded
                : Icons.shield_outlined,
          ),
          const SizedBox(height: AppSpacing.xl),
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PnSectionHeader(
                  title: '1 · Choose the backup file',
                  subtitle: 'Only encrypted .pnvault files are accepted.',
                  trailing: PnBadge(
                    label: _bytes == null ? 'Not selected' : 'Selected',
                    color: _bytes == null ? colors.textMuted : colors.success,
                    icon: _bytes == null
                        ? Icons.folder_open_rounded
                        : Icons.check_rounded,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: <Widget>[
                    PnButton(
                      label: _bytes == null
                          ? 'Choose file'
                          : 'Choose another file',
                      icon: Icons.folder_open_rounded,
                      variant: PnButtonVariant.secondary,
                      onPressed: _busy ? null : _pickFile,
                    ),
                    if (_bytes != null) ...<Widget>[
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        '${_bytes!.length} bytes read',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                PnTextField(
                  controller: _backupPassphraseController,
                  label: 'Backup passphrase',
                  hint: 'The passphrase you chose when exporting',
                  obscure: !_reveal,
                  mono: true,
                  required: true,
                  onSubmitted: (_) => _readBackup(),
                ),
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: PnButton(
                    label: _busy ? 'Reading…' : 'Read and verify backup',
                    icon: Icons.verified_outlined,
                    onPressed: _busy ? null : _readBackup,
                  ),
                ),
              ],
            ),
          ),
          if (_plan != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            PnCard(
              background:
                  colors.accent.withValues(alpha: colors.isDark ? 0.08 : 0.05),
              borderColor: colors.accent.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.verified_rounded,
                          size: 18, color: colors.success),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        'Backup verified',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(color: colors.success),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PnInfoRow(
                    label: 'Items',
                    value: '${_plan!.recordCount}',
                    labelWidth: 110,
                  ),
                  PnInfoRow(
                    label: 'Categories',
                    value: '${_plan!.categoryCount}',
                    labelWidth: 110,
                  ),
                  PnInfoRow(
                    label: 'Created',
                    value: Formats.dateTime(_plan!.metadata.createdAt),
                    labelWidth: 110,
                  ),
                  PnInfoRow(
                    label: 'Platform',
                    value: _plan!.metadata.sourcePlatform,
                    labelWidth: 110,
                  ),
                  PnInfoRow(
                    label: 'Schema',
                    value: 'v${_plan!.metadata.schemaVersion}',
                    labelWidth: 110,
                    mono: true,
                  ),
                ],
              ),
            ),
          ],
          if (_plan != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xl),
            PnCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const PnSectionHeader(
                    title: '2 · Protect the restored vault',
                    subtitle:
                        'The restored vault gets a new master passphrase on this device.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PnTextField(
                    controller: _masterController,
                    label: 'New master passphrase',
                    obscure: !_reveal,
                    mono: true,
                    required: true,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PnStrengthMeter(
                    score: strength.score,
                    label: strength.level.label,
                    entropyBits: strength.entropyBits,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PnTextField(
                    controller: _confirmController,
                    label: 'Confirm new master passphrase',
                    obscure: !_reveal,
                    mono: true,
                    required: true,
                    errorText: _confirmController.text.isNotEmpty &&
                            _confirmController.text != _masterController.text
                        ? 'The passphrases do not match.'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PnCheckRow(
                    title: 'Show passphrases',
                    value: _reveal,
                    onChanged: (value) => setState(() => _reveal = value),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'There is no reset for this passphrase. Keep a fresh encrypted backup.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      PnButton(
                        label: _destructive ? 'Replace vault' : 'Restore vault',
                        icon: Icons.settings_backup_restore_rounded,
                        loading: _busy,
                        onPressed: _canRestore ? _restore : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            PnNotice(
              message: _error!,
              tone: PnToastKind.error,
              icon: Icons.error_outline_rounded,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Biometric unlock is disabled after a restore because its device key is bound to '
            'the previous vault. Re-enable it in Settings once you are back in.',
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
