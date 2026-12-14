import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/vault_controller.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/domain/vault/vault_query.dart';

import '../helpers/test_support.dart';

void main() {
  late TestHarness harness;
  late VaultController controller;

  setUp(() async {
    harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    controller = VaultController(session: harness.session);
  });

  tearDown(() async {
    controller.dispose();
    await harness.dispose();
  });

  test('creates, reads, updates and deletes a record', () async {
    final record = sampleLogin(title: 'Created');
    await controller.addRecord(record);
    expect(controller.records.length, 1);
    expect(controller.recordById(record.id)?.title, 'Created');

    await controller.updateRecord(
      record.copyWith(title: 'Renamed', favorite: true),
    );
    expect(controller.recordById(record.id)?.title, 'Renamed');
    expect(controller.recordById(record.id)?.favorite, isTrue);

    await controller.deleteRecord(record.id);
    expect(controller.records, isEmpty);
    await expectLater(
      controller.deleteRecord(record.id),
      throwsA(isA<ValidationException>()),
    );
  });

  test('toggles favorites', () async {
    final record = sampleLogin();
    await controller.addRecord(record);
    await controller.toggleFavorite(record.id);
    expect(controller.recordById(record.id)?.favorite, isTrue);
    await controller.toggleFavorite(record.id);
    expect(controller.recordById(record.id)?.favorite, isFalse);
  });

  test('manages categories without deleting records', () async {
    final work = await controller.addCategory('Work');
    expect(controller.document.categories.length, 1);
    await expectLater(
      controller.addCategory('  work  '),
      throwsA(isA<ValidationException>()),
    );
    await expectLater(
      controller.addCategory('   '),
      throwsA(isA<ValidationException>()),
    );

    final record = sampleLogin();
    await controller.addRecord(record);
    await controller.assignCategory(record.id, work.id);
    expect(controller.countForCategory(work.id), 1);

    await controller.renameCategory(work.id, 'Job');
    expect(controller.document.categoryName(work.id), 'Job');

    await controller.deleteCategory(work.id);
    expect(controller.document.categories, isEmpty);
    expect(controller.records.length, 1);
    expect(controller.records.first.categoryId, isNull);
  });

  test('finds duplicates only when title and identifier match', () async {
    final first = sampleLogin(username: 'same@example.com');
    final second = sampleLogin(
      username: 'same@example.com',
      password: 'a different secret',
    );
    final third = sampleLogin(username: 'different@example.com');
    await controller.addRecord(first);
    await controller.addRecord(second);
    await controller.addRecord(third);

    final duplicates = controller.duplicatesOf(first);
    expect(duplicates.length, 1);
    expect(duplicates.first.id, second.id);
  });

  test('search never returns a record from its secret value', () async {
    final record = sampleLogin(password: 'OnlyVisibleInTheVault42');
    await controller.addRecord(record);
    expect(
      controller
          .applyQuery(const VaultQuery(search: 'OnlyVisibleInTheVault42')),
      isEmpty,
    );
    expect(
      controller.applyQuery(const VaultQuery(search: 'github')).length,
      1,
    );
  });

  test('persisted changes survive a lock and unlock', () async {
    final record = sampleLogin(title: 'Persisted');
    await controller.addRecord(record);
    harness.session.lock();
    await harness.session.unlock(testPassphrase);
    expect(harness.session.requireDocument().records.single.title, 'Persisted');
  });

  test('stats reflect the vault contents', () async {
    await controller.addRecord(sampleLogin(title: 'A'));
    await controller.addRecord(
      VaultRecord.create(type: RecordType.secureNote, title: 'Note'),
    );
    final stats = controller.stats;
    expect(stats.total, 2);
    expect(stats.countOf(RecordType.secureNote), 1);
  });

  test('mutation fails cleanly when the vault is locked', () async {
    harness.session.lock();
    await expectLater(
      controller.addRecord(sampleLogin()),
      throwsA(isA<VaultLockedException>()),
    );
  });
}
