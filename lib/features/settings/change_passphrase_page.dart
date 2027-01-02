import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/validators.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/layout/responsive.dart';
import '../../design/theme/app_colors.dart';
import '../../kdbx/kdbx_database.dart';
import '../../kdbx/kdbx_file.dart';
import '../databases/key_file_row.dart';

/// Change the master passphrase, and for a KDBX database also the key file and
/// the encryption. Biometric unlock keeps working with the new key.
class ChangePassphrasePage extends StatefulWidget {
  const ChangePassphrasePage({super.key});

  @override
  State<ChangePassphrasePage> createState() => _ChangePassphrasePageState();
}

class _ChangePassphrasePageState extends State<ChangePassphrasePage> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  bool _reveal = false;
  bool _busy = false;
  String? _error;
  ChosenKeyFile? _currentKeyFile;
  ChosenKeyFile? _nextKeyFile;
  KdbxCipher? _cipher;
  bool _stronger = false;

  @override
  void initState() {
    super.initState();
    _current.addListener(_onChanged);
    _next.addListener(_onChanged);
    _confirm.addListener(_onChanged);
  }

  @override
  void dispose() {
    _current
      ..removeListener(_onChanged)
      ..dispose();
    _next
      ..removeListener(_onChanged)
      ..dispose();
    _confirm
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _canSave =>
      !_busy &&
      (_current.text.isNotEmpty || _currentKeyFile != null) &&
      Validators.masterPassphrase(_next.text) == null &&
      _confirm.text == _next.text;

  Future<void> _save() async {
    if (!_canSave) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (services.session.isKdbx) {
        await services.session.changeKdbxKey(
          currentPassphrase: _current.text,
          currentKeyFileKey: _currentKeyFile?.key,
          newPassphrase: _next.text,
          keyFileKey: _nextKeyFile?.key,
          cipher: _cipher,
          kdf: _stronger || services.session.kdbxSettings!.kdf.isWeak
              ? await KdbxDatabase.tunedKdf()
              : null,
        );
        await services.databases.rememberKeyFile(_nextKeyFile?.path);
      } else {
        await services.session.changeMasterPassphrase(
          currentPassphrase: _current.text,
          newPassphrase: _next.text,
        );
      }
      if (!mounted) {
        return;
      }
      _current.clear();
      _next.clear();
      _confirm.clear();
      showPnToast(context, 'Master passphrase changed',
          kind: PnToastKind.success);
      Navigator.of(context).pop();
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
    final services = AppScope.of(context);
    final assessment = services.authService.assess(_next.text);
    final kdbx = services.session.kdbxSettings;

    return PnPageScaffold(
      title: 'Change master passphrase',
      subtitle: 'The vault is re-encrypted with a new salt and key wrapping.',
      maxWidth: 620,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const PnNotice(
            title: 'Existing backups keep their own passphrase',
            message:
                'Backups you already exported are unaffected by this change. They still need '
                'the backup passphrase used when each one was created.',
            tone: PnToastKind.info,
            icon: Icons.info_outline_rounded,
          ),
          const SizedBox(height: AppSpacing.xl),
          PnTextField(
            controller: _current,
            label: 'Current master passphrase',
            obscure: !_reveal,
            mono: true,
            autofocus: true,
            required: true,
            textInputAction: TextInputAction.next,
          ),
          if (kdbx != null)
            KeyFileRow(
              label: 'Current key file',
              value: _currentKeyFile,
              onChanged: (file) => setState(() => _currentKeyFile = file),
            ),
          const SizedBox(height: AppSpacing.lg),
          PnTextField(
            controller: _next,
            label: 'New master passphrase',
            obscure: !_reveal,
            mono: true,
            required: true,
          ),
          const SizedBox(height: AppSpacing.sm),
          PnStrengthMeter(
            score: assessment.strength.score,
            label: assessment.strength.level.label,
            entropyBits: assessment.strength.entropyBits,
            suggestion:
                assessment.warnings.isEmpty ? null : assessment.warnings.first,
          ),
          const SizedBox(height: AppSpacing.lg),
          PnTextField(
            controller: _confirm,
            label: 'Confirm new master passphrase',
            obscure: !_reveal,
            mono: true,
            required: true,
            errorText: _confirm.text.isNotEmpty && _confirm.text != _next.text
                ? 'The passphrases do not match.'
                : null,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppSpacing.sm),
          PnCheckRow(
            title: 'Show passphrases',
            value: _reveal,
            onChanged: (value) => setState(() => _reveal = value),
          ),
          if (kdbx != null) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            KeyFileRow(
              label: 'New key file',
              value: _nextKeyFile,
              canCreate: true,
              onChanged: (file) => setState(() => _nextKeyFile = file),
            ),
            if (_nextKeyFile == null)
              Text(
                'Without a key file here, only the passphrase opens the '
                'database from now on.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            PnSelectRow<KdbxCipher>(
              title: 'Encryption',
              subtitle: 'All of them are strong. ChaCha20 is fast on phones.',
              value: _cipher ?? kdbx.cipher,
              items: <({KdbxCipher value, String label})>[
                for (final cipher in KdbxCipher.values)
                  (value: cipher, label: cipher.label),
              ],
              onChanged: (value) => setState(() => _cipher = value),
            ),
            PnCheckRow(
              title: 'Adjust the key derivation to this device',
              subtitle: 'Now: ${kdbx.kdf.label}. This makes it Argon2id with '
                  'about one second of work for each guess.',
              value: _stronger || kdbx.kdf.isWeak,
              onChanged: kdbx.kdf.isWeak
                  ? null
                  : (value) => setState(() => _stronger = value),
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
          const SizedBox(height: AppSpacing.xl),
          PnButton(
            label: _busy ? 'Re-encrypting vault…' : 'Change passphrase',
            icon: Icons.lock_reset_rounded,
            expand: true,
            loading: _busy,
            onPressed: _canSave ? _save : null,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Key derivation now: ${services.session.kdfLabel}.',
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
