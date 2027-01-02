import 'dart:isolate';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show Blake2bDigest;

/// Argon2d and Argon2id (RFC 9106, version 0x13), written for speed.
///
/// KeePassXC tunes its databases to take about one second with optimized native
/// code, so opening one with a general purpose Dart implementation can take
/// very long on a phone. This version keeps the whole state in one flat buffer.
/// The tests compare it with the RFC vectors and with pointycastle.
class FastArgon2 {
  FastArgon2._();

  static const int typeD = 0;
  static const int typeId = 2;

  /// Runs in a separate isolate so the window keeps responding.
  static Future<Uint8List> deriveInBackground({
    required int type,
    required Uint8List password,
    required Uint8List salt,
    required int memoryKib,
    required int iterations,
    required int lanes,
    int version = 0x13,
    Uint8List? secret,
    Uint8List? associatedData,
  }) {
    return Isolate.run(() => derive(
          type: type,
          password: password,
          salt: salt,
          memoryKib: memoryKib,
          iterations: iterations,
          lanes: lanes,
          version: version,
          secret: secret,
          associatedData: associatedData,
        ));
  }

  static Uint8List derive({
    required int type,
    required Uint8List password,
    required Uint8List salt,
    required int memoryKib,
    required int iterations,
    required int lanes,
    int version = 0x13,
    int length = 32,
    Uint8List? secret,
    Uint8List? associatedData,
  }) {
    final h0Input = BytesBuilder(copy: false);
    void le32(int v) => h0Input.add(
        (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
    void part(Uint8List? bytes) {
      le32(bytes?.length ?? 0);
      if (bytes != null) {
        h0Input.add(bytes);
      }
    }

    le32(lanes);
    le32(length);
    le32(memoryKib);
    le32(iterations);
    le32(version);
    le32(type);
    part(password);
    part(salt);
    part(secret);
    part(associatedData);
    final h0 = _blake2b(h0Input.takeBytes(), 64);

    final segment = memoryKib ~/ (4 * lanes);
    final laneLength = segment * 4;
    final blocks = laneLength * lanes;
    final m = Uint64List(blocks * 128);
    final bytes = m.buffer.asUint8List();
    for (var lane = 0; lane < lanes; lane++) {
      for (var i = 0; i < 2; i++) {
        final seed = Uint8List(72)..setAll(0, h0);
        ByteData.sublistView(seed)
          ..setUint32(64, i, Endian.little)
          ..setUint32(68, lane, Endian.little);
        bytes.setAll((lane * laneLength + i) * 1024, _long(seed, 1024));
      }
    }

    final r = Uint64List(128);
    final addresses = Uint64List(128);
    final input = Uint64List(128);
    final zero = Uint64List(128);
    for (var pass = 0; pass < iterations; pass++) {
      for (var slice = 0; slice < 4; slice++) {
        for (var lane = 0; lane < lanes; lane++) {
          final independent = type == typeId && pass == 0 && slice < 2;
          if (independent) {
            input.fillRange(0, 128, 0);
            input[0] = pass;
            input[1] = lane;
            input[2] = slice;
            input[3] = blocks;
            input[4] = iterations;
            input[5] = type;
          }
          void nextAddresses() {
            input[6]++;
            _fill(zero, 0, input, 0, addresses, 0, r, false);
            _fill(zero, 0, addresses, 0, addresses, 0, r, false);
          }

          final start = pass == 0 && slice == 0 ? 2 : 0;
          if (independent && start != 0) {
            nextAddresses();
          }
          var current = lane * laneLength + slice * segment + start;
          var previous = current % laneLength == 0
              ? current + laneLength - 1
              : current - 1;
          for (var i = start; i < segment; i++) {
            if (current % laneLength == 1) {
              previous = current - 1;
            }
            if (independent && i % 128 == 0) {
              nextAddresses();
            }
            final random = independent ? addresses[i % 128] : m[previous * 128];
            final low = random & 0xffffffff;
            final refLane =
                pass == 0 && slice == 0 ? lane : (random >>> 32) % lanes;
            final same = refLane == lane;
            int area;
            if (pass == 0) {
              if (slice == 0) {
                area = i - 1;
              } else if (same) {
                area = slice * segment + i - 1;
              } else {
                area = slice * segment - (i == 0 ? 1 : 0);
              }
            } else if (same) {
              area = laneLength - segment + i - 1;
            } else {
              area = laneLength - segment - (i == 0 ? 1 : 0);
            }
            final x = (low * low) >>> 32;
            final relative = area - 1 - ((area * x) >>> 32);
            final begin = pass == 0 || slice == 3 ? 0 : (slice + 1) * segment;
            final reference =
                refLane * laneLength + (begin + relative) % laneLength;
            _fill(m, previous * 128, m, reference * 128, m, current * 128, r,
                pass > 0 && version != 0x10);
            previous = current;
            current++;
          }
        }
      }
    }

    final last = Uint64List(128);
    for (var lane = 0; lane < lanes; lane++) {
      final at = (lane * laneLength + laneLength - 1) * 128;
      for (var i = 0; i < 128; i++) {
        last[i] ^= m[at + i];
      }
    }
    final out = _long(last.buffer.asUint8List(), length);
    m.fillRange(0, m.length, 0);
    return out;
  }

  static Uint8List _blake2b(Uint8List input, int length) =>
      Blake2bDigest(digestSize: length).process(input);

  static Uint8List _long(Uint8List input, int length) {
    final first = Uint8List(4 + input.length)..setAll(4, input);
    ByteData.sublistView(first).setUint32(0, length, Endian.little);
    if (length <= 64) {
      return _blake2b(first, length);
    }
    final out = Uint8List(length);
    var v = _blake2b(first, 64);
    var at = 0;
    while (true) {
      out.setRange(at, at + 32, v);
      at += 32;
      final left = length - at;
      if (left <= 64) {
        out.setAll(at, _blake2b(v, left));
        return out;
      }
      v = _blake2b(v, 64);
    }
  }

  /// The compression function G: out = P(x ^ y) ^ x ^ y, and ^ out when [mix].
  @pragma('vm:prefer-inline')
  static void _fill(Uint64List x, int xo, Uint64List y, int yo, Uint64List out,
      int oo, Uint64List r, bool mix) {
    if (mix) {
      for (var i = 0; i < 128; i++) {
        final v = x[xo + i] ^ y[yo + i];
        r[i] = v;
        out[oo + i] ^= v;
      }
    } else {
      for (var i = 0; i < 128; i++) {
        r[i] = x[xo + i] ^ y[yo + i];
      }
      // [out] may be one of the inputs, so it is written after both were read.
      out.setRange(oo, oo + 128, r);
    }
    for (var i = 0; i < 128; i += 16) {
      _round(r, i, 2);
    }
    for (var i = 0; i < 16; i += 2) {
      _round(r, i, 16);
    }
    for (var i = 0; i < 128; i++) {
      out[oo + i] ^= r[i];
    }
  }

  /// One BLAKE2b round over eight pairs of words, [step] words apart.
  @pragma('vm:unsafe:no-bounds-checks')
  static void _round(Uint64List r, int o, int step) {
    final p1 = o + step,
        p2 = p1 + step,
        p3 = p2 + step,
        p4 = p3 + step,
        p5 = p4 + step,
        p6 = p5 + step,
        p7 = p6 + step;
    var v0 = r[o], v1 = r[o + 1], v2 = r[p1], v3 = r[p1 + 1];
    var v4 = r[p2], v5 = r[p2 + 1], v6 = r[p3], v7 = r[p3 + 1];
    var v8 = r[p4], v9 = r[p4 + 1], v10 = r[p5], v11 = r[p5 + 1];
    var v12 = r[p6], v13 = r[p6 + 1], v14 = r[p7], v15 = r[p7 + 1];
    const k = 0xffffffff;

    v0 += v4 + 2 * (v0 & k) * (v4 & k);
    v12 ^= v0;
    v12 = (v12 >>> 32) | (v12 << 32);
    v8 += v12 + 2 * (v8 & k) * (v12 & k);
    v4 ^= v8;
    v4 = (v4 >>> 24) | (v4 << 40);
    v0 += v4 + 2 * (v0 & k) * (v4 & k);
    v12 ^= v0;
    v12 = (v12 >>> 16) | (v12 << 48);
    v8 += v12 + 2 * (v8 & k) * (v12 & k);
    v4 ^= v8;
    v4 = (v4 >>> 63) | (v4 << 1);
    v1 += v5 + 2 * (v1 & k) * (v5 & k);
    v13 ^= v1;
    v13 = (v13 >>> 32) | (v13 << 32);
    v9 += v13 + 2 * (v9 & k) * (v13 & k);
    v5 ^= v9;
    v5 = (v5 >>> 24) | (v5 << 40);
    v1 += v5 + 2 * (v1 & k) * (v5 & k);
    v13 ^= v1;
    v13 = (v13 >>> 16) | (v13 << 48);
    v9 += v13 + 2 * (v9 & k) * (v13 & k);
    v5 ^= v9;
    v5 = (v5 >>> 63) | (v5 << 1);
    v2 += v6 + 2 * (v2 & k) * (v6 & k);
    v14 ^= v2;
    v14 = (v14 >>> 32) | (v14 << 32);
    v10 += v14 + 2 * (v10 & k) * (v14 & k);
    v6 ^= v10;
    v6 = (v6 >>> 24) | (v6 << 40);
    v2 += v6 + 2 * (v2 & k) * (v6 & k);
    v14 ^= v2;
    v14 = (v14 >>> 16) | (v14 << 48);
    v10 += v14 + 2 * (v10 & k) * (v14 & k);
    v6 ^= v10;
    v6 = (v6 >>> 63) | (v6 << 1);
    v3 += v7 + 2 * (v3 & k) * (v7 & k);
    v15 ^= v3;
    v15 = (v15 >>> 32) | (v15 << 32);
    v11 += v15 + 2 * (v11 & k) * (v15 & k);
    v7 ^= v11;
    v7 = (v7 >>> 24) | (v7 << 40);
    v3 += v7 + 2 * (v3 & k) * (v7 & k);
    v15 ^= v3;
    v15 = (v15 >>> 16) | (v15 << 48);
    v11 += v15 + 2 * (v11 & k) * (v15 & k);
    v7 ^= v11;
    v7 = (v7 >>> 63) | (v7 << 1);
    v0 += v5 + 2 * (v0 & k) * (v5 & k);
    v15 ^= v0;
    v15 = (v15 >>> 32) | (v15 << 32);
    v10 += v15 + 2 * (v10 & k) * (v15 & k);
    v5 ^= v10;
    v5 = (v5 >>> 24) | (v5 << 40);
    v0 += v5 + 2 * (v0 & k) * (v5 & k);
    v15 ^= v0;
    v15 = (v15 >>> 16) | (v15 << 48);
    v10 += v15 + 2 * (v10 & k) * (v15 & k);
    v5 ^= v10;
    v5 = (v5 >>> 63) | (v5 << 1);
    v1 += v6 + 2 * (v1 & k) * (v6 & k);
    v12 ^= v1;
    v12 = (v12 >>> 32) | (v12 << 32);
    v11 += v12 + 2 * (v11 & k) * (v12 & k);
    v6 ^= v11;
    v6 = (v6 >>> 24) | (v6 << 40);
    v1 += v6 + 2 * (v1 & k) * (v6 & k);
    v12 ^= v1;
    v12 = (v12 >>> 16) | (v12 << 48);
    v11 += v12 + 2 * (v11 & k) * (v12 & k);
    v6 ^= v11;
    v6 = (v6 >>> 63) | (v6 << 1);
    v2 += v7 + 2 * (v2 & k) * (v7 & k);
    v13 ^= v2;
    v13 = (v13 >>> 32) | (v13 << 32);
    v8 += v13 + 2 * (v8 & k) * (v13 & k);
    v7 ^= v8;
    v7 = (v7 >>> 24) | (v7 << 40);
    v2 += v7 + 2 * (v2 & k) * (v7 & k);
    v13 ^= v2;
    v13 = (v13 >>> 16) | (v13 << 48);
    v8 += v13 + 2 * (v8 & k) * (v13 & k);
    v7 ^= v8;
    v7 = (v7 >>> 63) | (v7 << 1);
    v3 += v4 + 2 * (v3 & k) * (v4 & k);
    v14 ^= v3;
    v14 = (v14 >>> 32) | (v14 << 32);
    v9 += v14 + 2 * (v9 & k) * (v14 & k);
    v4 ^= v9;
    v4 = (v4 >>> 24) | (v4 << 40);
    v3 += v4 + 2 * (v3 & k) * (v4 & k);
    v14 ^= v3;
    v14 = (v14 >>> 16) | (v14 << 48);
    v9 += v14 + 2 * (v9 & k) * (v14 & k);
    v4 ^= v9;
    v4 = (v4 >>> 63) | (v4 << 1);

    r[o] = v0;
    r[o + 1] = v1;
    r[p1] = v2;
    r[p1 + 1] = v3;
    r[p2] = v4;
    r[p2 + 1] = v5;
    r[p3] = v6;
    r[p3 + 1] = v7;
    r[p4] = v8;
    r[p4 + 1] = v9;
    r[p5] = v10;
    r[p5 + 1] = v11;
    r[p6] = v12;
    r[p6 + 1] = v13;
    r[p7] = v14;
    r[p7 + 1] = v15;
  }
}
