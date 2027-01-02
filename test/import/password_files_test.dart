import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/database_service.dart';
import 'package:passnest/application/vault_controller.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/data/vault_storage.dart';
import 'package:passnest/domain/vault/site_name.dart';
import 'package:passnest/domain/vault/vault_query.dart';
import 'package:passnest/import/file_reader.dart';
import 'package:passnest/kdbx/kdbx_file.dart';

import '../helpers/test_support.dart';

Uint8List _json(Object value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

/// A zip file with one packed entry.
Uint8List _zip(String name, Uint8List content) {
  final packed = ZLibEncoder(raw: true).convert(content);
  final title = utf8.encode(name);
  final out = BytesBuilder();
  void number(int value, int length) =>
      out.add(List<int>.generate(length, (i) => (value >> (8 * i)) & 0xff));
  number(0x04034b50, 4);
  number(20, 2);
  number(0, 2);
  number(8, 2);
  number(0, 8);
  number(packed.length, 4);
  number(content.length, 4);
  number(title.length, 2);
  number(0, 2);
  out
    ..add(title)
    ..add(packed);
  final directory = out.length;
  number(0x02014b50, 4);
  number(20, 2);
  number(20, 2);
  number(0, 2);
  number(8, 2);
  number(0, 8);
  number(packed.length, 4);
  number(content.length, 4);
  number(title.length, 2);
  number(0, 12);
  number(0, 4);
  out.add(title);
  final size = out.length - directory;
  number(0x06054b50, 4);
  number(0, 4);
  number(1, 2);
  number(1, 2);
  number(size, 4);
  number(directory, 4);
  number(0, 2);
  return out.takeBytes();
}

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

  test('a .passnest file opens again and converts both ways', () async {
    final session = harness.session;
    await databases.create(passphrase: testPassphrase, ownFormat: true);
    expect(session.isKdbx, isFalse);
    expect(session.storage.fileName, endsWith(VaultStorage.ownEnding));
    expect(session.storage.isLegacy, isFalse);
    final work = await vault.addCategory('Work');
    await vault.addRecord(sampleLogin(categoryId: work.id));

    session.lock();
    await databases.start();
    await session.unlock(testPassphrase);
    expect(vault.records.single.title, 'GitHub');

    final kdbx = await session.exportCopy(
        ownFormat: false,
        passphrase: testPassphrase,
        kdf: KdbxKdf.argon2id(memoryKib: 1024, iterations: 1));
    expect(FileReader.kindOf('a.kdbx', kdbx), PasswordFileKind.kdbx);
    final own =
        await session.exportCopy(ownFormat: true, passphrase: testPassphrase);
    expect(FileReader.kindOf('a.passnest', own), PasswordFileKind.passnest);
    for (final bytes in <Uint8List>[kdbx, own]) {
      final read = await session.readDatabase(bytes, testPassphrase);
      expect(
          read.records.single.valueOf('password'), 'Tr0ub4dor&3-unique-value');
      expect(read.categoryName(read.records.single.categoryId), 'Work');
      await expectLater(session.readDatabase(bytes, 'not the passphrase'),
          throwsA(isA<InvalidPassphraseException>()));
    }

    await databases.openFile(name: 'copy.passnest', bytes: own);
    await session.unlock(testPassphrase);
    expect(vault.records.single.title, 'GitHub');
  });

  test('imports the exports of other apps, each item once', () async {
    await databases.create(passphrase: testPassphrase);
    final bitwarden = _json(<String, Object?>{
      'encrypted': false,
      'folders': [
        {'id': 'f', 'name': 'Mail'}
      ],
      'items': [
        {
          'type': 1,
          'name': 'Example',
          'folderId': 'f',
          'login': {
            'username': 'ann',
            'password': 'pw-1',
            'totp': 'JBSWY3DPEHPK3PXP',
            'uris': [
              {'uri': 'https://mail.example.co.uk/in'}
            ]
          }
        },
        {'type': 2, 'name': 'Note', 'notes': 'remember'}
      ],
    });
    final kind = FileReader.kindOf('x.json', bitwarden);
    expect(kind, PasswordFileKind.bitwarden);
    final document = FileReader.read(kind, bitwarden);
    expect(await vault.addFrom(document), 2);
    expect(await vault.addFrom(document), 0);
    final login = vault.records.firstWhere((r) => r.title == 'Example');
    expect(login.valueOf('password'), 'pw-1');
    expect(vault.document.categoryName(login.categoryId), 'Mail');
    expect(login.fields.any((f) => f.value.startsWith('otpauth://')), isTrue);
    expect(siteName(login), 'example.co.uk');

    final pux = _zip(
        'export.data',
        _json(<String, Object?>{
          'accounts': [
            {
              'vaults': [
                {
                  'attrs': {'name': 'Private'},
                  'items': [
                    {
                      'categoryUuid': '001',
                      'overview': {'title': 'Shop', 'url': 'shop.test'},
                      'details': {
                        'loginFields': [
                          {'designation': 'username', 'value': 'bo'},
                          {'designation': 'password', 'value': 'pw-2'}
                        ]
                      }
                    }
                  ]
                }
              ]
            }
          ]
        }));
    final onePassword = FileReader.kindOf('a.1pux', pux);
    expect(onePassword, PasswordFileKind.onePassword);
    expect(FileReader.read(onePassword, pux).records.single.valueOf('password'),
        'pw-2');

    final xml = Uint8List.fromList(utf8.encode(
        '<?xml version="1.0"?><KeePassFile><Meta/><Root><Group><UUID>AAAAAAAAAAAAAAAAAAAAAA==</UUID>'
        '<Name>Root</Name><Entry><UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID>'
        '<String><Key>Title</Key><Value>Old</Value></String>'
        '<String><Key>Password</Key><Value>pw-3</Value></String>'
        '</Entry></Group></Root></KeePassFile>'));
    expect(FileReader.kindOf('a.xml', xml), PasswordFileKind.keepassXml);
    expect(
        FileReader.read(PasswordFileKind.keepassXml, xml)
            .records
            .single
            .valueOf('password'),
        'pw-3');

    final enpass = _json(<String, Object?>{
      'items': [
        {
          'title': 'Bank',
          'fields': [
            {'type': 'password', 'value': 'pw-4', 'label': 'Password'}
          ]
        }
      ]
    });
    expect(FileReader.kindOf('a.json', enpass), PasswordFileKind.enpass);
    expect(() => FileReader.kindOf('a.txt', Uint8List.fromList([1, 2, 3])),
        throwsA(isA<ValidationException>()));
  });

  test('a group shows its subgroups, and search stays inside it', () async {
    await databases.create(passphrase: testPassphrase);
    final work = await vault.addCategory('Work');
    final mail = await vault.addCategory('Mail', parentId: work.id);
    await vault.addRecord(sampleLogin(categoryId: mail.id));
    await vault.addRecord(sampleLogin(title: 'Home'));
    final inWork = vault.applyQuery(VaultQuery(categoryId: work.id));
    expect(inWork.single.title, 'GitHub');
    expect(vault.applyQuery(VaultQuery(categoryId: work.id, search: 'home')),
        isEmpty);
  });
}
