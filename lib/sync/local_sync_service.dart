import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../application/vault_controller.dart';
import '../application/vault_session.dart';
import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../design/theme/theme_controller.dart';
import 'lan_transport.dart';
import 'phone_unlock.dart';
import 'vault_merge.dart';
import 'vault_sync_data.dart';

/// Runs local sync while it is switched on and the vault is unlocked.
///
/// Each database has its own paired devices. Their keys are in the protected
/// storage of the system, not in the database. Without paired devices, and
/// while the sync page is closed, nothing listens on the network.
///
/// On a PC that a phone can unlock, it also runs while the vault is locked, but
/// then it handles only the messages of [PhoneUnlock].
class LocalSyncService extends ChangeNotifier with WidgetsBindingObserver {
  LocalSyncService({
    required VaultSession session,
    required VaultController vault,
    required SettingsController settings,
  })  : _session = session,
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

  bool get enabled => _settings.settings.localSync;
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
  }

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
    }
    final wanted =
        enabled && (_session.isUnlocked || (locked && !Platform.isAndroid));
    final path = _session.storage.path;
    final same = path == _syncPath && locked == _syncLocked;
    if (wanted == running && (!wanted || same)) {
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
    bool mayRun() =>
        !_disposed &&
        enabled &&
        (_session.isUnlocked ||
            (_session.state == VaultState.locked && !Platform.isAndroid));
    if (_sync != null || !mayRun()) {
      return;
    }
    await phoneUnlock.load();
    final locked = !_session.isUnlocked;
    if (locked && phoneUnlock.phone == null) {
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
    late final LanSync sync;
    final data = VaultSyncData(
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
  }

  Future<void> setOff(LanDevice device, bool off) =>
      _required().setOff(device, off);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) {
      return;
    }
    if (state == AppLifecycleState.paused) {
      _sync?.pause();
    } else if (state == AppLifecycleState.resumed) {
      _sync?.resume();
    }
  }

  void _notify() {
    if (!_disposed) {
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
    unawaited(_changes.close());
    super.dispose();
  }
}
