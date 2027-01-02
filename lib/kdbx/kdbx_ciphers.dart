import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart'
    show
        AESEngine,
        CBCBlockCipher,
        ChaCha7539Engine,
        KeyParameter,
        ParametersWithIV,
        Salsa20Engine,
        StreamCipher;

/// Ciphers that the KDBX format needs on top of Argon2.
///
/// AES, ChaCha20 and Salsa20 for file contents come from pointycastle. Two
/// pieces are written here: the AES key transformation, because it repeats one
/// block operation millions of times, and Twofish, which no Dart package has.
/// Both are checked with published vectors in the tests.
class KdbxCiphers {
  const KdbxCiphers._();

  static Uint8List aesCbc(Uint8List key, Uint8List iv, Uint8List data,
      {required bool encrypt}) {
    final cipher = CBCBlockCipher(AESEngine())
      ..init(encrypt, ParametersWithIV(KeyParameter(key), iv));
    final input = encrypt ? _pad(data) : data;
    final out = Uint8List(input.length);
    for (var i = 0; i < input.length; i += 16) {
      cipher.processBlock(input, i, out, i);
    }
    return encrypt ? out : _unpad(out);
  }

  static Uint8List twofishCbc(Uint8List key, Uint8List iv, Uint8List data,
      {required bool encrypt}) {
    final cipher = Twofish(key);
    final input = encrypt ? _pad(data) : Uint8List.fromList(data);
    final chain = Uint8List.fromList(iv);
    final block = Uint8List(16);
    for (var i = 0; i < input.length; i += 16) {
      if (encrypt) {
        for (var j = 0; j < 16; j++) {
          block[j] = input[i + j] ^ chain[j];
        }
        cipher.encryptBlock(block);
        input.setAll(i, block);
        chain.setAll(0, block);
      } else {
        block.setRange(0, 16, input, i);
        cipher.decryptBlock(block);
        for (var j = 0; j < 16; j++) {
          final c = input[i + j];
          input[i + j] = block[j] ^ chain[j];
          chain[j] = c;
        }
      }
    }
    return encrypt ? input : _unpad(input);
  }

  static Uint8List chaCha20(Uint8List key, Uint8List nonce, Uint8List data) =>
      _chaCha(key, nonce).process(data);

  static StreamCipher _chaCha(Uint8List key, Uint8List nonce) =>
      ChaCha7539Engine()
        ..init(true, ParametersWithIV(KeyParameter(key), nonce));

  /// The stream that hides protected values inside the XML.
  static StreamCipher innerStream(int id, Uint8List key) {
    if (id == 3) {
      final hash = Uint8List.fromList(sha512.convert(key).bytes);
      return _chaCha(Uint8List.sublistView(hash, 0, 32),
          Uint8List.sublistView(hash, 32, 44));
    }
    if (id == 2) {
      return Salsa20Engine()
        ..init(
            true,
            ParametersWithIV(
                KeyParameter(Uint8List.fromList(sha256.convert(key).bytes)),
                Uint8List.fromList(const <int>[
                  0xe8, 0x30, 0x09, 0x4b, 0x97, 0x20, 0x5d, 0x2a, //
                ])));
    }
    throw const FormatException('Unknown inner stream');
  }

  static Uint8List _pad(Uint8List data) {
    final n = 16 - data.length % 16;
    return Uint8List(data.length + n)
      ..setAll(0, data)
      ..fillRange(data.length, data.length + n, n);
  }

  static Uint8List _unpad(Uint8List data) {
    final n = data.isEmpty ? 0 : data.last;
    if (n < 1 || n > 16 || n > data.length) {
      throw const FormatException('Bad padding');
    }
    for (var i = data.length - n; i < data.length; i++) {
      if (data[i] != n) {
        throw const FormatException('Bad padding');
      }
    }
    return Uint8List.sublistView(data, 0, data.length - n);
  }
}

/// AES-KDF: encrypts the 32-byte key with AES-256-ECB [rounds] times, then
/// hashes it.
Uint8List aesKdf(Uint8List key, Uint8List seed, int rounds) {
  final t = _AesTables.instance;
  final w = t.expand(seed);
  final d = ByteData.sublistView(key);
  final out = ByteData(32);
  for (var half = 0; half < 32; half += 16) {
    final s = Uint32List(4);
    for (var i = 0; i < 4; i++) {
      s[i] = d.getUint32(half + i * 4);
    }
    _aesRepeat(s, w, rounds, t);
    for (var i = 0; i < 4; i++) {
      out.setUint32(half + i * 4, s[i]);
    }
  }
  return Uint8List.fromList(sha256.convert(out.buffer.asUint8List()).bytes);
}

@pragma('vm:unsafe:no-bounds-checks')
void _aesRepeat(Uint32List s, Uint32List w, int rounds, _AesTables t) {
  final t0 = t.t0, t1 = t.t1, t2 = t.t2, t3 = t.t3, box = t.box;
  var a = s[0], b = s[1], c = s[2], d = s[3];
  for (var n = 0; n < rounds; n++) {
    a ^= w[0];
    b ^= w[1];
    c ^= w[2];
    d ^= w[3];
    for (var k = 4; k < 56; k += 4) {
      final e = t0[a >>> 24] ^
          t1[(b >>> 16) & 255] ^
          t2[(c >>> 8) & 255] ^
          t3[d & 255] ^
          w[k];
      final f = t0[b >>> 24] ^
          t1[(c >>> 16) & 255] ^
          t2[(d >>> 8) & 255] ^
          t3[a & 255] ^
          w[k + 1];
      final g = t0[c >>> 24] ^
          t1[(d >>> 16) & 255] ^
          t2[(a >>> 8) & 255] ^
          t3[b & 255] ^
          w[k + 2];
      d = t0[d >>> 24] ^
          t1[(a >>> 16) & 255] ^
          t2[(b >>> 8) & 255] ^
          t3[c & 255] ^
          w[k + 3];
      a = e;
      b = f;
      c = g;
    }
    final e = (box[a >>> 24] << 24 |
            box[(b >>> 16) & 255] << 16 |
            box[(c >>> 8) & 255] << 8 |
            box[d & 255]) ^
        w[56];
    final f = (box[b >>> 24] << 24 |
            box[(c >>> 16) & 255] << 16 |
            box[(d >>> 8) & 255] << 8 |
            box[a & 255]) ^
        w[57];
    final g = (box[c >>> 24] << 24 |
            box[(d >>> 16) & 255] << 16 |
            box[(a >>> 8) & 255] << 8 |
            box[b & 255]) ^
        w[58];
    d = (box[d >>> 24] << 24 |
            box[(a >>> 16) & 255] << 16 |
            box[(b >>> 8) & 255] << 8 |
            box[c & 255]) ^
        w[59];
    a = e;
    b = f;
    c = g;
  }
  s[0] = a;
  s[1] = b;
  s[2] = c;
  s[3] = d;
}

class _AesTables {
  _AesTables._() {
    var p = 1, q = 1;
    do {
      p = (p ^ (p << 1) ^ (p & 0x80 != 0 ? 0x1b : 0)) & 255;
      q ^= q << 1;
      q ^= q << 2;
      q ^= q << 4;
      q &= 255;
      if (q & 0x80 != 0) {
        q ^= 0x09;
      }
      int rot(int v, int n) => ((v << n) | (v >> (8 - n))) & 255;
      box[p] = q ^ rot(q, 1) ^ rot(q, 2) ^ rot(q, 3) ^ rot(q, 4) ^ 0x63;
    } while (p != 1);
    box[0] = 0x63;
    for (var i = 0; i < 256; i++) {
      final s = box[i];
      final s2 = ((s << 1) ^ (s & 0x80 != 0 ? 0x1b : 0)) & 255;
      final v = s2 << 24 | s << 16 | s << 8 | (s2 ^ s);
      t0[i] = v;
      t1[i] = v >>> 8 | v << 24;
      t2[i] = v >>> 16 | v << 16;
      t3[i] = v >>> 24 | v << 8;
    }
  }

  static final _AesTables instance = _AesTables._();

  final Uint32List box = Uint32List(256);
  final Uint32List t0 = Uint32List(256),
      t1 = Uint32List(256),
      t2 = Uint32List(256),
      t3 = Uint32List(256);

  /// The AES-256 key schedule.
  Uint32List expand(Uint8List key) {
    final d = ByteData.sublistView(key);
    final w = Uint32List(60);
    for (var i = 0; i < 8; i++) {
      w[i] = d.getUint32(i * 4);
    }
    int sub(int v) =>
        box[v >>> 24] << 24 |
        box[(v >>> 16) & 255] << 16 |
        box[(v >>> 8) & 255] << 8 |
        box[v & 255];
    var rcon = 1;
    for (var i = 8; i < 60; i++) {
      var v = w[i - 1];
      if (i % 8 == 0) {
        v = sub((v << 8 | v >>> 24) & 0xffffffff) ^ (rcon << 24);
        rcon <<= 1;
      } else if (i % 8 == 4) {
        v = sub(v);
      }
      w[i] = w[i - 8] ^ v;
    }
    return w;
  }
}

/// Twofish with a 256-bit key.
class Twofish {
  Twofish(Uint8List key) {
    if (key.length != 32) {
      throw const FormatException('Twofish needs a 256-bit key');
    }
    final even = List<int>.filled(4, 0), odd = List<int>.filled(4, 0);
    final d = ByteData.sublistView(key);
    final s = List<int>.filled(4, 0);
    for (var i = 0; i < 4; i++) {
      even[i] = d.getUint32(i * 8, Endian.little);
      odd[i] = d.getUint32(i * 8 + 4, Endian.little);
      s[3 - i] = _rs(key, i * 8);
    }
    for (var i = 0; i < 20; i++) {
      final a = _h(2 * i * 0x01010101, even);
      var b = _h((2 * i + 1) * 0x01010101, odd);
      b = _rol(b, 8);
      _k[2 * i] = a + b;
      _k[2 * i + 1] = _rol((a + 2 * b) & 0xffffffff, 9);
    }
    for (var i = 0; i < 256; i++) {
      for (var j = 0; j < 4; j++) {
        _s[j][i] = _h(i << (8 * j), s, only: j);
      }
    }
  }

  final Uint32List _k = Uint32List(40);
  final List<Uint32List> _s =
      List<Uint32List>.generate(4, (_) => Uint32List(256));

  static int _rol(int v, int n) => ((v << n) | (v >>> (32 - n))) & 0xffffffff;
  static int _ror(int v, int n) => ((v >>> n) | (v << (32 - n))) & 0xffffffff;

  static Uint8List _q(List<String> t) {
    final n = t
        .map(
            (row) => row.split('').map((c) => int.parse(c, radix: 16)).toList())
        .toList();
    int ror4(int v) => ((v >> 1) | (v << 3)) & 15;
    return Uint8List.fromList(List<int>.generate(256, (x) {
      var a = x >> 4, b = x & 15;
      for (var i = 0; i < 4; i += 2) {
        final a1 = a ^ b, b1 = a ^ ror4(b) ^ ((a << 3) & 15);
        a = n[i][a1];
        b = n[i + 1][b1];
      }
      return b << 4 | a;
    }));
  }

  static final Uint8List _q0 = _q(const <String>[
    '817d6f320b59eca4', 'ecb81235f4a6709d', //
    'ba5e6d90c8f32471', 'd7f4126e9b3085ca',
  ]);
  static final Uint8List _q1 = _q(const <String>[
    '28bdf76e31940ac5', '1e2b4c376da5f908', //
    '4c75169a0ed82b3f', 'b951c3de647f208a',
  ]);

  static int _mul(int a, int b, int poly) {
    var r = 0;
    while (b != 0) {
      if (b & 1 != 0) {
        r ^= a;
      }
      a <<= 1;
      if (a & 0x100 != 0) {
        a ^= poly;
      }
      b >>= 1;
    }
    return r;
  }

  static const List<List<int>> _mds = <List<int>>[
    <int>[0x01, 0xef, 0x5b, 0x5b],
    <int>[0x5b, 0xef, 0xef, 0x01],
    <int>[0xef, 0x5b, 0x01, 0xef],
    <int>[0xef, 0x01, 0xef, 0x5b],
  ];
  static const List<List<int>> _rsMatrix = <List<int>>[
    <int>[0x01, 0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e],
    <int>[0xa4, 0x56, 0x82, 0xf3, 0x1e, 0xc6, 0x68, 0xe5],
    <int>[0x02, 0xa1, 0xfc, 0xc1, 0x47, 0xae, 0x3d, 0x19],
    <int>[0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e, 0x03],
  ];

  static int _rs(Uint8List key, int at) {
    var out = 0;
    for (var row = 0; row < 4; row++) {
      var v = 0;
      for (var i = 0; i < 8; i++) {
        v ^= _mul(key[at + i], _rsMatrix[row][i], 0x14d);
      }
      out |= v << (8 * row);
    }
    return out;
  }

  /// The function h. With [only], just the part that one input byte causes.
  static int _h(int x, List<int> l, {int? only}) {
    int byte(int v, int i) => (v >>> (8 * i)) & 255;
    final q0 = _q0, q1 = _q1;
    final y = <int>[
      q1[q0[q0[q1[q1[byte(x, 0)] ^ byte(l[3], 0)] ^ byte(l[2], 0)] ^
              byte(l[1], 0)] ^
          byte(l[0], 0)],
      q0[q0[q1[q1[q0[byte(x, 1)] ^ byte(l[3], 1)] ^ byte(l[2], 1)] ^
              byte(l[1], 1)] ^
          byte(l[0], 1)],
      q1[q1[q0[q0[q0[byte(x, 2)] ^ byte(l[3], 2)] ^ byte(l[2], 2)] ^
              byte(l[1], 2)] ^
          byte(l[0], 2)],
      q0[q1[q1[q0[q1[byte(x, 3)] ^ byte(l[3], 3)] ^ byte(l[2], 3)] ^
              byte(l[1], 3)] ^
          byte(l[0], 3)],
    ];
    var out = 0;
    for (var row = 0; row < 4; row++) {
      var v = 0;
      for (var i = 0; i < 4; i++) {
        if (only == null || only == i) {
          v ^= _mul(y[i], _mds[row][i], 0x169);
        }
      }
      out |= v << (8 * row);
    }
    return out;
  }

  int _g(int x) =>
      _s[0][x & 255] ^
      _s[1][(x >>> 8) & 255] ^
      _s[2][(x >>> 16) & 255] ^
      _s[3][x >>> 24];

  void encryptBlock(Uint8List block) {
    final d = ByteData.sublistView(block);
    var a = d.getUint32(0, Endian.little) ^ _k[0];
    var b = d.getUint32(4, Endian.little) ^ _k[1];
    var c = d.getUint32(8, Endian.little) ^ _k[2];
    var e = d.getUint32(12, Endian.little) ^ _k[3];
    for (var r = 0; r < 16; r++) {
      final t0 = _g(a), t1 = _g(_rol(b, 8));
      final c1 = _ror(c ^ ((t0 + t1 + _k[2 * r + 8]) & 0xffffffff), 1);
      final e1 = _rol(e, 1) ^ ((t0 + 2 * t1 + _k[2 * r + 9]) & 0xffffffff);
      c = a;
      e = b;
      a = c1;
      b = e1;
    }
    d
      ..setUint32(0, c ^ _k[4], Endian.little)
      ..setUint32(4, e ^ _k[5], Endian.little)
      ..setUint32(8, a ^ _k[6], Endian.little)
      ..setUint32(12, b ^ _k[7], Endian.little);
  }

  void decryptBlock(Uint8List block) {
    final d = ByteData.sublistView(block);
    var c = d.getUint32(0, Endian.little) ^ _k[4];
    var e = d.getUint32(4, Endian.little) ^ _k[5];
    var a = d.getUint32(8, Endian.little) ^ _k[6];
    var b = d.getUint32(12, Endian.little) ^ _k[7];
    for (var r = 15; r >= 0; r--) {
      final t0 = _g(c), t1 = _g(_rol(e, 8));
      final a1 = _rol(a, 1) ^ ((t0 + t1 + _k[2 * r + 8]) & 0xffffffff);
      final b1 = _ror(b ^ ((t0 + 2 * t1 + _k[2 * r + 9]) & 0xffffffff), 1);
      a = c;
      b = e;
      c = a1;
      e = b1;
    }
    d
      ..setUint32(0, a ^ _k[0], Endian.little)
      ..setUint32(4, b ^ _k[1], Endian.little)
      ..setUint32(8, c ^ _k[2], Endian.little)
      ..setUint32(12, e ^ _k[3], Endian.little);
  }
}

/// SHA-256 of several parts.
Uint8List sha256All(Iterable<List<int>> parts) => Uint8List.fromList(
    sha256.convert(<int>[for (final part in parts) ...part]).bytes);

/// SHA-512 of several parts.
Uint8List sha512All(Iterable<List<int>> parts) => Uint8List.fromList(
    sha512.convert(<int>[for (final part in parts) ...part]).bytes);

String bytesToHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List hexToBytes(String hex) => Uint8List.fromList(<int>[
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

/// A KDBX UUID (base64 of 16 bytes) for an id of ours, which is 32 hex digits.
/// Other ids get a UUID that is always the same.
String uuidForId(String id) =>
    base64.encode(RegExp(r'^[0-9a-f]{32}$').hasMatch(id)
        ? hexToBytes(id)
        : sha256.convert(utf8.encode(id)).bytes.sublist(0, 16));

String idForUuid(String uuid) => bytesToHex(base64.decode(uuid.trim()));
