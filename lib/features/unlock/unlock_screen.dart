import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../application/auth_service.dart';
import '../../application/biometric_service.dart';
import '../../application/database_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../auth/auth_scaffold.dart';
import '../backup/restore_flow_page.dart';
import '../databases/key_file_row.dart';
import '../databases/open_database.dart';
import '../sync/phone_unlock_dialog.dart';

/// Vault unlock: master passphrase first, biometrics as an optional shortcut.
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final TextEditingController _passphraseController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _revealed = false;
  bool _busy = false;
  String? _error;
  bool _biometricAvailable = false;
  BiometricStatus? _biometricStatus;
  Duration? _cooldown;
  Timer? _cooldownTimer;
  bool _probed = false;
  ChosenKeyFile? _keyFile;
  String? _shownDatabase;

  /// Prepares the screen for the database that is chosen now.
  Future<void> _databaseChanged() async {
    final current = AppScope.of(context).databases.current;
    if (current.path == _shownDatabase) {
      return;
    }
    _shownDatabase = current.path;
    _passphraseController.clear();
    setState(() {
      _keyFile = null;
      _error = null;
      _biometricAvailable = false;
    });
    unawaited(_probeBiometrics());
    final keyFilePath = current.keyFilePath;
    if (keyFilePath != null) {
      final keyFile = await ChosenKeyFile.fromPath(keyFilePath);
      if (mounted && _shownDatabase == current.path) {
        setState(() => _keyFile = keyFile);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_probed) {
      return;
    }
    _probed = true;
    _databases = AppScope.of(context).databases..addListener(_databaseChanged);
    unawaited(Future<void>.microtask(() {
      if (mounted) {
        _databaseChanged();
      }
    }));
    _refreshCooldown();
    _cooldownTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _refreshCooldown());
  }

  DatabaseService? _databases;

  @override
  void dispose() {
    _databases?.removeListener(_databaseChanged);
    _cooldownTimer?.cancel();
    _passphraseController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _probeBiometrics() async {
    final services = AppScope.of(context);
    final status = await services.biometrics.status();
    final enrolled = await services.biometrics.hasEnrollment();
    if (!mounted) {
      return;
    }
    setState(() {
      _biometricStatus = status;
      _biometricAvailable = enrolled && status == BiometricStatus.available;
    });
  }

  void _refreshCooldown() {
    final services = AppScope.of(context);
    final remaining = services.authService.remainingCooldown();
    if (remaining != _cooldown && mounted) {
      setState(() => _cooldown = remaining);
    }
  }

  Future<void> _unlock() async {
    if (_busy) {
      return;
    }
    final passphrase = _passphraseController.text;
    final keyFile = _keyFile;
    if (passphrase.isEmpty && keyFile == null) {
      setState(() => _error = 'Enter your master passphrase.');
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await services.session.unlock(passphrase, keyFileKey: keyFile?.key);
      _passphraseController.clear();
      await services.databases.rememberKeyFile(keyFile?.path);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = safeErrorMessage(error));
      _refreshCooldown();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (services.session.isUnlocked) {
          _focusNode.unfocus();
        }
      }
    }
  }

  Future<void> _unlockWithBiometrics() async {
    if (_busy) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await services.biometrics.authenticateAndReadKey();
      if (!mounted) {
        return;
      }
      if (key == null) {
        setState(() => _busy = false);
        return;
      }
      await services.session.unlockWithDeviceKey(key);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = safeErrorMessage(error);
        _biometricAvailable = false;
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _showRecoveryHelp() async {
    final services = AppScope.of(context);
    final restore = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('No passphrase reset exists'),
        content: const SizedBox(
          width: 420,
          child: Text(
            'PASSNEST cannot reset or recover a master passphrase, by design: there is no '
            'server, no recovery key and no backdoor.\n\n'
            'If you have an encrypted backup made with a backup passphrase you remember, you '
            'can restore it now. Restoring replaces the vault on this device.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restore a backup'),
          ),
        ],
      ),
    );
    if (restore != true || !mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const RestoreFlowPage(
          mode: RestoreFlowMode.replaceLockedVault,
        ),
      ),
    );
    if (mounted) {
      unawaited(services.biometrics.hasEnrollment().then((enrolled) {
        if (mounted) {
          setState(() => _biometricAvailable =
              enrolled && _biometricStatus == BiometricStatus.available);
        }
      }));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final services = AppScope.of(context);
    final attempts = services.authService.failedAttempts;
    final cooldown = _cooldown;

    return AuthScaffold(
      maxWidth: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              PnBadge(
                label: 'Vault locked',
                icon: Icons.lock_outline_rounded,
                color: colors.textMuted,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxl),
          const AuthHeading(
            eyebrow: 'Welcome back',
            title: 'Unlock your vault',
            subtitle:
                'Your vault is encrypted on this device. Enter your master passphrase to open it.',
          ),
          const SizedBox(height: AppSpacing.xxl),
          const PnLabel('Database'),
          DatabaseSwitcher(enabled: !_busy),
          const SizedBox(height: AppSpacing.lg),
          PnTextField(
            controller: _passphraseController,
            label: 'Master passphrase',
            obscure: !_revealed,
            mono: true,
            autofocus: MediaQuery.sizeOf(context).width >= 980,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _unlock(),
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
          if (services.session.storage.isKdbx) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            KeyFileRow(
              value: _keyFile,
              onChanged: (file) => setState(() => _keyFile = file),
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            AuthError(message: _error!),
          ],
          if (attempts > 0 && attempts < 3) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            PnNotice(
              message: attempts == 1
                  ? '1 failed attempt. Keys are derived slowly to make guessing expensive.'
                  : '$attempts failed attempts. After the next one you have to wait, and longer each time.',
              tone: PnToastKind.warning,
              icon: Icons.timer_outlined,
            ),
          ],
          if (cooldown != null && cooldown.inSeconds > 0) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            PnNotice(
              message:
                  'Too many failed attempts. Try again in ${AuthService.describe(cooldown)}.',
              tone: PnToastKind.error,
              icon: Icons.hourglass_bottom_rounded,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          PnButton(
            label: _busy ? 'Unlocking…' : 'Unlock vault',
            icon: Icons.lock_open_rounded,
            expand: true,
            loading: _busy,
            onPressed:
                (cooldown != null && cooldown.inSeconds > 0) ? null : _unlock,
          ),
          if (_biometricAvailable) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            PnButton(
              label: 'Use biometrics',
              icon: Icons.fingerprint_rounded,
              variant: PnButtonVariant.secondary,
              expand: true,
              onPressed: _busy ? null : _unlockWithBiometrics,
            ),
          ],
          PhoneUnlockButton(enabled: !_busy),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: TextButton(
              onPressed: _showRecoveryHelp,
              child: const Text('Forgot your master passphrase?'),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Decrypted only in the memory of this device',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          ),
          if (services.session.recoveredFromBackup) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            const PnNotice(
              message:
                  'The primary vault file was damaged, so PASSNEST restored the last intact '
                  'encrypted copy. Review your latest changes.',
              tone: PnToastKind.warning,
              icon: Icons.restore_rounded,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            Formats.date(DateTime.now()),
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
