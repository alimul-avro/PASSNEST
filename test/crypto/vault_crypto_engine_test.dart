import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/crypto/aead_cipher.dart';
import 'package:passnest/crypto/vault_crypto_engine.dart';
import 'package:passnest/data/encrypted_vault_file.dart';

import '../helpers/test_support.dart';

void main() {
  final engine = PassNestCryptoEngine();
  const cipher = AeadCipher();

  group('Argon2id key derivation', () {
    test('is deterministic for the same passphrase and salt', () async {
      final params = lowCostParameters();
      final first = await engine.deriveKeyEncryptionKey(
        passphrase: 'a long and memorable passphrase',
        parameters: params,
      );
      final second = await engine.deriveKeyEncryptionKey(
        passphrase: 'a long and memorable passphrase',
        parameters: params,
      );
      expect(first.length, 32);
      expect(first, equals(second));
      expect(first.any((byte) => byte != 0), isTrue);
    });

    test('changes when the salt changes', () async {
      final saltA = Uint8List.fromList(lowCostParameters().salt);
      final saltB = Uint8List.fromList(saltA);
      saltB[0] = saltB[0] ^ 0xFF;
      final a = await engine.deriveKeyEncryptionKey(
        passphrase: 'same passphrase',
        parameters: lowCostParameters(salt: saltA),
      );
      final b = await engine.deriveKeyEncryptionKey(
        passphrase: 'same passphrase',
        parameters: lowCostParameters(salt: saltB),
      );
      expect(a, isNot(equals(b)));
    });

    test('rejects an empty passphrase', () async {
      expect(
        () => engine.deriveKeyEncryptionKey(
          passphrase: '',
          parameters: lowCostParameters(),
        ),
        throwsA(isA<InvalidPassphraseException>()),
      );
    });
  });

  group('data key wrapping', () {
    test('round trips and rejects the wrong KEK', () async {
      final params = lowCostParameters();
      final kek = await engine.deriveKeyEncryptionKey(
        passphrase: 'wrap me',
        parameters: params,
      );
      final aad = EncryptedVaultFile.keyWrapAssociatedDataFor(params);
      final dataKey = engine.generateDataKey();
      final wrapped = await engine.wrapDataKey(
        keyEncryptionKey: kek,
        dataKey: dataKey,
        associatedData: aad,
      );

      final unwrapped = await engine.unwrapDataKey(
        keyEncryptionKey: kek,
        wrappedKey: wrapped,
        associatedData: aad,
      );
      expect(unwrapped, equals(dataKey));

      final wrongKek = await engine.deriveKeyEncryptionKey(
        passphrase: 'wrap me wrong',
        parameters: params,
      );
      expect(
        () => engine.unwrapDataKey(
          keyEncryptionKey: wrongKek,
          wrappedKey: wrapped,
          associatedData: aad,
        ),
        throwsA(isA<InvalidPassphraseException>()),
      );
    });

    test('rejects associated data that does not match', () async {
      final params = lowCostParameters();
      final kek = await engine.deriveKeyEncryptionKey(
        passphrase: 'aad binding',
        parameters: params,
      );
      final dataKey = engine.generateDataKey();
      final wrapped = await engine.wrapDataKey(
        keyEncryptionKey: kek,
        dataKey: dataKey,
        associatedData: EncryptedVaultFile.keyWrapAssociatedDataFor(params),
      );
      final tamperedParams = lowCostParameters(iterations: 2);
      expect(
        () => engine.unwrapDataKey(
          keyEncryptionKey: kek,
          wrappedKey: wrapped,
          associatedData:
              EncryptedVaultFile.keyWrapAssociatedDataFor(tamperedParams),
        ),
        throwsA(isA<InvalidPassphraseException>()),
      );
    });
  });

  group('payload encryption', () {
    test('round trips', () async {
      final dataKey = engine.generateDataKey();
      final aad = Uint8List.fromList(utf8.encode('header'));
      final plaintext = Uint8List.fromList(utf8.encode('{"secret":"value"}'));
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: plaintext,
        associatedData: aad,
      );
      expect(payload.ciphertext, isNot(equals(plaintext)));
      final decrypted = await engine.decryptPayload(
        dataKey: dataKey,
        payload: payload,
        associatedData: aad,
      );
      expect(utf8.decode(decrypted), '{"secret":"value"}');
    });

    test('detects a modified ciphertext', () async {
      final dataKey = engine.generateDataKey();
      final aad = Uint8List.fromList(utf8.encode('header'));
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(utf8.encode('payload')),
        associatedData: aad,
      );
      final tampered = Uint8List.fromList(payload.ciphertext);
      tampered[0] = tampered[0] ^ 0x01;
      expect(
        () => engine.decryptPayload(
          dataKey: dataKey,
          payload: EncryptedPayload(
            ciphertext: tampered,
            nonce: payload.nonce,
            tag: payload.tag,
          ),
          associatedData: aad,
        ),
        throwsA(isA<AuthenticationFailedException>()),
      );
    });

    test('detects a modified authentication tag', () async {
      final dataKey = engine.generateDataKey();
      final aad = Uint8List.fromList(utf8.encode('header'));
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(utf8.encode('payload')),
        associatedData: aad,
      );
      final tamperedTag = Uint8List.fromList(payload.tag);
      tamperedTag[3] = tamperedTag[3] ^ 0xFF;
      expect(
        () => engine.decryptPayload(
          dataKey: dataKey,
          payload: EncryptedPayload(
            ciphertext: payload.ciphertext,
            nonce: payload.nonce,
            tag: tamperedTag,
          ),
          associatedData: aad,
        ),
        throwsA(isA<AuthenticationFailedException>()),
      );
    });

    test('detects different associated data (header tampering)', () async {
      final dataKey = engine.generateDataKey();
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(utf8.encode('payload')),
        associatedData: Uint8List.fromList(utf8.encode('{"v":1}')),
      );
      expect(
        () => engine.decryptPayload(
          dataKey: dataKey,
          payload: payload,
          associatedData: Uint8List.fromList(utf8.encode('{"v":2}')),
        ),
        throwsA(isA<AuthenticationFailedException>()),
      );
    });

    test('rejects an invalid nonce length', () async {
      final dataKey = engine.generateDataKey();
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(<int>[1, 2, 3]),
        associatedData: Uint8List.fromList(<int>[4]),
      );
      expect(
        () => engine.decryptPayload(
          dataKey: dataKey,
          payload: EncryptedPayload(
            ciphertext: payload.ciphertext,
            nonce: Uint8List(4),
            tag: payload.tag,
          ),
          associatedData: Uint8List.fromList(<int>[4]),
        ),
        throwsA(isA<AuthenticationFailedException>()),
      );
    });

    test('rejects an invalid tag length', () async {
      final dataKey = engine.generateDataKey();
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(<int>[1, 2, 3]),
        associatedData: Uint8List.fromList(<int>[4]),
      );
      expect(
        () => engine.decryptPayload(
          dataKey: dataKey,
          payload: EncryptedPayload(
            ciphertext: payload.ciphertext,
            nonce: payload.nonce,
            tag: Uint8List(2),
          ),
          associatedData: Uint8List.fromList(<int>[4]),
        ),
        throwsA(isA<AuthenticationFailedException>()),
      );
    });

    test('never reuses a nonce for two encryptions', () async {
      final dataKey = engine.generateDataKey();
      final aad = Uint8List.fromList(<int>[0]);
      final first = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(<int>[1]),
        associatedData: aad,
      );
      final second = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(<int>[1]),
        associatedData: aad,
      );
      expect(first.nonce, isNot(equals(second.nonce)));
      expect(first.nonce.length, 12);
      expect(first.tag.length, 16);
    });

    test('rejects keys of the wrong size', () async {
      expect(
        () => cipher.encrypt(
          key: Uint8List(16),
          plaintext: Uint8List(1),
          associatedData: Uint8List(0),
        ),
        throwsA(isA<InternalException>()),
      );
    });
  });

  group('vault envelope', () {
    test('round trips through JSON bytes', () async {
      final params = lowCostParameters();
      final kek = await engine.deriveKeyEncryptionKey(
        passphrase: 'envelope',
        parameters: params,
      );
      final dataKey = engine.generateDataKey();
      final wrapped = await engine.wrapDataKey(
        keyEncryptionKey: kek,
        dataKey: dataKey,
        associatedData: EncryptedVaultFile.keyWrapAssociatedDataFor(params),
      );
      final payload = await engine.encryptPayload(
        dataKey: dataKey,
        plaintext: Uint8List.fromList(utf8.encode('{"schemaVersion":1}')),
        associatedData: EncryptedVaultFile.payloadAssociatedDataFor(
          kdf: params,
          schemaVersion: 1,
          writeCounter: 0,
        ),
      );
      final file = EncryptedVaultFile(
        schemaVersion: 1,
        writeCounter: 0,
        kdf: params,
        wrappedKey: wrapped,
        payload: payload,
      );
      final parsed = EncryptedVaultFile.parse(file.toBytes());
      expect(parsed.schemaVersion, 1);
      expect(parsed.writeCounter, 0);
      expect(parsed.kdf.memoryKib, params.memoryKib);
      expect(parsed.wrappedKey.ciphertext, equals(wrapped.ciphertext));
      expect(parsed.payloadAssociatedData, equals(file.payloadAssociatedData));
    });

    test('rejects a wrong format marker', () {
      final bytes = Uint8List.fromList(utf8.encode('{"format":"other"}'));
      expect(
        () => EncryptedVaultFile.parse(bytes),
        throwsA(isA<UnsupportedFormatException>()),
      );
    });

    test('rejects an empty file', () {
      expect(
        () => EncryptedVaultFile.parse(Uint8List(0)),
        throwsA(isA<CorruptedVaultException>()),
      );
    });

    test('rejects a newer format version', () {
      final json = jsonEncode(<String, Object?>{
        'format': EncryptedVaultFile.format,
        'formatVersion': 99,
        'cryptoVersion': 1,
        'schemaVersion': 1,
        'writeCounter': 0,
      });
      expect(
        () => EncryptedVaultFile.parse(Uint8List.fromList(utf8.encode(json))),
        throwsA(isA<UnsupportedVersionException>()),
      );
    });
  });
}
