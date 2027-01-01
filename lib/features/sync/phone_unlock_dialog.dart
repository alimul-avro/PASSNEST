import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../application/biometric_service.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../sync/phone_unlock.dart';

/// On the phone: shows what a PC asks, and answers after a fingerprint.
Future<void> showPhoneAskDialog(BuildContext context) async {
  final unlock = AppScope.of(context).sync.phoneUnlock;
  final ask = unlock.ask;
  if (ask == null) {
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PhoneAskDialog(ask: ask),
  );
  if (unlock.ask == ask) {
    await unlock.cancel();
  }
}

class _PhoneAskDialog extends StatefulWidget {
  const _PhoneAskDialog({required this.ask});

  final PhoneAsk ask;

  @override
  State<_PhoneAskDialog> createState() => _PhoneAskDialogState();
}

class _PhoneAskDialogState extends State<_PhoneAskDialog> {
  PhoneUnlock? _unlock;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unlock ??= AppScope.of(context).sync.phoneUnlock
      ..addListener(_closeWhenOver);
  }

  @override
  void dispose() {
    _unlock?.removeListener(_closeWhenOver);
    super.dispose();
  }

  void _closeWhenOver() {
    if (!_busy && mounted && _unlock?.ask != widget.ask) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _allow() async {
    final biometrics = AppScope.of(context).biometrics;
    setState(() => _busy = true);
    try {
      // Without a fingerprint on this phone, its own passphrase has just
      // opened the vault that is shown here.
      if (await biometrics.status() == BiometricStatus.available &&
          !await biometrics.authenticate(
              reason: widget.ask.isSetup
                  ? 'Let this phone unlock ${widget.ask.computer}'
                  : 'Unlock ${widget.ask.computer}')) {
        if (mounted) {
          setState(() => _busy = false);
          _closeWhenOver();
        }
        return;
      }
      await _unlock!.allow(widget.ask);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ask = widget.ask;
    return AlertDialog(
      title: Text(ask.isSetup
          ? 'Unlock ${ask.computer} with this phone?'
          : 'Unlock ${ask.computer}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (ask.isSetup)
            const Text(
                'This phone makes a passkey for that PC. The PC can then ask '
                'this phone instead of asking for the passphrase.')
          else ...<Widget>[
            const Text('The PC must show this number:'),
            const SizedBox(height: AppSpacing.lg),
            Text('${ask.number}',
                style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: AppSpacing.lg),
            const Text(
              'Allow it only if you asked for it yourself just now.',
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _allow,
          child: Text(ask.isSetup ? 'Allow' : 'Unlock'),
        ),
      ],
    );
  }
}

/// On the lock screen of a PC.
class PhoneUnlockButton extends StatelessWidget {
  const PhoneUnlockButton({super.key, required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final sync = AppScope.of(context).sync;
    final unlock = sync.phoneUnlock;
    return AnimatedBuilder(
      animation: sync,
      builder: (context, _) {
        if (Platform.isAndroid || !sync.enabled || !unlock.ready) {
          return const SizedBox.shrink();
        }
        final number = unlock.number;
        final problem = unlock.problem;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: AppSpacing.xs),
            if (number == null)
              PnButton(
                label: 'Unlock with ${unlock.phone}',
                icon: Icons.phonelink_lock_rounded,
                variant: PnButtonVariant.secondary,
                expand: true,
                onPressed: enabled ? () => unawaited(unlock.request()) : null,
              )
            else ...<Widget>[
              PnNotice(
                title: 'Number $number',
                message: 'Open PASSNEST on ${unlock.phone} and unlock it. Both '
                    'must be on the same network. Allow it there if the phone '
                    'shows the same number.',
                icon: Icons.phonelink_lock_rounded,
              ),
              TextButton(
                onPressed: () => unawaited(unlock.cancel()),
                child: const Text('Cancel'),
              ),
            ],
            if (problem != null && number == null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              PnNotice(message: problem, tone: PnToastKind.warning),
            ],
          ],
        );
      },
    );
  }
}

/// On the page for local sync: who can unlock what.
class PhoneUnlockCard extends StatelessWidget {
  const PhoneUnlockCard({super.key});

  Future<void> _setUp(BuildContext context, PhoneUnlock unlock) async {
    try {
      await unlock.setUp();
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  Future<void> _remove(
      BuildContext context, PhoneUnlock unlock, String id, String name) async {
    final yes = await showPnConfirmDialog(
      context,
      title: 'Stop unlocking by phone?',
      message: '$name then opens only with the master passphrase'
          '${Platform.isAndroid ? '' : ' or Windows Hello'}.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (yes) {
      await unlock.remove(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = AppScope.of(context).sync;
    final unlock = sync.phoneUnlock;
    return AnimatedBuilder(
      animation: sync,
      builder: (context, _) {
        final computers = unlock.computers;
        final phones = sync.devices.where((d) => d.isPhone);
        final id = unlock.recordId;
        if (Platform.isAndroid
            ? computers.isEmpty
            : phones.isEmpty && id == null) {
          return const SizedBox.shrink();
        }
        final connected = phones.any((d) => d.connected);
        final problem = unlock.problem;
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PnSectionHeader(
                  title: Platform.isAndroid
                      ? 'This phone unlocks'
                      : 'Unlock this PC with your phone',
                  subtitle: Platform.isAndroid
                      ? 'The passkeys for these PCs never leave this phone.'
                      : 'The phone keeps a passkey, and you allow each unlock '
                          'there with your fingerprint. PASSNEST then also '
                          'waits for the phone while it is locked.',
                ),
                const SizedBox(height: AppSpacing.sm),
                if (Platform.isAndroid)
                  for (final MapEntry(:key, :value) in computers.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.computer_rounded),
                      title: Text(value),
                      trailing: PnIconButton(
                        icon: Icons.delete_outline_rounded,
                        tooltip: 'Remove',
                        onPressed: () => _remove(context, unlock, key, value),
                      ),
                    )
                else if (id != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.phonelink_lock_rounded),
                    title: Text('${unlock.phone} can unlock this PC'),
                    trailing: PnIconButton(
                      icon: Icons.delete_outline_rounded,
                      tooltip: 'Remove',
                      onPressed: () =>
                          _remove(context, unlock, id, 'This database'),
                    ),
                  )
                else if (unlock.settingUp) ...<Widget>[
                  const Text('Allow it on the phone now.'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => unawaited(unlock.cancel()),
                      child: const Text('Cancel'),
                    ),
                  ),
                ] else ...<Widget>[
                  if (problem != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child:
                          PnNotice(message: problem, tone: PnToastKind.warning),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PnButton(
                      label: connected ? 'Set up' : 'Connect the phone first',
                      icon: Icons.phonelink_lock_rounded,
                      onPressed:
                          connected ? () => _setUp(context, unlock) : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
