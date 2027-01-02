import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../application/biometric_service.dart';
import '../../application/vault_session.dart';
import '../../autofill/android_autofill_bridge.dart';
import '../../autofill/autofill_matcher.dart';
import '../../autofill/autofill_models.dart';
import '../../autofill/login_saver.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../design/brand/passnest_logo.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_record.dart';
import '../databases/key_file_row.dart';
import 'android_passkey_view.dart';

/// Focused Android Autofill authentication and account-picker screen hosted by
/// `AutofillAuthActivity` (initial route `/autofill`).
///
/// Flow:
///  1. Loads the pending Android Autofill request metadata.
///  2. If the vault is locked, requires master passphrase or BiometricPrompt.
///  3. Once unlocked, displays verified matches for the target domain/package
///     (or a clear "No matching credentials" message with explicit manual search).
///  4. Returns the chosen credential via `completeAutofill()` to Android's
///     Autofill Framework and closes cleanly.
class AndroidAutofillAuthScreen extends StatefulWidget {
  const AndroidAutofillAuthScreen({super.key});

  @override
  State<AndroidAutofillAuthScreen> createState() =>
      _AndroidAutofillAuthScreenState();
}

class _AndroidAutofillAuthScreenState extends State<AndroidAutofillAuthScreen> {
  final TextEditingController _passphraseController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  PendingAndroidAutofillRequest? _pending;
  bool _loadingRequest = true;
  bool _revealed = false;
  bool _busy = false;
  String? _error;
  bool _biometricAvailable = false;

  ChosenKeyFile? _keyFile;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      unawaited(_loadPendingAndBiometrics());
    }
  }

  @override
  void dispose() {
    _passphraseController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPendingAndBiometrics() async {
    final services = AppScope.of(context);
    final pending = await services.autofill.android.getPendingRequest();
    final bioStatus = await services.biometrics.status();
    final enrolled = await services.biometrics.hasEnrollment();
    final keyFilePath = services.databases.current.keyFilePath;
    final keyFile =
        keyFilePath == null ? null : await ChosenKeyFile.fromPath(keyFilePath);
    if (!mounted) {
      return;
    }
    setState(() {
      _keyFile = keyFile;
      _pending = pending;
      _biometricAvailable = enrolled && bioStatus == BiometricStatus.available;
      _loadingRequest = false;
    });
  }

  Future<void> _unlockWithPassphrase() async {
    final pass = _passphraseController.text;
    if (pass.isEmpty && _keyFile == null || _busy) {
      return;
    }
    final services = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await services.session.unlock(pass, keyFileKey: _keyFile?.key);
      _passphraseController.clear();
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
      if (mounted) {
        setState(() => _error = safeErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _selectMatch(AutofillMatch match) async {
    final services = AppScope.of(context);
    await _fill(services, match.record, match.matchedTarget);
  }

  /// Hands the values to Android. The one-time code goes to the clipboard,
  /// because the next page asks for it.
  Future<void> _fill(
      AppServices services, VaultRecord record, String target) async {
    final credential = AutofillMatcher.credentialOf(
        record, services.session.requireDocument().records, target);
    if (credential.otp.isNotEmpty) {
      await services.clipboard.copy(value: credential.otp, sensitive: true);
    }
    await services.autofill.android.completeAutofill(credential);
  }

  Future<void> _selectManualRecord(VaultRecord record) async {
    final pending = _pending;
    final target = pending?.displayTarget ?? 'this app';
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Fill into "$target"?',
      message:
          '"${record.title}" does not match $target automatically. Only continue if you are certain this login belongs here.',
      confirmLabel: 'Fill anyway',
    );
    if (!confirmed || !mounted) {
      return;
    }
    await _fill(AppScope.of(context), record, target);
  }

  Future<void> _save(VaultRecord? changed) async {
    final pending = _pending!;
    final vault = AppScope.of(context).vault;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (changed != null) {
        await LoginSaver.update(vault, changed, pending.savePassword);
      } else {
        await LoginSaver.add(
          vault,
          title: pending.displayTarget.replaceFirst('www.', ''),
          website:
              pending.effectiveUrl ?? 'androidapp://${pending.packageName}',
          username: pending.saveUsername,
          password: pending.savePassword,
        );
      }
      await _cancel();
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = safeErrorMessage(error);
        });
      }
    }
  }

  Widget _buildSaveView(
      BuildContext context, PendingAndroidAutofillRequest pending) {
    final check = LoginSaver.check(
      query: pending.toQuery(),
      records: AppScope.of(context).vault.records,
      username: pending.saveUsername,
      password: pending.savePassword,
    );
    final changed = check.record;
    final known = check.state == LoginState.known;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.xl),
      children: <Widget>[
        PnEmptyState(
          icon: known ? Icons.check_rounded : Icons.save_outlined,
          title: known
              ? 'PASSNEST has this login already'
              : changed != null
                  ? 'Update the password of "${changed.title}"?'
                  : 'Save this login?',
          message: <String>[
            pending.displayTarget,
            if (pending.saveUsername.isNotEmpty) pending.saveUsername,
            if (changed != null && !known)
              'The old password stays in the history.',
          ].join('\n'),
          action: PnButton(
            label: known
                ? 'Close'
                : changed != null
                    ? 'Update'
                    : 'Save',
            loading: _busy,
            onPressed: _busy
                ? null
                : known
                    ? _cancel
                    : () => _save(changed),
          ),
        ),
        if (_error != null)
          PnNotice(
            message: _error!,
            tone: PnToastKind.error,
            icon: Icons.error_outline_rounded,
          ),
      ],
    );
  }

  Future<void> _cancel() async {
    final services = AppScope.of(context);
    await services.autofill.android.cancelAutofill();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_cancel());
        }
      },
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Cancel autofill',
            onPressed: _cancel,
          ),
          title: const PassNestLogo(markSize: 24),
          actions: <Widget>[
            TextButton(
              onPressed: _cancel,
              child: const Text('Cancel'),
            ),
          ],
        ),
        body: SafeArea(
          child: _loadingRequest
              ? const Center(child: CircularProgressIndicator())
              : AnimatedBuilder(
                  animation: services.session,
                  builder: (context, _) {
                    if (services.session.state == VaultState.needsSetup) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xl),
                          child: PnEmptyState(
                            icon: Icons.lock_outline_rounded,
                            title: 'No PASSNEST vault yet',
                            message:
                                'Open PASSNEST to create your encrypted vault before using Android Autofill.',
                            action: PnButton(
                              label: 'Close',
                              onPressed: _cancel,
                            ),
                          ),
                        ),
                      );
                    }
                    if (!services.session.isUnlocked) {
                      return _buildUnlockView(context);
                    }
                    final pending = _pending;
                    final passkey = pending?.passkey;
                    if (passkey != null) {
                      return AndroidPasskeyView(
                          request: passkey, onClose: _cancel);
                    }
                    if (pending != null && pending.isSave) {
                      return _buildSaveView(context, pending);
                    }
                    return _buildPickerView(context);
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildUnlockView(BuildContext context) {
    final colors = context.colors;
    final target = _pending?.displayTarget ?? 'Login form';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PnBadge(
                label:
                    '${_pending?.passkey != null ? 'Passkey' : _pending?.isSave ?? false ? 'Save login' : 'Autofill request'} · $target',
                icon: Icons.phonelink_lock_rounded,
                color: colors.accent,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                _pending?.passkey != null
                    ? 'Unlock PASSNEST for your passkey'
                    : _pending?.isSave ?? false
                        ? 'Unlock PASSNEST to save'
                        : 'Unlock PASSNEST to autofill',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'For $target.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: colors.textMuted),
              ),
              const SizedBox(height: AppSpacing.xl),
              PnTextField(
                controller: _passphraseController,
                label: 'Master passphrase',
                obscure: !_revealed,
                mono: true,
                autofocus: !_biometricAvailable,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _unlockWithPassphrase(),
                suffix: PnIconButton(
                  icon: _revealed
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  tooltip: _revealed ? 'Hide' : 'Show',
                  onPressed: () => setState(() => _revealed = !_revealed),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              KeyFileRow(
                value: _keyFile,
                onChanged: (file) => setState(() => _keyFile = file),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                PnNotice(
                  message: _error!,
                  tone: PnToastKind.error,
                  icon: Icons.error_outline_rounded,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              PnButton(
                label: _busy ? 'Unlocking…' : 'Unlock vault',
                icon: Icons.lock_open_rounded,
                expand: true,
                loading: _busy,
                onPressed: _busy ? null : _unlockWithPassphrase,
              ),
              if (_biometricAvailable) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                PnButton(
                  label: 'Use biometrics',
                  icon: Icons.fingerprint_rounded,
                  variant: PnButtonVariant.secondary,
                  expand: true,
                  onPressed: _busy ? null : _unlockWithBiometrics,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPickerView(BuildContext context) {
    final services = AppScope.of(context);
    final colors = context.colors;
    final pending = _pending;
    if (pending == null) {
      return Center(
        child: PnEmptyState(
          icon: Icons.info_outline_rounded,
          title: 'Autofill session expired',
          message: 'Return to the login form and tap the field again.',
          action: PnButton(label: 'Close', onPressed: _cancel),
        ),
      );
    }

    final matches = AutofillMatcher.findMatches(
      query: pending.toQuery(),
      records: services.vault.records,
    );

    final queryText = _searchController.text.trim().toLowerCase();
    final words =
        queryText.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    final searching = words.isNotEmpty;
    final found = searching
        ? services.vault.records
            .where((r) =>
                r.type == RecordType.login &&
                words.every(r.searchableText.contains))
            .take(25)
            .toList(growable: false)
        : const <VaultRecord>[];

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: <Widget>[
        PnCard(
          child: Row(
            children: <Widget>[
              Icon(Icons.verified_user_outlined, color: colors.accent),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Filling into ${pending.displayTarget}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      pending.webDomain != null
                          ? 'Verified website domain · ${pending.packageName}'
                          : 'Android app package · ${pending.packageName}',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PnTextField(
          controller: _searchController,
          label: 'Search all logins',
          hint: 'Name, website or user name',
          autofocus: matches.isEmpty,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        if (searching) ...<Widget>[
          if (found.isEmpty)
            Text('Nothing found', style: Theme.of(context).textTheme.bodySmall),
          for (final record in found) ...<Widget>[
            PnCard(
              onTap: () {
                final match =
                    matches.where((m) => m.record.id == record.id).firstOrNull;
                match == null
                    ? _selectManualRecord(record)
                    : _selectMatch(match);
              },
              child: Row(
                children: <Widget>[
                  PnAvatar(initials: record.initials, size: 34),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(record.title,
                            style: Theme.of(context).textTheme.titleSmall),
                        Text(
                          record.subtitle,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ] else if (matches.isEmpty) ...<Widget>[
          PnCard(
            child: PnEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No matching credential for ${pending.displayTarget}',
              message:
                  'PASSNEST only suggests logins that match this exact domain or Android app package. Search above for any other.',
            ),
          ),
        ] else ...<Widget>[
          Text(
            'Matching accounts (${matches.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final match in matches) ...<Widget>[
            PnCard(
              onTap: () => _selectMatch(match),
              child: Row(
                children: <Widget>[
                  PnAvatar(initials: match.record.initials, size: 38),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(match.record.title,
                            style: Theme.of(context).textTheme.titleSmall),
                        Text(
                          match.displayAccount,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  PnBadge(label: match.matchType.label, color: colors.success),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ],
    );
  }
}
