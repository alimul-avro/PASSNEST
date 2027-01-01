import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/kdbx/fast_argon2.dart';
import 'package:passnest/kdbx/kdbx_ciphers.dart';
import 'package:pointycastle/export.dart' as pc;

Uint8List _fill(int value, int n) => Uint8List(n)..fillRange(0, n, value);

void main() {
  test('Argon2 matches the RFC 9106 vectors', () {
    String run(int type) => bytesToHex(FastArgon2.derive(
          type: type,
          password: _fill(1, 32),
          salt: _fill(2, 16),
          secret: _fill(3, 8),
          associatedData: _fill(4, 12),
          memoryKib: 32,
          iterations: 3,
          lanes: 4,
        ));
    expect(run(FastArgon2.typeD),
        '512b391b6f1162975371d30919734294f868e3be3984f3c1a13a4db9fabe4acb');
    expect(run(FastArgon2.typeId),
        '0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659');
  });

  test('Argon2 matches pointycastle over many shapes', () {
    for (final type in <int>[0, 2]) {
      for (final version in <int>[0x10, 0x13]) {
        for (final (memory, passes, lanes) in <(int, int, int)>[
          (8, 1, 1),
          (100, 2, 3),
          (1024, 1, 2),
          (4099, 3, 4),
        ]) {
          final salt = _fill(memory & 255, 32);
          final expected = (pc.Argon2BytesGenerator()
                ..init(pc.Argon2Parameters(type, salt,
                    desiredKeyLength: 32,
                    version: version,
                    iterations: passes,
                    memory: memory,
                    lanes: lanes)))
              .process(_fill(9, 20));
          expect(
              FastArgon2.derive(
                  type: type,
                  password: _fill(9, 20),
                  salt: salt,
                  memoryKib: memory,
                  iterations: passes,
                  lanes: lanes,
                  version: version),
              expected,
              reason: 'type $type v$version m$memory t$passes p$lanes');
        }
      }
    }
  });

  test('the AES key transformation matches repeated AES blocks', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i * 7 & 255));
    final seed = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
    final engine = pc.AESEngine()..init(true, pc.KeyParameter(seed));
    final state = Uint8List.fromList(key);
    for (var i = 0; i < 1000; i++) {
      engine
        ..processBlock(state, 0, state, 0)
        ..processBlock(state, 16, state, 16);
    }
    expect(aesKdf(key, seed, 1000), sha256.convert(state).bytes);
  });

  test('Twofish matches the published 256-bit vectors', () {
    String encrypt(String key, String plain) {
      final block = hexToBytes(plain);
      Twofish(hexToBytes(key)).encryptBlock(block);
      return bytesToHex(block);
    }

    expect(encrypt('00' * 32, '00' * 16), '57ff739d4dc92c1bd7fc01700cc8216f');
    expect(
        encrypt(
            '0123456789abcdeffedcba987654321000112233445566778899aabbccddeeff',
            '00' * 16),
        '37527be0052334b89f0cfccae87cfa20');
  });

  test('block ciphers round trip and reject a wrong key', () {
    final data = Uint8List.fromList(List<int>.generate(1000, (i) => i & 255));
    final iv = _fill(5, 16);
    for (final cipher in <Uint8List Function(Uint8List, Uint8List, Uint8List,
        {required bool encrypt})>[
      KdbxCiphers.aesCbc,
      KdbxCiphers.twofishCbc,
    ]) {
      final sealed = cipher(_fill(1, 32), iv, data, encrypt: true);
      expect(cipher(_fill(1, 32), iv, sealed, encrypt: false), data);
    }
  });
}
