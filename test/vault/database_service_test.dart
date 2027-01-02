import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/database_service.dart';
import 'package:passnest/application/vault_controller.dart';
import 'package:passnest/application/vault_session.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/data/vault_storage.dart';
import 'package:passnest/kdbx/kdbx_file.dart';
import 'package:passnest/kdbx/key_file.dart';

import '../helpers/test_support.dart';

void main() {
  late TestHarness harness;
  late DatabaseService databases;
  late VaultController vault;

  setUp(() async {
    harness = await TestHarness.create();
    databases = DatabaseService(
      session: harness.session,
      home: harness.storage,
      preferences: harness.preferences,
      newKdf: () async => KdbxKdf.argon2id(memoryKib: 1024, iterations: 1),
    );
    vault = VaultController(session: harness.session);
    await databases.start();
  });

  tearDown(() async {
    vault.dispose();
    await harness.dispose();
  });

  test('a new vault is a .kdbx file that opens again', () async {
    final session = harness.session;
    expect(session.state, VaultState.needsSetup);
    await databases.create(passphrase: testPassphrase);
    expect(session.isKdbx, isTrue);
    expect(session.storage.fileName, VaultStorage.newVaultName);
    await vault.addRecord(sampleLogin());

    session.lock();
    await databases.start();
    expect(session.state, VaultState.locked);
    await expectLater(
        session.unlock('wrong'), throwsA(isA<InvalidPassphraseException>()));
    await session.unlock(testPassphrase);
    expect(vault.records.single.title, 'GitHub');
  });

  test('an older vault becomes a .kdbx file with everything in it', () async {
    final session = harness.session;
    await harness.storage.writeBytes(Uint8List(0));
    await harness.storage.deleteVault();
    await session.selectStorage(harness.storage);
    await session.createVault(testPassphrase);
    final category = await vault.addCategory('Work');
    await vault.addRecord(sampleLogin(categoryId: category.id));
    session.lock();
    await databases.start();
    await session.unlock(testPassphrase);
    expect(session.isKdbx, isFalse);

    await expectLater(
        databases.convert('wrong'), throwsA(isA<InvalidPassphraseException>()));
    await databases.convert(testPassphrase);
    expect(session.isKdbx, isTrue);
    session.lock();
    await databases.start();
    await session.unlock(testPassphrase);
    expect(session.isKdbx, isTrue);
    expect(
        vault.records.single.valueOf('password'), 'Tr0ub4dor&3-unique-value');
    expect(
        vault.document.categoryName(vault.records.single.categoryId), 'Work');
    final old = File('${harness.directory.path}/${VaultStorage.convertedName}');
    expect(old.existsSync(), isTrue);
    expect(harness.storage.vaultFile.existsSync(), isFalse);
  });

  test('a key file is needed once it is set, and can be removed', () async {
    final session = harness.session;
    final key = KeyFile.keyOf(KeyFile.create());
    await databases.create(passphrase: testPassphrase, keyFileKey: key);
    session.lock();
    await expectLater(session.unlock(testPassphrase),
        throwsA(isA<InvalidPassphraseException>()));
    await session.unlock(testPassphrase, keyFileKey: key);
    await session.changeKdbxKey(
      currentPassphrase: testPassphrase,
      newPassphrase: '$testPassphrase new',
      keyFileKey: null,
      cipher: KdbxCipher.chaCha20,
    );
    session.lock();
    await session.unlock('$testPassphrase new');
    expect(session.kdbxSettings!.cipher, KdbxCipher.chaCha20);
  });

  test('changes that another app made to the file are merged', () async {
    final session = harness.session;
    final outside = await Directory.systemTemp.createTemp('passnest_outside_');
    addTearDown(() => outside.delete(recursive: true));
    final path = '${outside.path}${Platform.pathSeparator}Shared.kdbx';
    await databases.create(passphrase: testPassphrase, path: path);
    expect(databases.isPrivate, isFalse);
    await vault.addRecord(sampleLogin(title: 'Ours'));

    final other = await TestHarness.create();
    addTearDown(other.dispose);
    final otherVault = VaultController(session: other.session);
    addTearDown(otherVault.dispose);
    await other.session
        .selectStorage(VaultStorage.at(path, home: other.storage));
    await other.session.unlock(testPassphrase);
    await otherVault.addRecord(sampleLogin(title: 'Theirs'));

    await vault.addRecord(sampleLogin(title: 'Ours too'));
    expect(vault.records.map((r) => r.title),
        unorderedEquals(<String>['Ours', 'Theirs', 'Ours too']));
    await other.session.mergeFromFile();
    expect(otherVault.records, hasLength(3));

    // Taking it off the list leaves the file alone.
    await databases.removeCurrent();
    expect(File(path).existsSync(), isTrue);
    expect(databases.known, isEmpty);
    expect(session.state, VaultState.needsSetup);
  });

  test('a file without a path is copied into the private folder', () async {
    await databases.create(passphrase: testPassphrase);
    await vault.addRecord(sampleLogin());
    final bytes = await harness.session.exportKdbx();
    await databases.openFile(name: 'From phone.kdbx', bytes: bytes);
    expect(databases.current.name, 'From phone');
    expect(databases.isPrivate, isTrue);
    await harness.session.unlock(testPassphrase);
    expect(vault.records, hasLength(1));
    expect(databases.known, hasLength(2));
    await expectLater(databases.openFile(name: 'x.kdbx', bytes: Uint8List(100)),
        throwsA(isA<ValidationException>()));
  });

  test('deleted items go to the recycle bin, and edits into the history',
      () async {
    await databases.create(passphrase: testPassphrase);
    final record = sampleLogin();
    await vault.addRecord(record);
    await vault.updateRecord(
        vault.records.single.withFieldValue('password', 'changed'));
    await vault
        .updateRecord(vault.records.single.withFieldValue('password', 'again'));
    final current = vault.records.single;
    expect(current.history.map((r) => r.valueOf('password')),
        <String>['Tr0ub4dor&3-unique-value', 'changed']);
    await vault.restoreVersion(current.id, current.history.first);
    expect(
        vault.records.single.valueOf('password'), 'Tr0ub4dor&3-unique-value');
    expect(vault.records.single.history, hasLength(3));

    await vault.deleteRecord(current.id);
    expect(vault.records, isEmpty);
    harness.session.lock();
    await harness.session.unlock(testPassphrase);
    expect(vault.trash, hasLength(1));
    await vault.restoreRecord(vault.trash.single.id);
    expect(vault.records, hasLength(1));
    await vault.deleteRecord(vault.records.single.id);
    await vault.purgeTrash();
    harness.session.lock();
    await harness.session.unlock(testPassphrase);
    expect(vault.trash, isEmpty);
    expect(vault.document.deleted, hasLength(1));
  });
}
