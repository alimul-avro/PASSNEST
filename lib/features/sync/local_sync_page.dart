import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/platform/background.dart';
import '../../core/platform/system_bridge.dart';
import '../../core/utils/qr_codes.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/components/pn_qr_code.dart';
import '../../design/theme/app_colors.dart';
import '../../sync/lan_transport.dart';
import '../../sync/local_sync_service.dart';
import 'phone_unlock_dialog.dart';

/// Connects this vault with the same vault on other devices.
class LocalSyncPage extends StatefulWidget {
  const LocalSyncPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<LocalSyncPage> createState() => _LocalSyncPageState();
}

class _LocalSyncPageState extends State<LocalSyncPage> {
  LocalSyncService? _sync;
  List<LanPlace>? _found;
  bool _busy = false;
  bool _asking = false;
  String _addresses = '';
  bool _withWindows = false;
  bool _unrestricted = true;

  bool get _phone => Platform.isAndroid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sync != null) {
      return;
    }
    final sync = _sync = AppScope.of(context).sync;
    sync.ask.addListener(_incoming);
    unawaited(_opened());
    unawaited(_readBackground());
  }

  Future<void> _readBackground() async {
    final withWindows =
        Platform.isWindows && await Background.instance.startsWithWindows();
    final unrestricted = await Background.instance.unrestricted();
    if (mounted) {
      setState(() {
        _withWindows = withWindows;
        _unrestricted = unrestricted;
      });
    }
  }

  @override
  void dispose() {
    _sync?.ask.removeListener(_incoming);
    unawaited(_sync?.setFindable(false).catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _opened() async {
    final sync = _sync!;
    if (!sync.enabled) {
      return;
    }
    try {
      await sync.setFindable(true);
      final addresses = await sync.addresses();
      if (mounted) {
        setState(() => _addresses = addresses.take(2).join(', '));
      }
      if (_phone && sync.running && sync.devices.isEmpty) {
        await _search();
      }
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (mounted) {
      showPnToast(
          context, error is SyncError ? error.message : safeErrorMessage(error),
          kind: PnToastKind.error);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on SyncError catch (error) {
      _fail(error);
    } on SocketException {
      _fail(SyncError('That device doesn\'t answer. Open Local sync there, '
          'and allow PASSNEST in the firewall of the PC.'));
    } catch (error) {
      _fail(error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggle(bool on) async {
    final settings = AppScope.of(context).settings;
    await settings.update(settings.settings.copyWith(localSync: on));
    setState(() => _found = null);
    if (on) {
      await _opened();
    }
  }

  Future<void> _search() => _run(() async {
        final found = await _sync!.nearby();
        if (mounted) {
          setState(() => _found = found);
        }
      });

  Future<void> _connect(Future<LanDevice> Function() how) => _run(() async {
        final device = await how();
        if (mounted) {
          setState(() => _found = null);
          showPnToast(context, 'Connected to ${device.name}',
              kind: PnToastKind.success);
        }
      });

  /// Shows the number of a first connection. Ends by itself when the other
  /// side gives up.
  Future<bool> _compare(LanAsk ask, {required bool incoming}) async {
    final navigator = Navigator.of(context);
    var open = true;
    unawaited(ask.over.then((_) {
      if (open && navigator.mounted) {
        navigator.pop(false);
      }
    }));
    final yes = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(incoming
            ? '${ask.name} wants to connect'
            : 'Connect to ${ask.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Both devices must show the same number:'),
            const SizedBox(height: AppSpacing.lg),
            Text(
              ask.number,
              style: Theme.of(dialogContext)
                  .textTheme
                  .displaySmall
                  ?.copyWith(letterSpacing: 4),
            ),
            const SizedBox(height: AppSpacing.lg),
            const Text(
              'After this, both devices get all items of both vaults. Connect '
              'only your own devices.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('The numbers match'),
          ),
        ],
      ),
    );
    open = false;
    return yes ?? false;
  }

  Future<void> _incoming() async {
    final ask = _sync?.ask.value;
    if (ask == null || _asking || !mounted) {
      return;
    }
    _asking = true;
    final yes = await _compare(ask, incoming: true);
    _asking = false;
    yes ? ask.allow() : ask.refuse();
  }

  Future<void> _showCode() => _run(() async {
        final code = await _sync!.pairingCode();
        if (!mounted) {
          return;
        }
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Connect a phone'),
            content: SizedBox(
              width: 300,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PnQrCode(text: code, size: 260),
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                    'On the phone, open Local sync and choose Scan code. The '
                    'code works once, for five minutes.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => AppScope.of(context)
                    .clipboard
                    .copy(value: code, sensitive: true),
                child: const Text('Copy as text'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        );
        _sync?.endPairing();
      });

  Future<void> _scan() async {
    final photo = await SystemBridge.instance.takePhoto();
    if (photo == null || !mounted) {
      return;
    }
    await _connect(() async {
      final code = await QrCodes.readImage(photo);
      if (code == null) {
        throw const ValidationException(
            'No code found in that photo. Hold the phone closer and try again.');
      }
      return _sync!.join(code);
    });
  }

  Future<void> _enterCode() async {
    final pasted = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) {
      return;
    }
    final own = pasted?.text ?? '';
    final text = await showPnTextPrompt(
      context,
      title: 'Connect by code or address',
      message: 'Paste the code from the other device, or enter the address '
          'that its Local sync page shows.',
      label: 'Code or address',
      initialValue: own.startsWith('passnest:') ? own : '',
      confirmLabel: 'Connect',
    );
    if (text == null || text.trim().isEmpty || !mounted) {
      return;
    }
    await _connect(() => text.trim().startsWith('passnest:')
        ? _sync!.join(text)
        : _sync!.askAddress(text, (ask) => _compare(ask, incoming: false)));
  }

  Future<void> _rename() async {
    final settings = AppScope.of(context).settings;
    final name = await showPnTextPrompt(
      context,
      title: 'Name of this device',
      message: 'Your other devices show this name.',
      label: 'Name',
      initialValue: _sync!.deviceName,
    );
    if (name != null && mounted) {
      final short = name.trim();
      await settings.update(settings.settings.copyWith(
          deviceName: short.length > 40 ? short.substring(0, 40) : short));
      setState(() {});
    }
  }

  Future<void> _remove(LanDevice device) async {
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Remove ${device.name}?',
      message: 'The devices stop syncing. Items that are already there stay '
          'there.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (confirmed) {
      await _run(() => _sync!.remove(device));
    }
  }

  String _status(LanDevice device) {
    if (device.connected) {
      return 'Connected. Changes arrive at once.';
    }
    if (device.off) {
      return 'Disconnected here';
    }
    if (device.offThere) {
      return 'Disconnected on that device';
    }
    if (device.rejected) {
      return 'That device removed this one. Remove it here and connect again.';
    }
    if (device.otherVersion) {
      return 'Update PASSNEST on both devices';
    }
    return 'Not reachable now. Connects by itself on the same network.';
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final sync = services.sync;
    final colors = context.colors;
    final content = AnimatedBuilder(
      animation: sync,
      builder: (context, _) {
        final devices = sync.devices;
        final found = _found;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!widget.embedded) ...<Widget>[
              Text('Local sync',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: AppSpacing.lg),
            ],
            PnCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PnSwitchRow(
                    title: 'Sync over my own network',
                    subtitle:
                        'Your PC and phone exchange changes directly, encrypted '
                        'from end to end. No cloud and no internet access.',
                    value: sync.enabled,
                    onChanged: _toggle,
                  ),
                  if (sync.enabled) ...<Widget>[
                    const Divider(),
                    PnSwitchRow(
                      title: 'Stay connected in the background',
                      subtitle: _phone
                          ? 'A quiet notification shows the connection. '
                              'PASSNEST can be locked meanwhile.'
                          : 'Closing the window keeps PASSNEST in the tray. It '
                              'can be locked meanwhile.',
                      value: services.settings.settings.keepConnected,
                      onChanged: (on) async {
                        await services.settings.update(services
                            .settings.settings
                            .copyWith(keepConnected: on));
                        if (mounted) {
                          setState(() {});
                        }
                      },
                    ),
                    if (sync.keepConnected && !_phone)
                      PnSwitchRow(
                        title: 'Start with Windows',
                        subtitle: 'In the tray, and locked.',
                        value: _withWindows,
                        onChanged: (on) async {
                          await Background.instance.setStartWithWindows(on);
                          await _readBackground();
                        },
                      ),
                    if (sync.keepConnected && !_unrestricted)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () async {
                            await Background.instance.allowBackground();
                            await Future<void>.delayed(
                                const Duration(seconds: 4));
                            await _readBackground();
                          },
                          child: const Text(
                              'Let Android keep it connected while the phone '
                              'sleeps'),
                        ),
                      ),
                    const Divider(),
                    PnInfoRow(label: 'Device', value: sync.deviceName),
                    if (!_phone && _addresses.isNotEmpty)
                      PnInfoRow(
                          label: 'Address', value: _addresses, mono: true),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _rename,
                        child: const Text('Rename this device'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (sync.enabled) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              PnCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const PnSectionHeader(
                      title: 'My devices',
                      subtitle: 'Changes go both ways. While PASSNEST is '
                          'locked they wait encrypted, and show after the '
                          'unlock.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (devices.isEmpty)
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.md),
                        child: Text('No devices yet.',
                            style: Theme.of(context).textTheme.bodySmall),
                      ),
                    for (final device in devices)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          device.isPhone
                              ? Icons.phone_android_rounded
                              : Icons.computer_rounded,
                          color: device.connected
                              ? colors.success
                              : colors.textMuted,
                        ),
                        title: Text(device.name),
                        subtitle: Text(_status(device)),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Device actions',
                          color: colors.surface,
                          onSelected: (value) => value == 'remove'
                              ? _remove(device)
                              : _run(() => sync.setOff(device, !device.off)),
                          itemBuilder: (_) => <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'off',
                              child:
                                  Text(device.off ? 'Connect' : 'Disconnect'),
                            ),
                            const PopupMenuItem<String>(
                              value: 'remove',
                              child: Text('Remove'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const PhoneUnlockCard(),
              PnCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    PnSectionHeader(
                      title: 'Connect a device',
                      subtitle: _phone
                          ? 'Open Local sync on your PC first. Both must be on '
                              'the same Wi-Fi.'
                          : 'Keep this page open, and open Local sync on the '
                              'other device. If Windows asks about the '
                              'firewall, allow private networks.',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (found != null && found.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: Text(
                          'No PC found. Use the code of the PC instead.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    for (final place in found ?? const <LanPlace>[])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.computer_rounded),
                        title: Text(place.name),
                        subtitle: Text(place.host),
                        trailing: PnButton(
                          label: 'Connect',
                          compact: true,
                          onPressed: _busy
                              ? null
                              : () => _connect(() => sync.askPlace(place,
                                  (ask) => _compare(ask, incoming: false))),
                        ),
                      ),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: <Widget>[
                        PnButton(
                          label: 'Search for PCs',
                          icon: Icons.wifi_find_rounded,
                          loading: _busy,
                          onPressed: _busy ? null : _search,
                        ),
                        if (_phone)
                          PnButton(
                            label: 'Scan code',
                            icon: Icons.qr_code_scanner_rounded,
                            variant: PnButtonVariant.secondary,
                            onPressed: _busy ? null : _scan,
                          )
                        else
                          PnButton(
                            label: 'Show code',
                            icon: Icons.qr_code_rounded,
                            variant: PnButtonVariant.secondary,
                            onPressed: _busy ? null : _showCode,
                          ),
                        PnButton(
                          label: 'Enter code or address',
                          variant: PnButtonVariant.ghost,
                          onPressed: _busy ? null : _enterCode,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
    if (widget.embedded) {
      return content;
    }
    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: content,
          ),
        ),
      ],
    );
  }
}
