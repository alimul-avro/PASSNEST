import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../autofill/android_autofill_bridge.dart';
import '../../autofill/passkey_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../domain/models/vault_record.dart';

/// Creates or uses a passkey that Android asks for. Shown after the vault was
/// unlocked for this request, so the person has just been checked.
class AndroidPasskeyView extends StatefulWidget {
  const AndroidPasskeyView(
      {super.key, required this.request, required this.onClose});

  final AndroidPasskeyRequest request;
  final VoidCallback onClose;

  @override
  State<AndroidPasskeyView> createState() => _AndroidPasskeyViewState();
}

class _AndroidPasskeyViewState extends State<AndroidPasskeyView> {
  PasskeyService? _passkeys;
  PasskeyRequest? _request;
  VaultRecord? _chosen;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_passkeys != null) {
      return;
    }
    final services = AppScope.of(context);
    final passkeys = _passkeys = PasskeyService(
      session: services.session,
      vault: services.vault,
      focusWindow: () async {},
    );
    final asked = widget.request;
    if (asked.isNew && !services.session.isKdbx) {
      // The older format can't merge what another window of the app changes.
      _error = 'Passkeys can be saved in a KeePass database (.kdbx). Open one, '
          'or save a .kdbx copy in the settings of PASSNEST.';
      return;
    }
    try {
      final answer = passkeys.start(
        isNew: asked.isNew,
        url: asked.origin ?? '',
        app: asked.origin == null ? asked.appOrigin : null,
        clientDataHash: asked.clientDataHash,
        options: asked.options,
      );
      _request = passkeys.pending;
      if (answer['ok'] != true) {
        _error = '${answer['message']}';
      } else if (!asked.isNew) {
        _chosen = _request!.candidates.first;
      }
    } catch (error) {
      _error = safeErrorMessage(error);
    }
  }

  @override
  void dispose() {
    _passkeys?.dispose();
    super.dispose();
  }

  Future<void> _approve() async {
    final services = AppScope.of(context);
    final request = _request!;
    setState(() => _busy = true);
    try {
      await _passkeys!.approve(request, _chosen);
      await services.autofill.android.completePasskey(PasskeyService.toJson(
          _passkeys!.result(request.id),
          isNew: request.isNew));
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = safeErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final error = _error;
    if (request == null || error != null) {
      return Center(
        child: PnEmptyState(
          icon: Icons.key_off_outlined,
          title: 'Not possible',
          message: error ?? 'The request is over.',
          action: PnButton(label: 'Close', onPressed: widget.onClose),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.xl),
      children: <Widget>[
        Text(request.isNew ? 'Create a passkey?' : 'Sign in with passkey?',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.md),
        PnInfoRow(label: 'Website', value: request.relyingParty),
        if (widget.request.origin == null)
          PnInfoRow(label: 'App', value: widget.request.packageName),
        if (request.isNew && request.userName.isNotEmpty)
          PnInfoRow(label: 'Account', value: request.userName),
        const SizedBox(height: AppSpacing.md),
        if (request.isNew) const Text('Save it in'),
        RadioGroup<VaultRecord?>(
          groupValue: _chosen,
          onChanged: (value) => setState(() => _chosen = value),
          child: Column(
            children: <Widget>[
              if (request.isNew)
                const RadioListTile<VaultRecord?>(
                    value: null, title: Text('A new login')),
              for (final record in request.candidates)
                RadioListTile<VaultRecord?>(
                  value: record,
                  title: Text(record.title),
                  subtitle: Text(record.subtitle),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PnButton(
          label: request.isNew ? 'Create passkey' : 'Sign in',
          icon: Icons.key_rounded,
          expand: true,
          loading: _busy,
          onPressed: _busy ? null : _approve,
        ),
      ],
    );
  }
}
