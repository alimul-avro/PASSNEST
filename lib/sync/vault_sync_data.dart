import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'lan_transport.dart';
import 'sync_mailbox.dart';
import 'vault_merge.dart';

/// Connects the vault to the network transport.
class VaultSyncData implements LanData {
  VaultSyncData({
    required this.merge,
    required this.name,
    required this.isPhone,
    required this.changes,
    required this.onImported,
    this.onItem,
    this.mailbox,
    this.locked = false,
  }) : assert(!locked || mailbox != null);

  /// The vault that is open now. Not used while it is [locked].
  final VaultMerge Function() merge;
  final String Function() name;
  @override
  String get deviceName => name();
  @override
  final bool isPhone;
  @override
  final Stream<void> changes;

  /// Called after items from another device were taken over.
  final void Function() onImported;

  /// Gets the title of each item that changed, or an empty text for something
  /// without one, and the name of the device it came from.
  final void Function(String title, String from)? onItem;

  /// Keeps changes for devices that are away, and what arrives while locked.
  final SyncMailbox? mailbox;
  final bool locked;

  /// The devices that are connected now and unlocked.
  final Set<String> live = <String>{};

  /// Takes over one item. Returns whether anything changed.
  static bool import(VaultMerge merge, Map<String, Object?> data, String from,
      void Function(String title, String from)? onItem) {
    if (!merge.import(data)) {
      return false;
    }
    final record = merge.document.records
        .where((record) => record.id == data['id'])
        .firstOrNull;
    onItem?.call(record?.title ?? '', from);
    return true;
  }

  @override
  Future<void> joined() async {}

  @override
  LanSession session(Future<void> Function(Uint8List message) send) =>
      _VaultSession(this, send);
}

/// First both sides tell which version of each item they have, then each sends
/// what is newer on its side. Later changes follow as they happen, and each is
/// confirmed.
///
/// A locked side only takes items that are encrypted for its mailbox, and only
/// passes on what waits in there for the other side.
class _VaultSession implements LanSession {
  _VaultSession(this._data, this._send);

  final VaultSyncData _data;
  final Future<void> Function(Uint8List message) _send;

  /// The versions that the other side has.
  Map<String, int>? _known;
  String _device = '';
  String _name = '';

  /// The key for a side that is locked.
  String? _sealFor;
  bool _pushing = false;
  bool _again = false;

  /// The transport allows 40 MB, and encryption adds a third and a little.
  static const int _maxMessage = 38 * 1024 * 1024;

  @override
  Future<void> start() {
    final mailbox = _data.mailbox;
    return _send(VaultMerge.pack(<String, Object?>{
      'have': _data.locked ? mailbox!.have : _data.merge().versions(),
      'name': _data.deviceName,
      if (mailbox != null && mailbox.ready) ...<String, Object?>{
        'device': mailbox.device,
        'key': mailbox.key,
        'locked': _data.locked,
      },
    }));
  }

  @override
  Future<void> receive(Uint8List message) async {
    final data = jsonDecode(utf8.decode(message));
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Unknown message');
    }
    final mailbox = _data.mailbox;
    if (data['have'] is Map) {
      final known = (data['have'] as Map).cast<String, int>();
      _name = '${data['name'] ?? ''}';
      final device = data['device'], key = data['key'];
      if (mailbox != null && device is String && key is String) {
        if (device.length != 32 || base64.decode(key).length != 32) {
          throw const FormatException('Unknown device');
        }
        _data.live.remove(_device);
        _device = device;
        if (data['locked'] == true) {
          _sealFor = key;
        } else {
          _sealFor = null;
          _data.live.add(device);
        }
        await mailbox.met(device, key, known);
      }
      _known = known;
      unawaited(push().catchError((Object _) {}));
      return;
    }
    final got = data['got'];
    if (got is String) {
      await mailbox?.confirmed(_device, got, data['version'] as int);
      return;
    }
    final id = data['id'], version = data['version'], box = data['sealed'];
    if (_data.locked) {
      if (id is! String || version is! int || box is! String) {
        throw const FormatException('Only sealed items while locked');
      }
      await mailbox!.store(id, version, box, _name);
    } else {
      var item = data;
      if (box is String) {
        item = await mailbox!.open(box);
        if (item['id'] != id || item['version'] != version) {
          throw const FormatException('Another item');
        }
      }
      if (VaultSyncData.import(_data.merge(), item, _name, _data.onItem)) {
        _data.onImported();
      }
    }
    if (id is! String || version is! int) {
      return;
    }
    final known = _known;
    if (known != null) {
      known[id] = max(version, known[id] ?? 0);
    }
    if (mailbox != null) {
      await mailbox.confirmed(_device, id, version);
      await _send(
          VaultMerge.pack(<String, Object?>{'got': id, 'version': version}));
    }
  }

  @override
  Future<void> push() async {
    final known = _known;
    if (known == null) {
      return;
    }
    if (_pushing) {
      _again = true;
      return;
    }
    _pushing = true;
    try {
      do {
        _again = false;
        await (_data.locked ? _pushWaiting(known) : _pushNew(known));
      } while (_again);
    } finally {
      _pushing = false;
    }
  }

  Future<void> _pushWaiting(Map<String, int> known) async {
    final out = _data.mailbox!.peers[_device]?.out.entries.toList() ??
        const <MapEntry<String, ({int version, String box})>>[];
    for (final MapEntry(key: id, :value) in out) {
      if (value.version <= (known[id] ?? 0)) {
        continue;
      }
      known[id] = value.version;
      await _send(_sealed(id, value.version, value.box));
    }
  }

  static Uint8List _sealed(String id, int version, String box) =>
      VaultMerge.pack(
          <String, Object?>{'id': id, 'version': version, 'sealed': box});

  Future<void> _pushNew(Map<String, int> known) async {
    final merge = _data.merge();
    final versions = merge.versions();
    final ids = versions.keys
        .where((id) => versions[id]! > (known[id] ?? 0))
        .toList()
      // Categories first, so that items find the one they belong to.
      ..sort((a, b) =>
          (merge.isCategory(a) ? 0 : 1) - (merge.isCategory(b) ? 0 : 1));
    for (final id in ids) {
      final data = merge.export(id);
      if (data == null) {
        continue;
      }
      final unseen = !known.containsKey(id) && data.containsKey('gone');
      final version = known[id] = versions[id]!;
      if (unseen) {
        continue; // The other device never had what was deleted.
      }
      var message =
          VaultMerge.pack(<String, Object?>{...data, 'version': version});
      final key = _sealFor;
      if (key != null) {
        if (message.length > _maxMessage ~/ 4 * 3) {
          continue;
        }
        message = _sealed(id, version, await SyncMailbox.sealFor(key, message));
      }
      if (message.length <= _maxMessage) {
        await _send(message);
      }
    }
  }
}
