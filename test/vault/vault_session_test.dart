import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auth_service.dart';
import 'package:passnest/application/vault_session.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/domain/models/vault_record.dart';

import '../helpers/test_support.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() async {
    await harness.dispose();
  });

  test('starts without a vault', () {
    expect(harness.session.state, VaultState.needsSetup);
    expect(harness.session.isUnlocked, isFalse);
  });

  test('creates a vault and writes an encrypted file', () async {
    await harness.session.createVault(testPassphrase);
    expect(harness.session.state, VaultState.unlocked);
    expect(harness.session.isUnlocked, isTrue);
    expect(harness.session.requireDocument().records, isEmpty);
    expect(await harness.storage.exists(), isTrue);
    final bytes = await harness.storage.vaultFile.readAsBytes();
    final text = latin1.decode(bytes, allowInvalid: true);
    expect(text, contains('passnest.vault'));
    expect(text, isNot(contains(testPassphrase)));
  });

  test('refuses to create a second vault over an existing one', () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();
    await expectLater(
      harness.session.createVault('another long passphrase 99'),
      throwsA(isA<AppException>()),
    );
    expect(harness.session.state, VaultState.locked);
  });

  test('rejects a weak or too short passphrase', () async {
    await expectLater(
      harness.session.createVault('short'),
      throwsA(isA<ValidationException>()),
    );
    expect(harness.session.state, VaultState.needsSetup);
    expect(await harness.storage.exists(), isFalse);
  });

  test('wrong passphrase is rejected and the vault stays locked', () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();
    await expectLater(
      harness.session.unlock('this is the wrong passphrase'),
      throwsA(isA<InvalidPassphraseException>()),
    );
    expect(harness.session.state, VaultState.locked);
    expect(harness.session.documentOrNull, isNull);
    expect(harness.session.failedAttempts, 1);
  });

  test('each wrong passphrase after the third makes the wait longer', () async {
    final auth = AuthService(preferences: harness.preferences);
    final waits = <Duration>[];
    for (var i = 0; i < 9; i++) {
      await auth.recordFailure();
      final wait = auth.remainingCooldown();
      if (wait != null) {
        waits.add(wait);
      }
    }
    expect(waits, hasLength(7));
    expect(waits.first.inSeconds, inInclusiveRange(3, 5));
    expect(waits.last.inMinutes, inInclusiveRange(59, 60));
    // A new start of the app doesn't end it.
    final restarted = AuthService(preferences: harness.preferences);
    await expectLater(
        restarted.enforceThrottle(), throwsA(isA<AppException>()));
    await harness.preferences.writeLastUnlockAttemptAt(
        DateTime.now().toUtc().subtract(const Duration(minutes: 61)));
    await restarted.enforceThrottle();
    await restarted.recordSuccess();
    expect(restarted.remainingCooldown(), isNull);
  });

  test('correct passphrase restores the persisted contents', () async {
    await harness.session.createVault(testPassphrase);
    harness.session
        .requireDocument()
        .records
        .add(sampleLogin(title: 'ProtonMail'));
    await harness.session.persist();
    harness.session.lock();

    expect(harness.session.documentOrNull, isNull);
    await harness.session.unlock(testPassphrase);

    expect(harness.session.state, VaultState.unlocked);
    final records = harness.session.requireDocument().records;
    expect(records.length, 1);
    expect(records.first.title, 'ProtonMail');
    expect(records.first.primarySecret, 'Tr0ub4dor&3-unique-value');
  });

  test('locking clears the key and the decrypted document', () async {
    await harness.session.createVault(testPassphrase);
    final key = harness.session.requireDataKey();
    harness.session.lock();
    expect(key.isDestroyed, isTrue);
    expect(harness.session.documentOrNull, isNull);
    expect(() => harness.session.requireDocument(),
        throwsA(isA<VaultLockedException>()));
  });

  test('persist fails when locked', () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();
    await expectLater(
      harness.session.persist(),
      throwsA(isA<VaultLockedException>()),
    );
  });

  test('changing the master passphrase invalidates the old one', () async {
    await harness.session.createVault(testPassphrase);
    await harness.session.changeMasterPassphrase(
      currentPassphrase: testPassphrase,
      newPassphrase: 'a brand new master passphrase 77',
    );
    harness.session.lock();

    await expectLater(
      harness.session.unlock(testPassphrase),
      throwsA(isA<InvalidPassphraseException>()),
    );
    // The failed attempt above is recorded; reset the throttle state by
    // unlocking with the correct passphrase.
    await harness.session.unlock('a brand new master passphrase 77');
    expect(harness.session.isUnlocked, isTrue);
  });

  test('rejects a wrong current passphrase when changing it', () async {
    await harness.session.createVault(testPassphrase);
    await expectLater(
      harness.session.changeMasterPassphrase(
        currentPassphrase: 'not the current passphrase',
        newPassphrase: 'another valid passphrase 123',
      ),
      throwsA(isA<InvalidPassphraseException>()),
    );
    expect(harness.session.isUnlocked, isTrue);
  });

  test('device key unlock works and a stale key is rejected', () async {
    await harness.session.createVault(testPassphrase);
    final dataKey = Uint8List.fromList(harness.session.requireDataKey().bytes);
    harness.session.lock();

    await harness.session.unlockWithDeviceKey(dataKey);
    expect(harness.session.isUnlocked, isTrue);

    harness.session.lock();
    await expectLater(
      harness.session.unlockWithDeviceKey(Uint8List(32)),
      throwsA(isA<BiometricFailedException>()),
    );
    expect(harness.session.state, VaultState.locked);
  });

  test('tampering with the public header is detected', () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();

    final file = harness.storage.vaultFile;
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final kdf = json['kdf'] as Map<String, dynamic>;
    kdf['memoryKib'] = 20480; // touched KDF parameter
    await file.writeAsString(jsonEncode(json));

    await expectLater(
      harness.session.unlock(testPassphrase),
      throwsA(isA<AppException>()),
    );
    expect(harness.session.state, VaultState.locked);
  });

  test('tampering with the payload ciphertext is detected', () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();

    final file = harness.storage.vaultFile;
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final payload = json['payload'] as Map<String, dynamic>;
    final bytes = base64Decode(payload['ciphertext'] as String);
    bytes[0] = bytes[0] ^ 0x5A;
    payload['ciphertext'] = base64Encode(bytes);
    await file.writeAsString(jsonEncode(json));

    await expectLater(
      harness.session.unlock(testPassphrase),
      throwsA(isA<AuthenticationFailedException>()),
    );
  });

  test('recovers from the rotated backup copy when the primary is damaged',
      () async {
    await harness.session.createVault(testPassphrase);
    harness.session
        .requireDocument()
        .records
        .add(sampleLogin(title: 'Recovered item'));
    await harness.session.persist(); // rotates the previous file to .bak
    harness.session.lock();

    await harness.storage.vaultFile.writeAsBytes(<int>[0, 1, 2, 3]);
    expect(await harness.storage.backupFile.exists(), isTrue);

    await harness.session.unlock(testPassphrase);
    expect(harness.session.isUnlocked, isTrue);
    expect(harness.session.recoveredFromBackup, isTrue);
    // The intact copy is promoted back to the primary file.
    final promoted = await harness.storage.vaultFile.readAsBytes();
    expect(promoted.length, greaterThan(10));
  });

  test('reports damage when neither the primary nor the copy is readable',
      () async {
    await harness.session.createVault(testPassphrase);
    harness.session.lock();
    await harness.storage.vaultFile.writeAsBytes(<int>[9, 9, 9]);

    await expectLater(
      harness.session.unlock(testPassphrase),
      throwsA(isA<CorruptedVaultException>()),
    );
  });

  test('a vault left only as the rotated .bak is never treated as missing',
      () async {
    await harness.session.createVault(testPassphrase);
    harness.session
        .requireDocument()
        .records
        .add(sampleLogin(title: 'Survives interrupted write'));
    await harness.session.persist(); // rotates the previous file to .bak
    harness.session.lock();

    // Simulate a crash between the two rename steps: only `.bak` remains.
    await harness.storage.vaultFile.delete();
    expect(await harness.storage.exists(), isFalse);
    expect(await harness.storage.backupFile.exists(), isTrue);

    await harness.session.initialize();
    expect(harness.session.state, VaultState.locked);

    // Onboarding must refuse to create a second vault over the recoverable one.
    await expectLater(
      harness.session.createVault('another long passphrase 99'),
      throwsA(isA<AppException>()),
    );

    // Unlocking recovers the rotated copy and promotes it back.
    await harness.session.unlock(testPassphrase);
    expect(harness.session.isUnlocked, isTrue);
    expect(harness.session.recoveredFromBackup, isTrue);
    expect(await harness.storage.exists(), isTrue);
  });

  test('deleting the vault returns the app to setup', () async {
    await harness.session.createVault(testPassphrase);
    await harness.session.deleteVault();
    expect(harness.session.state, VaultState.needsSetup);
    expect(await harness.storage.exists(), isFalse);
  });

  test('each write uses a new nonce and increments the write counter',
      () async {
    await harness.session.createVault(testPassphrase);
    final first = harness.session.encryptedFile!;
    harness.session
        .requireDocument()
        .records
        .add(sampleLogin(title: 'Nonce check'));
    await harness.session.persist();
    final second = harness.session.encryptedFile!;
    expect(second.writeCounter, first.writeCounter + 1);
    expect(second.payload.nonce, isNot(equals(first.payload.nonce)));
    expect(second.wrappedKey.nonce, equals(first.wrappedKey.nonce));
  });

  test('storage file lives inside the application directory', () async {
    await harness.session.createVault(testPassphrase);
    expect(harness.storage.vaultFile.path, startsWith(harness.directory.path));
    expect(await File(harness.storage.vaultFile.path).exists(), isTrue);
  });

  test('a record round trips through save and unlock', () async {
    await harness.session.createVault(testPassphrase);
    final document = harness.session.requireDocument();
    final record = VaultRecord.create(type: sampleLogin().type, title: 'Wi-Fi');
    document.records.add(record);
    await harness.session.persist();
    harness.session.lock();
    await harness.session.unlock(testPassphrase);
    expect(harness.session.requireDocument().recordById(record.id)?.title,
        'Wi-Fi');
  });
}
