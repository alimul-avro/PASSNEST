import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart' as x;
import 'package:flutter/foundation.dart';

import '../core/security/safe_logger.dart';
import '../core/security/secret_bytes.dart';
import 'sync_crypto.dart';
import 'vault_merge.dart';

/// Another device, as the mailbox remembers it.
class MailboxPeer {
  MailboxPeer(this.key);

  /// Items for this device are encrypted for this public key.
  String key;

  /// The versions that it confirmed to have.
  Map<String, int> known = <String, int>{};

  /// What it doesn't have yet, by the ids of the items.
  final Map<String, ({int version, String box})> out =
      <String, ({int version, String box})>{};
}

/// Lets devices exchange changes while their vaults are locked.
///
/// A locked device can neither read its vault nor what arrives. Each device
/// has a pair of X25519 keys, and the private one is encrypted with the key of
/// the vault. Changes are encrypted for the public key of the other device as
/// soon as they are made, so a locked device can pass on what is waiting, and
/// keep what it gets until it is unlocked.
///
/// The file also names the version of each item. It is encrypted with a key
/// from the protected storage of the system.
class SyncMailbox {
  SyncMailbox({
    required this.folder,
    required this.scope,
    required this.readSecret,
    required this.writeSecret,
  });

  /// Where the file is, or null to keep everything in memory.
  final String? folder;

  /// Names the database that is chosen now.
  final String Function() scope;
  final Future<String?> Function(String name) readSecret;
  final Future<void> Function(String name, String? value) writeSecret;

  static const String _context = 'passnest-mailbox-1';

  /// Larger items wait until both devices are unlocked.
  static const int _largest = 6 * 1024 * 1024;
  static final x.X25519 _agree = x.X25519();

  String? _scope;
  Uint8List? _fileKey;
  File? _file;
  String device = '';
  String? _private;

  /// The public key of this device.
  String key = '';
  Map<String, int> _have = <String, int>{};
  final Map<String, MailboxPeer> peers = <String, MailboxPeer>{};
  List<Map<String, Object?>> _inbox = <Map<String, Object?>>[];

  x.SimpleKeyPair? _pair;
  Future<void> _work = Future<void>.value();

  bool get hasMail => _inbox.isNotEmpty;
  bool get ready => key.isNotEmpty;

  /// What this device has or is going to have after the next unlock.
  Map<String, int> get have {
    final all = Map<String, int>.of(_have);
    for (final item in _inbox) {
      final id = item['id'] as String, version = item['v'] as int;
      all[id] = max(version, all[id] ?? 0);
    }
    return all;
  }

  int _queued = 0;
  bool _changed = false;

  /// One step after the other. The file is written after the last one of a
  /// group, because hundreds of items can arrive at once.
  Future<T> _inOrder<T>(Future<T> Function() action) {
    _queued++;
    final result = _work.then((_) async {
      try {
        return await action();
      } finally {
        if (--_queued == 0 && _changed) {
          _changed = false;
          await _write();
        }
      }
    });
    _work = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _save() => _changed = true;

  /// Waits until everything so far is saved.
  Future<void> settled() => _work;

  /// Reads what is saved for the chosen database.
  Future<void> load() => _inOrder(() async {
        final scope = this.scope();
        if (_scope == scope) {
          return;
        }
        _reset();
        final name = 'passnest.mailbox.v1$scope';
        final saved = await readSecret(name);
        final fileKey = saved == null ? randomBytes(32) : base64.decode(saved);
        final folder = this.folder;
        final file = folder == null
            ? null
            : File('$folder${Platform.pathSeparator}sync-${await _hash(scope)}'
                '.mailbox');
        if (saved == null) {
          await writeSecret(name, base64.encode(fileKey));
        } else if (file != null && await file.exists()) {
          try {
            _read(jsonDecode(utf8.decode(
                    await unseal(fileKey, _context, await file.readAsBytes())))
                as Map<String, dynamic>);
          } on Object {
            // Unreadable: the next exchange between unlocked devices repairs it.
            _reset();
          }
        }
        if (device.isEmpty) {
          device = newId();
        }
        _fileKey = fileKey;
        _file = file;
        _scope = scope;
      });

  void _reset() {
    _scope = null;
    device = '';
    key = '';
    _private = null;
    _pair = null;
    _have = <String, int>{};
    peers.clear();
    _inbox = <Map<String, Object?>>[];
  }

  static Future<String> _hash(String text) async =>
      (await x.Sha256().hash(utf8.encode(text)))
          .bytes
          .take(8)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();

  void _read(Map<String, dynamic> data) {
    device = data['device'] as String;
    key = data['key'] as String;
    _private = data['private'] as String?;
    _have = (data['have'] as Map).cast<String, int>();
    _inbox = <Map<String, Object?>>[
      for (final item in data['in'] as List) (item as Map).cast(),
    ];
    (data['peers'] as Map).forEach((id, raw) {
      final peer = MailboxPeer((raw as Map)['key'] as String)
        ..known = (raw['known'] as Map).cast<String, int>();
      (raw['out'] as Map).forEach((item, entry) {
        peer.out[item as String] =
            (version: (entry as Map)['v'] as int, box: entry['box'] as String);
      });
      peers[id as String] = peer;
    });
  }

  Future<void> _write() async {
    final file = _file, fileKey = _fileKey;
    if (file == null || fileKey == null) {
      return;
    }
    final data = utf8.encode(jsonEncode(<String, Object?>{
      'device': device,
      'key': key,
      'private': _private,
      'have': _have,
      'in': _inbox,
      'peers': <String, Object?>{
        for (final MapEntry(key: id, value: peer) in peers.entries)
          id: <String, Object?>{
            'key': peer.key,
            'known': peer.known,
            'out': <String, Object?>{
              for (final MapEntry(key: item, :value) in peer.out.entries)
                item: <String, Object?>{'v': value.version, 'box': value.box},
            },
          },
      },
    }));
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(await seal(fileKey, _context, data), flush: true);
    await temp.rename(file.path);
  }

  static Future<Uint8List> _wrapKey(SecretBytes vaultKey) async =>
      Uint8List.fromList(
          await (await x.Hkdf(hmac: x.Hmac.sha256(), outputLength: 32)
                  .deriveKey(
                      secretKey: x.SecretKey(vaultKey.bytes),
                      nonce: const <int>[],
                      info: utf8.encode(_context)))
              .extractBytes());

  /// After an unlock, and after the key of the vault changed.
  Future<void> unlock(SecretBytes vaultKey) => _inOrder(() async {
        if (_scope == null || vaultKey.isDestroyed) {
          return;
        }
        final wrap = await _wrapKey(vaultKey);
        final saved = _private;
        final open = _pair;
        if (open == null && saved != null) {
          try {
            _pair = await _agree.newKeyPairFromSeed(
                await unseal(wrap, _context, base64.decode(saved)));
            return;
          } on WrongKey {
            // The passphrase was changed elsewhere. What is waiting is sent
            // again, because this device doesn't say that it has it.
            _inbox.clear();
          }
        }
        final pair = _pair = open ?? await _agree.newKeyPair();
        key = base64.encode((await pair.extractPublicKey()).bytes);
        _private = base64.encode(await seal(wrap, _context,
            Uint8List.fromList(await pair.extractPrivateKeyBytes())));
        _save();
      });

  void lock() => _pair = null;

  /// Keeps changes for the devices that don't have them yet. What is exported
  /// is read at once, because the vault can be locked a moment later.
  /// [live] are devices that get everything directly now.
  Future<void> note(VaultMerge merge, {Set<String> live = const <String>{}}) {
    final versions = merge.versions();
    final waiting = <(String, MailboxPeer, Map<String, Uint8List>)>[];
    for (final MapEntry(key: id, value: peer) in peers.entries) {
      final ids = <String>[
        for (final MapEntry(key: item, value: version) in versions.entries)
          if (version >
              max(peer.known[item] ?? 0, peer.out[item]?.version ?? 0))
            item,
      ]
        // Categories first, so that items find the one they belong to.
        ..sort((a, b) =>
            (merge.isCategory(a) ? 0 : 1) - (merge.isCategory(b) ? 0 : 1));
      if (ids.isEmpty || (live.contains(id) && ids.length > 50)) {
        continue;
      }
      final items = <String, Uint8List>{};
      for (final item in ids) {
        final data = merge.export(item);
        if (data == null ||
            data.containsKey('gone') &&
                !peer.known.containsKey(item) &&
                !peer.out.containsKey(item)) {
          continue;
        }
        final packed = VaultMerge.pack(
            <String, Object?>{...data, 'version': versions[item]});
        if (packed.length <= _largest) {
          items[item] = packed;
        }
      }
      waiting.add((id, peer, items));
    }
    final scope = _scope;
    return _inOrder(() async {
      if (scope == null || scope != _scope) {
        return;
      }
      _have = versions;
      for (final (id, peer, items) in waiting) {
        if (items.isEmpty || peers[id] != peer) {
          continue;
        }
        final lock = await _lockFor(peer.key);
        for (final MapEntry(key: item, value: packed) in items.entries) {
          final version = versions[item]!;
          if (version > (peer.known[item] ?? 0)) {
            peer.out[item] =
                (version: version, box: await _close(lock, packed));
          }
        }
      }
      _save();
    }).catchError((Object _) {
      SafeLogger.debugEvent('sync_mailbox_note_failed');
    });
  }

  // One key for a group of items. Each item has its own random nonce.
  static Future<({Uint8List key, List<int> ephemeral})> _lockFor(
      String publicKey) async {
    final public = base64.decode(publicKey);
    final mine = await _agree.newKeyPair();
    final ephemeral = (await mine.extractPublicKey()).bytes;
    return (
      key: await _shared(mine, public, ephemeral, public),
      ephemeral: ephemeral
    );
  }

  static Future<String> _close(
          ({Uint8List key, List<int> ephemeral}) lock, Uint8List data) async =>
      base64.encode(<int>[
        ...lock.ephemeral,
        ...await seal(lock.key, _context, data),
      ]);

  static Future<Uint8List> _shared(x.SimpleKeyPair mine, List<int> other,
      List<int> ephemeral, List<int> public) async {
    if (other.length != 32) {
      throw const FormatException('Unknown key');
    }
    final shared = await (await _agree.sharedSecretKey(
            keyPair: mine,
            remotePublicKey:
                x.SimplePublicKey(other, type: x.KeyPairType.x25519)))
        .extractBytes();
    if (shared.every((b) => b == 0)) {
      throw const FormatException('Unusable key');
    }
    return Uint8List.fromList(
        await (await x.Hkdf(hmac: x.Hmac.sha256(), outputLength: 32).deriveKey(
                secretKey: x.SecretKey(shared),
                nonce: <int>[...ephemeral, ...public],
                info: utf8.encode(_context)))
            .extractBytes());
  }

  /// Encrypts an item for a device that is locked now.
  static Future<String> sealFor(String publicKey, Uint8List data) async =>
      _close(await _lockFor(publicKey), data);

  /// Decrypts an item for this device, which has to be unlocked.
  Future<Map<String, dynamic>> open(String box) async {
    final pair = _pair;
    final bytes = base64.decode(box);
    if (pair == null || bytes.length < 32) {
      throw WrongKey();
    }
    final ephemeral = Uint8List.sublistView(bytes, 0, 32);
    final key = await _shared(
        pair, ephemeral, ephemeral, (await pair.extractPublicKey()).bytes);
    return jsonDecode(utf8.decode(
            await unseal(key, _context, Uint8List.sublistView(bytes, 32))))
        as Map<String, dynamic>;
  }

  /// A device told what it has.
  Future<void> met(String id, String publicKey, Map<String, int> known) =>
      _inOrder(() async {
        final peer = peers.putIfAbsent(id, () => MailboxPeer(publicKey));
        if (peer.key != publicKey) {
          peer
            ..key = publicKey
            ..out.clear();
        }
        peer.known = Map<String, int>.of(known);
        peer.out.removeWhere((item, e) => e.version <= (known[item] ?? 0));
        _save();
      });

  /// A device confirmed that it got an item.
  Future<void> confirmed(String id, String item, int version) =>
      _inOrder(() async {
        final peer = peers[id];
        if (peer == null) {
          return;
        }
        peer.known[item] = max(version, peer.known[item] ?? 0);
        final waiting = peer.out[item];
        if (waiting != null && waiting.version <= version) {
          peer.out.remove(item);
        }
        _save();
      });

  /// Keeps an item that arrived while this device is locked.
  Future<void> store(String item, int version, String box, String from) =>
      _inOrder(() async {
        _inbox
          ..removeWhere((e) => e['id'] == item && (e['v'] as int) <= version)
          ..add(<String, Object?>{
            'id': item,
            'v': version,
            'box': box,
            'from': from,
          });
        _save();
      });

  /// Opens what arrived while this device was locked. Call [emptied] after it
  /// was saved in the vault.
  Future<List<({Map<String, dynamic> data, String from})>> mail() async {
    await _work;
    final items = <({Map<String, dynamic> data, String from})>[];
    for (final item in _inbox.toList()) {
      try {
        final data = await open(item['box'] as String);
        if (data['id'] == item['id']) {
          items.add((data: data, from: item['from'] as String));
        }
      } on Object {
        // The other device sends it again, because it isn't in the vault.
      }
    }
    return items;
  }

  Future<void> emptied() => _inOrder(() async {
        _inbox.clear();
        _save();
      });

  /// Forgets the other devices, after one was removed. The rest introduce
  /// themselves again with the next connection.
  Future<void> forgetPeers() => _inOrder(() async {
        peers.clear();
        _save();
      });
}
