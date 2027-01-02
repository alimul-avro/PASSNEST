import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/utils/id_generator.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_attachment.dart';
import 'package:passnest/domain/models/vault_category.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/sync/lan_transport.dart';
import 'package:passnest/sync/vault_merge.dart';
import 'package:passnest/sync/vault_sync_data.dart';

VaultRecord login(String title, String password, DateTime at, {String? id}) {
  final record = VaultRecord.create(type: RecordType.login);
  return record.copyWith(
    id: id,
    title: title,
    updatedAt: at,
    fields: <dynamic>[
      for (final field in record.fields)
        field.key == 'password' ? field.copyWith(value: password) : field,
    ].cast(),
  );
}

String passwordOf(VaultRecord record) => record.field('password')!.value;

/// One device: a vault and its side of the network.
class Device {
  Device(this.name, int port, List<int> search, {bool phone = false}) {
    data = VaultSyncData(
      merge: () => VaultMerge(document),
      name: () => name,
      isPhone: phone,
      changes: _changes.stream,
      onImported: () {
        imports++;
        _changes.add(null);
      },
    );
    sync = LanSync(
      const LanApp(
          id: 'passnesttest', name: 'PASSNEST', port: 47990, schema: 1),
      data,
      (json) async => saved = json,
      port: port,
      localOnly: true,
      searchPorts: search,
    );
  }

  final String name;
  VaultDocument document = VaultDocument.empty();
  final StreamController<void> _changes = StreamController<void>.broadcast();
  late final VaultSyncData data;
  late final LanSync sync;
  String? saved;
  int imports = 0;

  void changed() => _changes.add(null);
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (DateTime.now().isAfter(end)) {
      fail('Nothing happened within ten seconds\n${StackTrace.current}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final day = DateTime.utc(2026, 5, 1, 12);

  group('merge', () {
    test('the newer change wins and the other one is in the history', () {
      final id = IdGenerator.newId();
      final a = VaultDocument.empty()
        ..records.add(login('Mail', 'older', day, id: id));
      final b = VaultDocument.empty()
        ..records.add(
            login('Mail', 'newer', day.add(const Duration(hours: 1)), id: id));
      VaultMerge(a).mergeAll(b);
      VaultMerge(b).mergeAll(a);
      for (final document in <VaultDocument>[a, b]) {
        expect(passwordOf(document.records.single), 'newer');
        expect(passwordOf(document.records.single.history.single), 'older');
      }
      expect(VaultMerge(a).versions(), VaultMerge(b).versions());
      expect(VaultMerge(a).mergeAll(b), 0);
    });

    test('two changes in the same second end the same on both devices', () {
      final id = IdGenerator.newId();
      final a = VaultDocument.empty()
        ..records.add(login('Mail', 'one', day, id: id));
      final b = VaultDocument.empty()
        ..records.add(login('Mail', 'two', day, id: id));
      final copyOfA = VaultDocument.empty()
        ..records.add(login('Mail', 'one', day, id: id));
      VaultMerge(a).mergeAll(b);
      VaultMerge(b).mergeAll(copyOfA);
      VaultMerge(a).mergeAll(b);
      VaultMerge(b).mergeAll(a);
      expect(passwordOf(a.records.single), passwordOf(b.records.single));
      expect(a.records.single.history, hasLength(1));
      expect(VaultMerge(a).versions(), VaultMerge(b).versions());
    });

    test('a deletion removes older items only', () {
      final id = IdGenerator.newId();
      final document = VaultDocument.empty()
        ..records.add(login('Mail', 'x', day, id: id));
      final merge = VaultMerge(document);
      expect(merge.putDeletion(id, day.subtract(const Duration(days: 1))),
          isFalse);
      expect(document.records, hasLength(1));
      expect(merge.putDeletion(id, day.add(const Duration(days: 1))), isTrue);
      expect(document.records, isEmpty);
      expect(merge.putRecord(login('Mail', 'x', day, id: id), inTrash: false),
          isFalse);
      expect(
          merge.putRecord(
              login('Mail', 'y', day.add(const Duration(days: 2)), id: id),
              inTrash: false),
          isTrue);
      expect(document.deleted, isEmpty);
    });

    test('each device keeps its own recycle bin', () {
      final id = IdGenerator.newId();
      final a = VaultDocument.empty()
        ..records.add(login('Mail', 'x', day, id: id));
      final b = VaultDocument.empty();
      VaultMerge.ensureRecycleBin(a);
      VaultMerge.ensureRecycleBin(b);
      b.trash.add(login('Mail', 'x', day.add(const Duration(hours: 1)), id: id)
          .copyWith(
              categoryId: b.recycleBinId,
              updatedAt: day.add(const Duration(hours: 1))));
      VaultMerge(a).mergeAll(b);
      expect(a.records, isEmpty);
      expect(a.trash.single.categoryId, a.recycleBinId);
      expect(
          a.categories, hasLength(VaultDocument.empty().categories.length + 1));
    });

    test('data from the network with a strange id is refused', () {
      final merge = VaultMerge(VaultDocument.empty());
      expect(() => merge.import(<String, Object?>{'id': '../x', 'gone': ''}),
          throwsFormatException);
      expect(
          () => merge.import(<String, Object?>{
                'id': IdGenerator.newId(),
                'item': login('a', 'b', day).toJson(),
              }),
          throwsFormatException);
    });
  });

  group('sync', () {
    late Device pc;
    late Device phone;

    setUp(() async {
      pc = Device('PC', 47991, <int>[47991]);
      phone = Device('Phone', 47992, <int>[47991], phone: true);
      await pc.sync.open(null);
      await phone.sync.open(null);
    });

    tearDown(() {
      pc.sync.close();
      phone.sync.close();
    });

    test('a code connects two devices and both get everything', () async {
      final folder = VaultCategory.create('Servers');
      pc.document.categories.add(folder);
      pc.document.records.add(login('On PC', 'pc', day).copyWith(
        categoryId: folder.id,
        updatedAt: day,
        attachments: <VaultAttachment>[
          VaultAttachment(name: 'key.bin', bytes: Uint8List(300000)),
        ],
      ));
      phone.document.records.add(login('On phone', 'phone', day));
      await phone.sync.join(await pc.sync.pairingCode());
      await until(() =>
          pc.document.records.length == 2 &&
          phone.document.records.length == 2);
      final copied =
          phone.document.records.firstWhere((r) => r.title == 'On PC');
      expect(copied.categoryId, folder.id);
      expect(copied.attachments.single.bytes, hasLength(300000));
      expect(phone.document.categoryById(folder.id)?.name, 'Servers');
      expect(VaultMerge(pc.document).versions(),
          VaultMerge(phone.document).versions());

      // A change, a move to the recycle bin and a deletion follow at once.
      final index =
          phone.document.records.indexWhere((r) => r.title == 'On phone');
      phone.document.records[index] =
          phone.document.records[index].copyWith(title: 'Renamed');
      phone.changed();
      await until(() => pc.document.records.any((r) => r.title == 'Renamed'));

      final binned = pc.document.records.removeAt(
          pc.document.records.indexWhere((r) => r.title == 'Renamed'));
      pc.document.trash.add(binned.copyWith(
        categoryId: VaultMerge.ensureRecycleBin(pc.document),
        updatedAt: VaultMerge.nextStamp(binned.updatedAt),
      ));
      pc.changed();
      await until(() => phone.document.trash.isNotEmpty);
      expect(phone.document.records.single.title, 'On PC');

      final gone = phone.document.trash.removeLast();
      phone.document.deleted[gone.id] = VaultMerge.nextStamp(gone.updatedAt);
      phone.changed();
      await until(() => pc.document.trash.isEmpty);
      expect(pc.document.deleted, contains(gone.id));

      // When both are quiet, they stop sending.
      final imports = pc.imports + phone.imports;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(pc.imports + phone.imports, imports);
    });

    test('the same number shows on both sides, and no means no', () async {
      await pc.sync.setFindable(true);
      LanAsk? asked;
      pc.sync.onAsk = (ask) => asked = ask;
      final place = (await phone.sync.nearby()).single;
      expect(place.name, 'PC');
      String? shown;
      final device = await phone.sync.ask(place, (ask) async {
        shown = ask.number;
        await until(() => asked != null);
        asked!.allow();
        return true;
      });
      expect(shown, matches(r'^\d{3} \d{3}$'));
      expect(asked!.number, shown);
      await until(() => device.connected);

      await phone.sync.remove(device);
      asked = null;
      await expectLater(
        phone.sync.ask(place, (ask) async {
          await until(() => asked != null);
          asked!.refuse();
          await ask.over;
          return false;
        }),
        throwsA(isA<SyncError>()),
      );
      expect(phone.sync.devices, isEmpty);
    });

    test('a device comes back after a restart, and a removed one does not',
        () async {
      final device = await phone.sync.join(await pc.sync.pairingCode());
      await until(() => device.connected);
      phone.sync.close();
      await until(() => !pc.sync.devices.single.connected);
      pc.document.records.add(login('While away', 'x', day));
      pc.changed();

      final again = Device('Phone', 47993, <int>[47991], phone: true);
      await again.sync.open(phone.saved);
      await until(() => again.document.records.isNotEmpty);
      // Without another device, the PC would stop listening and not answer.
      await pc.sync.setFindable(true);
      await pc.sync.remove(pc.sync.devices.single);
      pc.document.records.add(login('Secret', 'x', day));
      pc.changed();
      await until(() => again.sync.devices.single.rejected);
      expect(again.document.records, hasLength(1));
      again.sync.close();
    });
  });
}
