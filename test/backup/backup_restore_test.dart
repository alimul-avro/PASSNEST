import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/vault_session.dart';
import 'package:passnest/backup/backup_codec.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/domain/models/vault_document.dart';

import '../helpers/test_support.dart';

/// Exercises the real restore path: a backup created on one vault is decrypted
/// and installed as a brand-new vault with a new master passphrase.
void main() {
  test('restores a backup into a fresh device vault', () async {
    final origin = await TestHarness.create();
    final codec = BackupCodec(engine: FastKdfCryptoEngine());
    final document = VaultDocument.empty();
    document.records.add(sampleLogin(title: 'Restored GitHub'));
    final bytes = await codec.create(
      document: document,
      passphrase: 'portable backup passphrase',
      sourcePlatform: 'windows',
      appVersion: '0.2.0',
    );

    final target = await TestHarness.create();
    expect(target.session.state, VaultState.needsSetup);

    final restored = await codec.open(
      bytes: bytes,
      passphrase: 'portable backup passphrase',
    );
    const newMaster = 'the new device master passphrase';
    await target.session.createVaultFromRestore(
      masterPassphrase: newMaster,
      document: restored.document,
    );

    expect(target.session.isUnlocked, isTrue);
    expect(target.session.requireDocument().records.length, 1);
    expect(target.session.requireDocument().records.first.title,
        'Restored GitHub');

    target.session.lock();
    await target.session.unlock(newMaster);
    expect(target.session.requireDocument().records.first.title,
        'Restored GitHub');

    // The original backup passphrase is not a master passphrase.
    target.session.lock();
    await expectLater(
      target.session.unlock('portable backup passphrase'),
      throwsA(isA<InvalidPassphraseException>()),
    );

    await origin.dispose();
    await target.dispose();
  });

  test('protects an existing vault from an accidental restore', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault('existing master passphrase 1');

    final document = VaultDocument.empty();
    document.records.add(sampleLogin(title: 'Incoming'));
    await expectLater(
      harness.session.createVaultFromRestore(
        masterPassphrase: 'replacement master passphrase 2',
        document: document,
      ),
      throwsA(isA<AppException>()),
    );
    // The existing vault is untouched and still the one in memory.
    expect(harness.session.requireDocument().records, isEmpty);

    await harness.dispose();
  });

  test('an explicit replacement replaces the vault with new keys', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault('existing master passphrase 1');
    final oldNonce = harness.session.encryptedFile!.wrappedKey.nonce;

    final document = VaultDocument.empty();
    document.records.add(sampleLogin(title: 'Replacement item'));
    await harness.session.createVaultFromRestore(
      masterPassphrase: 'replacement master passphrase 2',
      document: document,
      replaceExisting: true,
    );

    expect(harness.session.requireDocument().records.single.title,
        'Replacement item');
    expect(harness.session.encryptedFile!.wrappedKey.nonce,
        isNot(equals(oldNonce)));

    harness.session.lock();
    await expectLater(
      harness.session.unlock('existing master passphrase 1'),
      throwsA(isA<InvalidPassphraseException>()),
    );
    await harness.session.unlock('replacement master passphrase 2');
    expect(harness.session.isUnlocked, isTrue);

    await harness.dispose();
  });

  test('a failed restore leaves the previous encrypted file recoverable',
      () async {
    final harness = await TestHarness.create();
    await harness.session.createVault('existing master passphrase 1');
    final before = await harness.storage.vaultFile.readAsBytes();

    final document = VaultDocument.empty();
    document.records.add(sampleLogin(title: 'Should not appear'));
    // Simulate an interruption by failing before the session writes: the
    // engine rejects an empty passphrase, so nothing is replaced.
    await expectLater(
      harness.session.createVaultFromRestore(
        masterPassphrase: '',
        document: document,
        replaceExisting: true,
      ),
      throwsA(isA<AppException>()),
    );

    final after = await harness.storage.vaultFile.readAsBytes();
    expect(after, equals(before));
    expect(harness.session.requireDocument().records, isEmpty);

    await harness.dispose();
  });

  test('restored contents are re-encrypted, not copied ciphertext', () async {
    final harness = await TestHarness.create();
    final codec = BackupCodec(engine: FastKdfCryptoEngine());
    final document = VaultDocument.empty();
    document.records
        .add(sampleLogin(title: 'Fresh keys', password: 'RestoredSecret42'));
    final backupBytes = await codec.create(
      document: document,
      passphrase: 'backup passphrase for restore',
      sourcePlatform: 'android',
      appVersion: '0.2.0',
    );

    final opened = await codec.open(
      bytes: backupBytes,
      passphrase: 'backup passphrase for restore',
    );
    await harness.session.createVaultFromRestore(
      masterPassphrase: 'device master passphrase 3',
      document: opened.document,
    );

    final vaultBytes = await harness.storage.vaultFile.readAsBytes();
    expect(BytesMatcher.containsSublist(vaultBytes, backupBytes.sublist(0, 32)),
        isFalse);
    final text = String.fromCharCodes(vaultBytes);
    expect(text, isNot(contains('RestoredSecret42')));

    await harness.dispose();
  });
}

class BytesMatcher {
  static bool containsSublist(List<int> haystack, List<int> needle) {
    if (needle.isEmpty || needle.length > haystack.length) {
      return false;
    }
    for (var i = 0; i <= haystack.length - needle.length; i++) {
      var matches = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return true;
      }
    }
    return false;
  }
}
