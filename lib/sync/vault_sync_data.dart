import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'lan_transport.dart';
import 'vault_merge.dart';

/// Connects the unlocked vault to the network transport.
class VaultSyncData implements LanData {
  VaultSyncData({
    required this.merge,
    required this.name,
    required this.isPhone,
    required this.changes,
    required this.onImported,
  });

  /// The vault that is open now.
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

  @override
  Future<void> joined() async {}

  @override
  LanSession session(Future<void> Function(Uint8List message) send) =>
      _VaultSession(this, send);
}

/// First both sides tell which version of each item they have, then each sends
/// what is newer on its side. Later changes follow as they happen.
class _VaultSession implements LanSession {
  _VaultSession(this._data, this._send);

  final VaultSyncData _data;
  final Future<void> Function(Uint8List message) _send;

  /// The versions that the other side has.
  Map<String, int>? _known;
  bool _pushing = false;
  bool _again = false;

  /// The transport allows 40 MB, and encryption adds a little.
  static const int _maxMessage = 38 * 1024 * 1024;

  @override
  Future<void> start() => _send(
      VaultMerge.pack(<String, Object?>{'have': _data.merge().versions()}));

  @override
  Future<void> receive(Uint8List message) async {
    final data = jsonDecode(utf8.decode(message));
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Unknown message');
    }
    if (data['have'] is Map) {
      _known = (data['have'] as Map).cast<String, int>();
      unawaited(push().catchError((Object _) {}));
      return;
    }
    final merge = _data.merge();
    final changed = merge.import(data);
    final known = _known;
    final version = data['version'];
    if (known != null && version is int) {
      known[data['id'] as String] = version;
    }
    if (changed) {
      _data.onImported();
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
          known[id] = versions[id]!;
          if (unseen) {
            continue; // The other device never had what was deleted.
          }
          final message = VaultMerge.pack(
              <String, Object?>{...data, 'version': versions[id]});
          if (message.length <= _maxMessage) {
            await _send(message);
          }
        }
      } while (_again);
    } finally {
      _pushing = false;
    }
  }
}
