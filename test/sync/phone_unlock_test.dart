import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/core/security/secret_bytes.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/sync/lan_transport.dart';
import 'package:passnest/sync/phone_unlock.dart';
import 'package:passnest/sync/vault_merge.dart';
import 'package:passnest/sync/vault_sync_data.dart';

import '../helpers/test_support.dart';

/// One device, with what it saves and sends.
class Side {
  Side(this.name, {required bool phone}) {
    unlock = PhoneUnlock(
      isPhone: phone,
      deviceName: () => name,
      read: (key) async => saved[key],
      write: (key, value) async =>
          value == null ? saved.remove(key) : saved[key] = value,
      scope: () => '',
      onKey: (key) async => opened = key,
    );
  }

  final String name;
  final Map<String, String> saved = <String, String>{};
  late final PhoneUnlock unlock;
  Uint8List? opened;
  final List<String> sent = <String>[];
}

Uint8List keyOf(int value) => Uint8List(32)..fillRange(0, 32, value);

/// Connects both the way the transport does, and waits for what follows.
Future<void> connect(Side a, Side b) async {
  late final LanSession atA, atB;
  atA = a.unlock.session(null, (m) async {
    a.sent.add(utf8.decode(m));
    scheduleMicrotask(() => atB.receive(m));
  });
  atB = b.unlock.session(null, (m) async {
    b.sent.add(utf8.decode(m));
    scheduleMicrotask(() => atA.receive(m));
  });
  await atA.start();
  await atB.start();
  await settle();
}

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 120));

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
  late Side pc, phone;

  setUp(() async {
    pc = Side('Desk', phone: false);
    phone = Side('Pixel', phone: true);
    await pc.unlock.load();
    await phone.unlock.load();
  });
  tearDown(() {
    pc.unlock.dispose();
    phone.unlock.dispose();
  });

  Future<void> pair() async {
    await pc.unlock.refresh(SecretBytes(keyOf(7)));
    await connect(pc, phone);
    await pc.unlock.setUp();
    await settle();
    expect(phone.unlock.ask!.isSetup, isTrue);
    expect(phone.unlock.ask!.computer, 'Desk');
    await phone.unlock.allow(phone.unlock.ask!);
    await settle();
    expect(pc.unlock.phone, 'Pixel');
    expect(pc.unlock.ready, isTrue);
    expect(phone.unlock.computers.values, <String>['Desk']);
  }

  test('the phone opens the PC, and only after its owner agreed', () async {
    await pair();
    pc.unlock.locked();
    await pc.unlock.request();
    await settle();
    final ask = phone.unlock.ask!;
    expect(ask.number, pc.unlock.number);
    expect(pc.opened, isNull);
    await phone.unlock.allow(ask);
    await settle();
    expect(pc.opened, keyOf(7));
    expect(pc.unlock.problem, isNull);
    expect(phone.unlock.ask, isNull);
  });

  test('the PC saves neither the key nor what would open it', () async {
    await pair();
    final saved = pc.saved.values.join();
    final private = (jsonDecode(phone.saved.values.single) as Map).values.single
        as Map<String, dynamic>;
    expect(saved, isNot(contains(base64.encode(keyOf(7)))));
    expect(saved, isNot(contains(private['private'])));
    expect(phone.sent.join(), isNot(contains(private['private'])));
    // The phone has nothing of the key either.
    expect(phone.saved.values.join(), isNot(contains(base64.encode(keyOf(7)))));
  });

  test('an old answer opens nothing after the next unlock', () async {
    await pair();
    await pc.unlock.request();
    await settle();
    await phone.unlock.allow(phone.unlock.ask!);
    await settle();
    final old = phone.sent.last;
    expect(old, startsWith('{"unlock":"opened"'));
    pc.opened = null;
    await pc.unlock.refresh(SecretBytes(keyOf(7)));
    pc.unlock.locked();
    await pc.unlock.request();
    final session = pc.unlock.session(null, (_) async {});
    await session.receive(utf8.encode(old));
    expect(pc.opened, isNull);
    expect(pc.unlock.problem, contains('does not fit'));
  });

  test('an answer without a request is ignored', () async {
    await pair();
    await pc.unlock.request();
    await settle();
    final ask = phone.unlock.ask!;
    await pc.unlock.cancel();
    await settle();
    expect(phone.unlock.ask, isNull);
    await expectLater(
        phone.unlock.allow(ask), throwsA(isA<ValidationException>()));
    expect(pc.opened, isNull);
  });

  test('follows a changed passphrase without the phone', () async {
    await pair();
    await pc.unlock.refresh(SecretBytes(keyOf(9)));
    pc.unlock.locked();
    await pc.unlock.request();
    await settle();
    await phone.unlock.allow(phone.unlock.ask!);
    await settle();
    expect(pc.opened, keyOf(9));
  });

  test('refusing, and removing on either side', () async {
    await pair();
    await pc.unlock.request();
    await settle();
    await phone.unlock.cancel();
    await settle();
    expect(pc.unlock.number, isNull);
    expect(pc.unlock.problem, contains('did not allow'));

    await pc.unlock.remove(pc.unlock.recordId!);
    await settle();
    expect(pc.saved, isEmpty);
    expect(phone.saved, isEmpty);
    expect(phone.unlock.computers, isEmpty);

    await pair();
    await phone.unlock.remove(phone.unlock.computers.keys.single);
    await settle();
    expect(pc.unlock.ready, isFalse);
  });

  test('a phone that connects later is asked then', () async {
    await pair();
    pc.unlock
      ..locked()
      ..disconnected();
    phone.unlock.disconnected();
    await pc.unlock.request();
    await settle();
    expect(phone.unlock.ask, isNull);
    await connect(pc, phone);
    expect(phone.unlock.ask?.number, pc.unlock.number);
  });

  test('works over the network, and a locked PC tells nothing else', () async {
    await pair();
    pc.unlock
      ..locked()
      ..disconnected();
    phone.unlock.disconnected();

    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final onPhone = VaultDocument.empty()..records.add(sampleLogin());
    var locked = false;
    String? hubSaved, phoneSaved;
    LanSync open(Side side, int port, {required bool isPc}) => LanSync(
          const LanApp(
              id: 'passnesttest', name: 'PASSNEST', port: 47980, schema: 1),
          PhoneUnlockData(
            VaultSyncData(
              merge: () => isPc && locked
                  ? throw const VaultLockedException()
                  : VaultMerge(isPc ? VaultDocument.empty() : onPhone),
              name: () => side.name,
              isPhone: !isPc,
              changes: changes.stream,
              onImported: () => expect(locked, isFalse),
            ),
            side.unlock,
            locked: isPc && locked,
          ),
          (json) async => isPc ? hubSaved = json : phoneSaved = json,
          port: port,
          localOnly: true,
          searchPorts: <int>[47980],
        );
    var hub = open(pc, 47980, isPc: true);
    final client = open(phone, 47981, isPc: false);
    await hub.open(null);
    await client.open(null);
    await client.join(await hub.pairingCode());
    await until(() => hub.devices.any((d) => d.connected));
    expect(phoneSaved, isNotNull);

    hub.close();
    pc.unlock.disconnected();
    locked = true;
    await settle();
    hub = open(pc, 47980, isPc: true);
    await hub.open(hubSaved);
    await pc.unlock.request();
    await until(() => phone.unlock.ask?.number != null);
    await phone.unlock.allow(phone.unlock.ask!);
    await until(() => pc.opened != null);
    expect(pc.opened, keyOf(7));
    hub.close();
    client.close();
  });

  test('the session takes the key, and keeps the fingerprint after a wrong one',
      () async {
    final harness = await TestHarness.create();
    addTearDown(harness.dispose);
    await harness.session.createVault(testPassphrase);
    final key =
        Uint8List.fromList(harness.session.requireDataKey().bytes.toList());
    await harness.session.secureKeyStore.writeDeviceKey(key);
    harness.session.lock();
    await expectLater(
        harness.session.unlockWithDeviceKey(keyOf(1), fromPhone: true),
        throwsA(isA<ValidationException>()));
    expect(harness.session.isUnlocked, isFalse);
    expect(await harness.session.secureKeyStore.hasDeviceKey(), isTrue);
    await harness.session.unlockWithDeviceKey(key, fromPhone: true);
    expect(harness.session.isUnlocked, isTrue);
  });
}
