import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../application/vault_controller.dart';
import '../application/vault_session.dart';
import '../core/errors/app_exception.dart';
import '../core/platform/background.dart';
import '../core/security/safe_logger.dart';
import '../design/theme/theme_controller.dart';
import 'lan_transport.dart';
import 'phone_unlock.dart';
import 'sync_mailbox.dart';
import 'vault_merge.dart';
import 'vault_sync_data.dart';

/// Runs local sync while it is switched on.
///
/// Each database has its own paired devices. Their keys are in the protected
/// storage of the system, not in the database. Without paired devices, and
/// while the sync page is closed, nothing listens on the network.
///
/// It goes on while the vault is locked. Then it passes encrypted items between
/// the other devices and the [SyncMailbox], which it can't read, and handles
/// the messages of [PhoneUnlock].
class LocalSyncService extends ChangeNotifier with WidgetsBindingObserver {
  LocalSyncService({
    required VaultSession session,
    required VaultController vault,
    required SettingsController settings,
    String? folder,
    bool allowed = true,
  })  : _session = session,
        _allowed = allowed,
        _vault = vault,
        _settings = settings {
    phoneUnlock = PhoneUnlock(
      isPhone: Platform.isAndroid,
      deviceName: () => deviceName,
      read: _session.secureKeyStore.readSecret,
      write: _session.secureKeyStore.writeSecret,
      scope: () => _session.secureKeyStore.scope,
      onKey: (key) => _session.unlockWithDeviceKey(key, fromPhone: true),
    )..addListener(_notify);
    mailbox = SyncMailbox(
      folder: folder,
      scope: () => _session.secureKeyStore.scope,
      readSecret: _session.secureKeyStore.readSecret,
      writeSecret: _session.secureKeyStore.writeSecret,
    );
    if (_allowed) {
      Background.instance.onNetwork = () => _sync?.resume();
    }
    _session.addListener(_update);
    _settings.addListener(_update);
    _vault.addListener(_vaultChanged);
    _update();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_findName());
  }

  static const LanApp app =
      LanApp(id: 'passnest', name: 'PASSNEST', port: 47836, schema: 1);

  final VaultSession _session;
  final VaultController _vault;
  final SettingsController _settings;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Unlocking this PC with a phone, or other PCs with this phone.
  late final PhoneUnlock phoneUnlock;

  /// Changes for devices that are away or locked.
  late final SyncMailbox mailbox;

  /// What just arrived from another device, to show for a moment.
  final ValueNotifier<String?> news = ValueNotifier<String?>(null);
  final Map<String, String> _newItems = <String, String>{};
  int _untitled = 0;
  Timer? _newsTimer;

  final bool _allowed;
  VaultSyncData? _data;
  LanSync? _sync;
  String? _syncPath;
  bool _syncLocked = false;
  Object? _refreshed;
  Future<void> _work = Future<void>.value();
  Timer? _importTimer;
  String _systemName = Platform.isAndroid ? 'Android' : 'PC';
  bool _disposed = false;

  /// Someone on the network asks to connect. The sync page shows the question.
  final ValueNotifier<LanAsk?> ask = ValueNotifier<LanAsk?>(null);

  bool get enabled => _allowed && _settings.settings.localSync;

  /// Goes on without a window and while the vault is locked.
  bool get keepConnected => enabled && _settings.settings.keepConnected;
  bool get running => _sync != null;
  List<LanDevice> get devices => _sync?.devices ?? const <LanDevice>[];
  int get connectedCount => devices.where((d) => d.connected).length;

  String get deviceName {
    final own = _settings.settings.deviceName.trim();
    return own.isEmpty ? _systemName : own;
  }

  Future<void> _findName() async {
    try {
      if (Platform.isAndroid) {
        final result =
            await Process.run('getprop', <String>['ro.product.model']);
        final model = '${result.stdout}'.trim();
        if (model.isNotEmpty) {
          _systemName = model;
        }
      } else {
        _systemName = Platform.localHostname;
      }
    } on Object {
      // The general name is fine.
    }
  }

  String get _secretName => 'passnest.sync.v1${_session.secureKeyStore.scope}';

  void _vaultChanged() {
    if (_sync != null) {
      _changes.add(null);
    }
    _note();
  }

  /// Keeps what changed for the devices that are away.
  void _note() {
    if (enabled &&
        _session.isUnlocked &&
        mailbox.ready &&
        _mailboxPath == _session.storage.path) {
      unawaited(mailbox.note(VaultMerge(_session.requireDocument()),
          live: _data?.live ?? const <String>{}));
    }
  }

  String? _mailboxPath;

  void _addNews(String title, String from) {
    if (title.isEmpty) {
      _untitled++;
    } else {
      _newItems[title] = from;
    }
    _newsTimer?.cancel();
    _newsTimer = Timer(const Duration(milliseconds: 900), () {
      final count = _newItems.length + _untitled;
      final from = _newItems.values.toSet();
      final source = from.length == 1 && from.single.isNotEmpty
          ? from.single
          : 'your other device';
      final text = count == 1 && _newItems.isNotEmpty
          ? 'Synced from $source: ${_newItems.keys.single}'
          : 'Synced from $source: $count ${count == 1 ? 'change' : 'changes'}';
      _newItems.clear();
      _untitled = 0;
      if (!_disposed && _session.isUnlocked) {
        news.value = null;
        news.value = text;
      }
    });
  }

  /// What the tray or the notification says, or null when nothing has to stay.
  void _showState() {
    if (!_allowed) {
      return;
    }
    String? text;
    if (keepConnected && devices.any((device) => !device.off)) {
      final names = devices.where((d) => d.connected).map((d) => d.name);
      text = names.isEmpty
          ? 'Waiting for your ${Platform.isAndroid ? 'PC' : 'devices'}'
          : 'Connected to ${names.join(', ')}';
      _kept = true;
    } else if (enabled && keepConnected && _sync == null) {
      return; // Between two states, such as a lock.
    }
    if (text != null || _kept || !keepConnected) {
      _kept = text != null;
      unawaited(Background.instance.keep(text));
    }
    final ask = phoneUnlock.ask;
    unawaited(Background.instance.ask(ask == null ||
            (_session.isUnlocked &&
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed)
        ? null
        : ask.isSetup
            ? '${ask.computer} wants to use this phone to unlock'
            : '${ask.computer} asks to be unlocked'));
  }

  bool _kept = false;

  bool _mayRun(bool locked) =>
      enabled &&
      (_session.isUnlocked ||
          (locked && (keepConnected || !Platform.isAndroid)));

  /// Starts or stops, one step after the other.
  void _update() {
    final locked = _session.state == VaultState.locked;
    if (_session.isUnlocked) {
      final key = _session.requireDataKey();
      if (!identical(key, _refreshed)) {
        _refreshed = key;
        unawaited(phoneUnlock
            .load()
            .then((_) => phoneUnlock.refresh(key))
            .catchError((Object _) {
          SafeLogger.debugEvent('phone_unlock_refresh_failed');
        }));
      }
    } else {
      _refreshed = null;
      phoneUnlock.locked();
      mailbox.lock();
    }
    final wanted = _mayRun(locked);
    final path = _session.storage.path;
    final same = path == _syncPath && locked == _syncLocked;
    if (wanted == running && (!wanted || same)) {
      _showState();
      return;
    }
    // Locking must cut the connections at once.
    if (!wanted || !same) {
      _stop();
    }
    _work = _work.then((_) => _start()).catchError((Object error) {
      SafeLogger.debugEvent('local_sync_start_failed');
    });
  }

  void _stop() {
    _importTimer?.cancel();
    _importTimer = null;
    final sync = _sync;
    _sync = null;
    _data = null;
    _syncPath = null;
    if (sync != null) {
      sync.onAsk = null;
      sync.close();
      ask.value = null;
      phoneUnlock.disconnected();
      // The system needs a moment to free the port.
      _work = _work
          .then((_) => Future<void>.delayed(const Duration(milliseconds: 250)));
      _notify();
    }
  }

  Future<void> _start() async {
    bool mayRun() => !_disposed && _mayRun(_session.state == VaultState.locked);
    if (_sync != null || !mayRun()) {
      return;
    }
    await phoneUnlock.load();
    final locked = !_session.isUnlocked;
    if (locked && !keepConnected && phoneUnlock.phone == null) {
      return;
    }
    final name = _secretName;
    final store = _session.secureKeyStore;
    final path = _session.storage.path;
    final saved = await store.readSecret(name);
    if (!mayRun() ||
        path != _session.storage.path ||
        locked == _session.isUnlocked ||
        (locked && saved == null)) {
      return;
    }
    await mailbox.load();
    if (!locked) {
      await _openMailbox(path);
    }
    if (!mayRun() ||
        path != _session.storage.path ||
        locked == _session.isUnlocked) {
      return;
    }
    late final LanSync sync;
    final data = _data = VaultSyncData(
      merge: () {
        // A connection that ends during a lock must not touch what follows.
        if (_sync != sync) {
          throw const VaultLockedException();
        }
        return VaultMerge(_session.requireDocument());
      },
      name: () => deviceName,
      isPhone: Platform.isAndroid,
      changes: _changes.stream,
      onImported: _imported,
      onItem: _addNews,
      mailbox: mailbox,
      locked: locked,
    );
    sync = LanSync(
      app,
      PhoneUnlockData(data, phoneUnlock, locked: locked),
      (json) => store.writeSecret(name, json),
      onChange: _notify,
    );
    _sync = sync;
    _syncPath = path;
    _syncLocked = locked;
    if (locked) {
      // Nobody can pair with a locked PC.
      await sync.open(saved);
      _notify();
      return;
    }
    sync.onAsk = (request) {
      ask.value = request;
      unawaited(request.over.then((_) {
        if (ask.value == request) {
          ask.value = null;
        }
      }));
    };
    await sync.open(saved);
    _notify();
  }

  /// Takes over what arrived while the vault was locked.
  Future<void> _openMailbox(String path) async {
    await mailbox.unlock(_session.requireDataKey());
    final mail = await mailbox.mail();
    if (!_session.isUnlocked || _session.storage.path != path) {
      return;
    }
    _mailboxPath = path;
    var changed = false;
    for (final (:data, :from) in mail) {
      changed = VaultSyncData.import(
              VaultMerge(_session.requireDocument()), data, from, _addNews) ||
          changed;
    }
    if (changed) {
      await _vault.saveImported();
    }
    if (mailbox.hasMail) {
      await mailbox.emptied();
    }
    _note();
  }

  /// Saves once after a group of items arrived.
  void _imported() {
    _importTimer ??= Timer(const Duration(milliseconds: 400), () async {
      _importTimer = null;
      if (!_session.isUnlocked) {
        return;
      }
      try {
        await _vault.saveImported();
      } catch (_) {
        SafeLogger.debugEvent('local_sync_save_failed');
      }
    });
  }

  LanSync _required() {
    final sync = _sync;
    if (sync == null) {
      throw const ValidationException('Turn on local sync first.');
    }
    return sync;
  }

  /// While the sync page is open, other devices can find this PC.
  Future<void> setFindable(bool on) async {
    await _work;
    if (!Platform.isAndroid) {
      await _sync?.setFindable(on);
    }
  }

  Future<List<LanPlace>> nearby() => _required().nearby();

  Future<LanDevice> askPlace(
          LanPlace place, Future<bool> Function(LanAsk ask) show) =>
      _required().ask(place, show);

  Future<LanDevice> askAddress(
      String text, Future<bool> Function(LanAsk ask) show) {
    final parts = text.trim().split(':');
    final port = parts.length == 2 ? int.tryParse(parts[1]) : app.port;
    if (parts.length > 2 ||
        port == null ||
        port < 1 ||
        port > 65535 ||
        !LanSync.isLocalAddress(parts.first)) {
      throw const ValidationException(
          'Enter an address of your own network, such as 192.168.1.20.');
    }
    return _required()
        .ask((id: '', name: parts.first, host: parts.first, port: port), show);
  }

  Future<List<String>> addresses() => LanSync.localAddresses();
  int? get port => _sync?.boundPort;

  Future<String> pairingCode() => _required().pairingCode();
  void endPairing() => _sync?.endPairing();
  Future<LanDevice> join(String code) => _required().join(code);
  Future<void> remove(LanDevice device) async {
    final unlock = phoneUnlock;
    if (!Platform.isAndroid && device.isPhone && unlock.phone != null) {
      final others = devices.where((d) => d.isPhone && d != device);
      if (others.isEmpty || device.name == unlock.phone) {
        await unlock.remove(unlock.recordId!);
      }
    }
    await _required().remove(device);
    await mailbox.forgetPeers();
  }

  Future<void> setOff(LanDevice device, bool off) =>
      _required().setOff(device, off);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) {
      return;
    }
    if (state == AppLifecycleState.paused && !keepConnected) {
      _sync?.pause();
    } else if (state == AppLifecycleState.resumed) {
      _sync?.resume();
      _showState();
    }
  }

  void _notify() {
    if (!_disposed) {
      _showState();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stop();
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_update);
    _settings.removeListener(_update);
    _vault.removeListener(_vaultChanged);
    phoneUnlock.dispose();
    _newsTimer?.cancel();
    news.dispose();
    unawaited(_changes.close());
    super.dispose();
  }
}
