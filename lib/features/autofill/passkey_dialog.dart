import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../autofill/passkey_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../design/components/pn_feedback.dart';
import '../../domain/models/vault_record.dart';

/// Asks whether the waiting website may create or use a passkey.
Future<void> showPasskeyDialog(BuildContext context) async {
  final passkeys = AppScope.of(context).autofill.windows.passkeys;
  final request = passkeys.pending;
  if (request == null) {
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _PasskeyDialog(request: request),
  );
  passkeys.decline(request);
}

class _PasskeyDialog extends StatefulWidget {
  const _PasskeyDialog({required this.request});

  final PasskeyRequest request;

  @override
  State<_PasskeyDialog> createState() => _PasskeyDialogState();
}

class _PasskeyDialogState extends State<_PasskeyDialog> {
  late VaultRecord? _chosen = _firstChoice();
  bool _busy = false;
  PasskeyService? _passkeys;

  VaultRecord? _firstChoice() {
    final request = widget.request;
    if (!request.isNew) {
      return request.candidates.first;
    }
    final name = request.userName.toLowerCase();
    for (final record in request.candidates) {
      if (record.valueOf('username').toLowerCase() == name) {
        return record;
      }
    }
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _passkeys ??= AppScope.of(context).autofill.windows.passkeys
      ..addListener(_closeWhenOver);
  }

  @override
  void dispose() {
    _passkeys?.removeListener(_closeWhenOver);
    super.dispose();
  }

  /// The website can stop waiting, and another one can take its place.
  void _closeWhenOver() {
    if (!_busy && mounted && _passkeys?.pending != widget.request) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _approve() async {
    setState(() => _busy = true);
    try {
      await _passkeys!.approve(widget.request, _chosen);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    return AlertDialog(
      title:
          Text(request.isNew ? 'Create a passkey?' : 'Sign in with passkey?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Website: ${request.origin}'),
              if (request.isNew && request.userName.isNotEmpty)
                Text('Account: ${request.userName}'),
              const SizedBox(height: AppSpacing.md),
              if (request.isNew) const Text('Save it in'),
              RadioGroup<VaultRecord?>(
                groupValue: _chosen,
                onChanged: (value) => setState(() => _chosen = value),
                child: Column(
                  children: <Widget>[
                    if (request.isNew)
                      const RadioListTile<VaultRecord?>(
                        value: null,
                        title: Text('A new login'),
                      ),
                    for (final record in request.candidates)
                      RadioListTile<VaultRecord?>(
                        value: record,
                        title: Text(record.title),
                        subtitle: Text(record.subtitle),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _approve,
          child: Text(request.isNew ? 'Create passkey' : 'Sign in'),
        ),
      ],
    );
  }
}
