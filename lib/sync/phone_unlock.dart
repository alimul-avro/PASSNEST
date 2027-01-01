import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as x;
import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/security/secret_bytes.dart';
import 'lan_transport.dart';
import 'sync_crypto.dart';

/// What the phone is asked.
class PhoneAsk {
  PhoneAsk._(this.id, this.computer, {this.number, Uint8List? ephemeral})
      : _ephemeral = ephemeral;

  final String id;
  final String computer;

  /// The number that the PC shows, or null when the phone is being set up.
  final int? number;
  final Uint8List? _ephemeral;

  bool get isSetup => number == null;
}

/// Opens the database of a PC with a passkey that is on a phone.
///
/// The phone makes a pair of X25519 keys for each PC, and the private one never
/// leaves it. The PC encrypts the key of its database for the public one and
/// keeps only the result. To open it, the PC needs an answer that only the
/// phone can calculate, and the phone gives it after its owner agreed there.
/// Each unlock encrypts anew, so an old answer opens nothing.
///
/// All messages travel inside the encrypted connection of paired devices.
class PhoneUnlock extends ChangeNotifier {
  PhoneUnlock({
    required this.isPhone,
    required this.deviceName,
    required this.read,
    required this.write,
    required this.scope,
    this.onKey,
  });

  final bool isPhone;
  final String Function() deviceName;
  final Future<String?> Function(String name) read;
  final Future<void> Function(String name, String? value) write;

  /// Names the database that is chosen now.
  final String Function() scope;

  /// Gets the key of the database after the phone agreed.
  Future<void> Function(Uint8List key)? onKey;

  static const Duration _waitFor = Duration(minutes: 2);
  static final x.X25519 _agree = x.X25519();
  static final Random _random = Random.secure();

  final Set<Future<void> Function(Uint8List message)> _links =
      <Future<void> Function(Uint8List message)>{};

  // On the PC.
  Map<String, dynamic>? _record;
  SecretBytes? _sealed;
  String? _setupId;
  int? _number;

  // On the phone.
  Map<String, dynamic> _keys = <String, dynamic>{};
  PhoneAsk? _ask;

  /// An answer that couldn't be sent, because the connection ended meanwhile.
  Map<String, Object?>? _unsent;

  String? _loadedScope;
  Timer? _timeout;
  String? _problem;
  bool _disposed = false;

  String get _name =>
      'passnest.unlock.${isPhone ? 'phone' : 'pc'}.v1${scope()}';

  /// The phone that can unlock this PC, if any.
  String? get phone => _record?['phone'] as String?;

  /// PC: names the key that the phone has.
  String? get recordId => _record?['id'] as String?;
  bool get ready => _record?['box'] != null;

  /// PC: the phone is being set up now.
  bool get settingUp => _setupId != null;

  /// PC: waits for the phone, which has to show this number too.
  int? get number => _number;

  /// Why the last request ended without success.
  String? get problem => _problem;

  /// Phone: the question to show now.
  PhoneAsk? get ask => _ask;

  /// Phone: the PCs that this phone can unlock, by the ids of their keys.
  Map<String, String> get computers => <String, String>{
        for (final MapEntry(:key, :value) in _keys.entries)
          key: (value as Map)['name'] as String
      };

  /// Reads what is saved for the chosen database.
  Future<void> load() async {
    final name = _name;
    if (_loadedScope == name) {
      return;
    }
    Map<String, dynamic>? saved;
    try {
      final text = await read(name);
      saved = text == null ? null : jsonDecode(text) as Map<String, dynamic>;
    } on Object {
      saved = null; // Unreadable: it has to be set up again.
    }
    if (_disposed || name != _name) {
      return;
    }
    _end();
    _loadedScope = name;
    _sealed = null;
    if (isPhone) {
      _keys = saved ?? <String, dynamic>{};
    } else {
      _record = saved;
    }
    _notify();
  }

  // Both sides

  /// Passes messages about unlocking on, and the others to [inner]. While the
  /// database is locked there is no [inner], and nothing else is answered.
  LanSession session(
          LanSession? inner, Future<void> Function(Uint8List message) send) =>
      _UnlockSession(this, inner, send);

  static const String _mark = '{"unlock":';

  static bool _isOurs(Uint8List message) {
    if (message.length < _mark.length) {
      return false;
    }
    for (var i = 0; i < _mark.length; i++) {
      if (message[i] != _mark.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  static Uint8List _pack(String kind, Map<String, Object?> data) =>
      utf8.encode(jsonEncode(<String, Object?>{'unlock': kind, ...data}));

  /// Sends to every connected device. Only the one with the key can answer.
  Future<int> _broadcast(String kind, Map<String, Object?> data) async {
    final message = _pack(kind, data);
    var sent = 0;
    for (final link in _links.toList()) {
      try {
        await link(message);
        sent++;
      } on Object {
        _links.remove(link);
      }
    }
    return sent;
  }

  Future<void> _connected(Future<void> Function(Uint8List) send) async {
    _links.add(send);
    final request = await _request();
    if (request != null) {
      await send(request);
    }
    final unsent = _unsent;
    if (unsent != null) {
      _unsent = null;
      await send(_pack('opened', unsent));
    }
  }

  Future<void> _receive(Uint8List message) async {
    if (message.length > 4096) {
      throw const FormatException('Too long');
    }
    final data = jsonDecode(utf8.decode(message)) as Map<String, dynamic>;
    final id = data['id'];
    if (id is! String || id.length != 32) {
      throw const FormatException('Unknown message');
    }
    switch (data['unlock']) {
      case 'setup' when isPhone:
        _show(PhoneAsk._(id, _cleanName(data['name'])));
      case 'open' when isPhone:
        final known = _keys[id] as Map?;
        final number = data['number'];
        if (known != null && number is int && _ask?.id != id) {
          _show(PhoneAsk._(id, known['name'] as String,
              number: number, ephemeral: base64.decode(data['key'] as String)));
        }
      case 'over' when isPhone:
        if (_ask?.id == id) {
          _end();
          _notify();
        }
      case 'key' when !isPhone:
        await _finishSetup(id, data);
      case 'opened' when !isPhone:
        await _open(id, base64.decode(data['key'] as String));
      case 'refused' when !isPhone:
        if (id == _setupId || (id == _record?['id'] && _number != null)) {
          _end(problem: 'The phone did not allow it.');
          _notify();
        }
      case 'forget':
        if (isPhone ? _keys.containsKey(id) : _record?['id'] == id) {
          await _forget(id);
        }
    }
  }

  Future<void> _forget(String id) async {
    if (isPhone) {
      _keys.remove(id);
      await write(_name, _keys.isEmpty ? null : jsonEncode(_keys));
    } else {
      _record = null;
      _sealed = null;
      await write(_name, null);
    }
    _end();
    _notify();
  }

  /// Ends the unlocking by phone, on this device and on the connected other.
  Future<void> remove(String id) async {
    await _forget(id);
    await _broadcast('forget', <String, Object?>{'id': id});
  }

  void _end({String? problem}) {
    _timeout?.cancel();
    _timeout = null;
    _setupId = null;
    _number = null;
    _ask = null;
    _problem = problem;
  }

  void _startTimeout() {
    _timeout?.cancel();
    _timeout = Timer(_waitFor, () {
      _unsent = null;
      _end(problem: isPhone ? null : 'The phone did not answer in time.');
      _notify();
    });
  }

  /// Ends a question or a request without success.
  Future<void> cancel() async {
    final id = _ask?.id ?? _setupId ?? _record?['id'];
    final waiting = _ask != null || _setupId != null || _number != null;
    _end();
    _notify();
    if (waiting) {
      await _broadcast(
          isPhone ? 'refused' : 'over', <String, Object?>{'id': id});
    }
  }

  /// Forgets the connections and, unless the PC waits, what is going on.
  void disconnected() {
    _links.clear();
    if (_number == null && (_ask != null || _setupId != null)) {
      _end();
      _notify();
    }
  }

  static String _cleanName(Object? name) {
    final text = '${name ?? ''}'.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
    return text.isEmpty ? 'PC' : text.substring(0, min(60, text.length));
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timeout?.cancel();
    _links.clear();
    super.dispose();
  }

  // The PC

  /// Asks the connected phone to make a key for this PC.
  Future<void> setUp() async {
    _end();
    final id = _setupId = newId();
    _startTimeout();
    _notify();
    if (await _broadcast(
            'setup', <String, Object?>{'id': id, 'name': deviceName()}) ==
        0) {
      _end();
      _notify();
      throw const ValidationException(
          'Connect the phone first. Open PASSNEST there and unlock it.');
    }
  }

  Future<void> _finishSetup(String id, Map<String, dynamic> data) async {
    final key = _sealed;
    if (id != _setupId || key == null || key.isDestroyed) {
      return;
    }
    final public = base64.decode(data['key'] as String);
    if (public.length != 32) {
      throw const FormatException('Unknown key');
    }
    _end();
    _record = <String, dynamic>{
      'id': id,
      'phone': _cleanName(data['name']),
      'public': base64.encode(public),
    };
    await _seal(key);
    _notify();
  }

  /// Keeps what is saved up to date with the key of the open database. Call it
  /// after each unlock, and after the passphrase was changed.
  Future<void> refresh(SecretBytes key) async {
    if (identical(key, _sealed) || isPhone) {
      return;
    }
    _sealed = key;
    if (_number != null) {
      // Someone typed the passphrase while the phone was asked.
      await cancel();
    }
    if (_record != null) {
      await _seal(key);
    }
  }

  void locked() => _sealed = null;

  Future<void> _seal(SecretBytes key) async {
    final record = _record;
    if (record == null || key.isDestroyed) {
      return;
    }
    final public = base64.decode(record['public'] as String);
    final mine = await _agree.newKeyPair();
    final ephemeral = (await mine.extractPublicKey()).bytes;
    final wrap =
        await _answer(mine, other: public, ephemeral: ephemeral, phone: public);
    if (key.isDestroyed || _record != record) {
      return;
    }
    final box = await seal(wrap, _context(record), key.bytes);
    if (_record != record) {
      return;
    }
    record['ephemeral'] = base64.encode(ephemeral);
    record['box'] = base64.encode(box);
    await write(_name, jsonEncode(record));
  }

  static String _context(Map<String, dynamic> record) =>
      'passnest-phone-unlock-1 ${record['id']}';

  /// The key that both sides calculate, each with its own private key.
  static Future<Uint8List> _answer(x.SimpleKeyPair mine,
      {required List<int> other,
      required List<int> ephemeral,
      required List<int> phone}) async {
    final shared = await _agree.sharedSecretKey(
        keyPair: mine,
        remotePublicKey: x.SimplePublicKey(other, type: x.KeyPairType.x25519));
    final bytes = await shared.extractBytes();
    if (bytes.every((b) => b == 0)) {
      throw const FormatException('Unusable key');
    }
    final key = await x.Hkdf(hmac: x.Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: x.SecretKey(bytes),
      nonce: <int>[...ephemeral, ...phone],
      info: utf8.encode('passnest-phone-unlock-1'),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  /// Asks the phone to open the database. If it isn't connected yet, it is
  /// asked as soon as it is.
  Future<void> request() async {
    if (_record?['box'] == null) {
      return;
    }
    _end();
    _number = 10 + _random.nextInt(90);
    _startTimeout();
    _notify();
    final message = await _request();
    if (message != null) {
      for (final link in _links.toList()) {
        try {
          await link(message);
        } on Object {
          _links.remove(link);
        }
      }
    }
  }

  Future<Uint8List?> _request() async {
    final record = _record, number = _number;
    return record == null || number == null
        ? null
        : _pack('open', <String, Object?>{
            'id': record['id'],
            'key': record['ephemeral'],
            'number': number,
          });
  }

  Future<void> _open(String id, Uint8List answer) async {
    final record = _record;
    if (record == null || id != record['id'] || _number == null) {
      return;
    }
    _end();
    // Closes a question that the phone got twice.
    await _broadcast('over', <String, Object?>{'id': id});
    try {
      final key = await unseal(
          answer, _context(record), base64.decode(record['box'] as String));
      await onKey?.call(key);
    } on WrongKey {
      _problem = 'The answer of the phone does not fit. Try again.';
    } on Object catch (error) {
      _problem = safeErrorMessage(error);
    }
    _notify();
  }

  // The phone

  void _show(PhoneAsk ask) {
    _end();
    _ask = ask;
    _startTimeout();
    _notify();
  }

  /// The owner of the phone agreed.
  Future<void> allow(PhoneAsk ask) async {
    if (_ask != ask) {
      throw const ValidationException('The PC is no longer waiting.');
    }
    if (ask.isSetup) {
      final pair = await _agree.newKeyPair();
      final public = (await pair.extractPublicKey()).bytes;
      _keys[ask.id] = <String, Object?>{
        'name': ask.computer,
        'private': base64.encode(await pair.extractPrivateKeyBytes()),
      };
      await write(_name, jsonEncode(_keys));
      _end();
      _notify();
      if (await _broadcast('key', <String, Object?>{
            'id': ask.id,
            'name': deviceName(),
            'key': base64.encode(public),
          }) ==
          0) {
        await _forget(ask.id);
        throw const ValidationException('The PC is no longer connected.');
      }
      return;
    }
    final saved = _keys[ask.id] as Map?;
    if (saved == null) {
      throw const ValidationException('This phone has no key for that PC.');
    }
    final pair = await _agree
        .newKeyPairFromSeed(base64.decode(saved['private'] as String));
    final public = (await pair.extractPublicKey()).bytes;
    final ephemeral = ask._ephemeral!;
    final answer = <String, Object?>{
      'id': ask.id,
      'key': base64.encode(await _answer(pair,
          other: ephemeral, ephemeral: ephemeral, phone: public)),
    };
    _end();
    _notify();
    if (await _broadcast('opened', answer) == 0) {
      // The fingerprint prompt can interrupt the connection for a moment.
      _unsent = answer;
      _startTimeout();
    }
  }
}

/// Adds [PhoneUnlock] to the data that connected devices exchange. While the
/// database is [locked], it is all that they exchange.
class PhoneUnlockData implements LanData {
  PhoneUnlockData(this._data, this._unlock, {required this.locked});

  final LanData _data;
  final PhoneUnlock _unlock;
  final bool locked;

  @override
  String get deviceName => _data.deviceName;
  @override
  bool get isPhone => _data.isPhone;
  @override
  Stream<void> get changes => _data.changes;
  @override
  Future<void> joined() => _data.joined();
  @override
  LanSession session(Future<void> Function(Uint8List message) send) =>
      _unlock.session(locked ? null : _data.session(send), send);
}

class _UnlockSession implements LanSession {
  _UnlockSession(this._unlock, this._inner, this._send);

  final PhoneUnlock _unlock;
  final LanSession? _inner;
  final Future<void> Function(Uint8List message) _send;

  @override
  Future<void> start() async {
    await _unlock._connected(_send);
    await _inner?.start();
  }

  @override
  Future<void> receive(Uint8List message) async {
    if (PhoneUnlock._isOurs(message)) {
      await _unlock._receive(message);
    } else {
      await _inner?.receive(message);
    }
  }

  @override
  Future<void> push() async => _inner?.push();
}
