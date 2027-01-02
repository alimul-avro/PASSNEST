import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/security/secret_bytes.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/sync/lan_transport.dart';
import 'package:passnest/sync/sync_mailbox.dart';
import 'package:passnest/sync/vault_merge.dart';
import 'package:passnest/sync/vault_sync_data.dart';

/// A device that can be locked, unlocked and restarted.
class Side {
  Side(this.name, this.folder);

  final String name;
  final Directory folder;
  final Map<String, String> secrets = <String, String>{};
  VaultDocument document = VaultDocument.empty();
  int passphrase = 1;
  bool locked = false;
  final List<String> news = <String>[];
  final List<String> received = <String>[];
  late SyncMailbox mailbox;
  LanSession? session;

  Future<void> restart() async {
    mailbox = SyncMailbox(
      folder: folder.path,
      scope: () => name,
      readSecret: (key) async => secrets[key],
      writeSecret: (key, value) async => secrets[key] = value!,
    );
    await mailbox.load();
  }

  Future<void> unlock() async {
    await mailbox
        .unlock(SecretBytes(Uint8List(32)..fillRange(0, 32, passphrase)));
    for (final (:data, :from) in await mailbox.mail()) {
      VaultSyncData.import(VaultMerge(document), data, from,
          (title, from) => news.add('$title from $from'));
    }
    await mailbox.emptied();
    locked = false;
    await mailbox.note(VaultMerge(document));
  }

  void lock() {
    mailbox.lock();
    locked = true;
  }

  Future<void> add(String title) async {
    document.records
        .add(VaultRecord.create(type: RecordType.login).copyWith(title: title));
    await mailbox.note(VaultMerge(document));
    await session?.push();
  }

  VaultSyncData get data => VaultSyncData(
        merge: () => locked
            ? throw StateError('The vault is locked')
            : VaultMerge(document),
        name: () => name,
        isPhone: false,
        changes: const Stream<void>.empty(),
        onImported: () {},
        onItem: (title, from) => news.add('$title from $from'),
        mailbox: mailbox,
        locked: locked,
      );

  List<String> get titles =>
      <String>[for (final record in document.records) record.title]..sort();
}

int messages = 0;
final Set<Side> sides = <Side>{};

/// Waits until no device does anything for a while.
Future<void> settle() async {
  var seen = -1;
  while (seen != messages) {
    seen = messages;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    for (final side in sides) {
      await side.mailbox.settled();
    }
  }
}

Future<void> connect(Side a, Side b) async {
  a.session = a.data.session((m) async {
    messages++;
    b.received.add(utf8.decode(m));
    final to = b.session;
    Future<void>.microtask(() => to?.receive(m));
  });
  b.session = b.data.session((m) async {
    messages++;
    a.received.add(utf8.decode(m));
    final to = a.session;
    Future<void>.microtask(() => to?.receive(m));
  });
  await a.session!.start();
  await b.session!.start();
  await settle();
}

Future<void> disconnect(Side a, Side b) async {
  a.session = b.session = null;
  await settle();
}

void main() {
  late Directory folder;
  late Side pc, phone;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('passnest_mailbox');
    pc = Side('PC', folder);
    phone = Side('Phone', folder);
    sides
      ..clear()
      ..addAll(<Side>[pc, phone]);
    for (final side in <Side>[pc, phone]) {
      await side.restart();
      await side.unlock();
    }
    await pc.add('First');
    await connect(pc, phone);
    expect(phone.titles, <String>['First']);
  });
  tearDown(() async {
    await settle();
    await folder.delete(recursive: true);
  });

  test('a locked device gets changes, and shows them after the unlock',
      () async {
    await disconnect(pc, phone);
    phone.lock();
    await connect(pc, phone);
    phone.received.clear();
    await pc.add('Secret bank');
    await settle();
    expect(phone.titles, <String>['First']);
    expect(phone.received.join(), isNot(contains('Secret bank')));
    expect(phone.mailbox.hasMail, isTrue);
    expect(pc.mailbox.peers.values.single.out, isEmpty);

    // Nothing readable is in the file, and it survives a restart.
    for (final file in folder.listSync().whereType<File>()) {
      expect(latin1.decode(file.readAsBytesSync()), isNot(contains('have')));
    }
    await disconnect(pc, phone);
    await phone.restart();
    await phone.unlock();
    expect(phone.titles, <String>['First', 'Secret bank']);
    expect(phone.news.last, 'Secret bank from PC');
    expect(phone.mailbox.hasMail, isFalse);
  });

  test('a locked device passes on what it changed before', () async {
    await disconnect(pc, phone);
    await phone.add('From the phone');
    phone.lock();
    await phone.restart();
    await connect(pc, phone);
    expect(pc.titles, <String>['First', 'From the phone']);
    expect(pc.news, <String>['From the phone from Phone']);
    expect(phone.mailbox.peers.values.single.out, isEmpty);
  });

  test('it works while both are locked', () async {
    await disconnect(pc, phone);
    await phone.add('From the phone');
    await pc.add('From the PC');
    phone.lock();
    pc.lock();
    await connect(pc, phone);
    await disconnect(pc, phone);
    await phone.unlock();
    await pc.unlock();
    const all = <String>['First', 'From the PC', 'From the phone'];
    expect(phone.titles, all);
    expect(pc.titles, all);
  });

  test('after another passphrase, what was lost is sent again', () async {
    await disconnect(pc, phone);
    phone.lock();
    await connect(pc, phone);
    await pc.add('Second');
    await settle();
    await disconnect(pc, phone);
    phone.passphrase = 2;
    await phone.restart();
    await phone.unlock();
    expect(phone.titles, <String>['First']);
    await connect(pc, phone);
    expect(phone.titles, <String>['First', 'Second']);
  });

  test('a locked device refuses an item that is not sealed', () async {
    await disconnect(pc, phone);
    phone.lock();
    final session = phone.data.session((_) async {});
    await expectLater(
        session.receive(utf8.encode('{"id":"x","version":1,"title":"y"}')),
        throwsFormatException);
  });
}
