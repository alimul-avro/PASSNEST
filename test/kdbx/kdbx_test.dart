import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_attachment.dart';
import 'package:passnest/domain/models/vault_category.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/kdbx/kdbx_ciphers.dart';
import 'package:passnest/kdbx/kdbx_codec.dart';
import 'package:passnest/kdbx/kdbx_database.dart';
import 'package:passnest/kdbx/kdbx_file.dart';
import 'package:passnest/kdbx/key_file.dart';

import '../helpers/test_support.dart';

const String kPassword = 'correct horse 42 ä€';

VaultDocument sampleDocument() {
  final document = VaultDocument.empty()..name = 'Sample';
  final work = VaultCategory.create('Work');
  final servers = VaultCategory.create('Servers', parentId: work.id);
  final bin = VaultCategory.create('Recycle Bin');
  document.categories.addAll(<VaultCategory>[work, servers, bin]);
  document.recycleBinId = bin.id;
  final old = VaultRecord.create(type: RecordType.login, title: 'Old title');
  document.records.add(old.copyWith(
    title: 'Mail <&> "ü" 🔑',
    categoryId: servers.id,
    favorite: true,
    tags: <String>['mail', 'daily'],
    notes: 'line one\nline two\ttab',
    expiresAt: DateTime.utc(2030, 5, 6, 7, 8, 9),
    attachments: <VaultAttachment>[
      VaultAttachment(
          name: 'key.bin',
          bytes: Uint8List.fromList(List<int>.generate(300, (i) => i & 255))),
    ],
    history: <VaultRecord>[old.copyWith(categoryId: servers.id)],
    fields: <VaultField>[
      for (final field in old.fields)
        field.copyWith(
            value: <String, String>{
          'username': 'me@example.com',
          'password': 'p<ä>&ss 🔒',
          'website': 'https://example.com/?a=1&b=2',
        }[field.key]),
      const VaultField(
          key: 'otp',
          label: 'One-time code',
          value: 'otpauth://totp/x?secret=JBSWY3DPEHPK3PXP',
          kind: FieldKind.otp,
          sensitive: true),
      const VaultField(
          key: 'custom:PIN',
          label: 'PIN',
          value: '1234',
          kind: FieldKind.secret,
          sensitive: true,
          isCustom: true),
      const VaultField(
          key: 'custom:Plan',
          label: 'Plan',
          value: 'Family',
          kind: FieldKind.text,
          isCustom: true),
    ],
  ));
  for (final type in RecordType.values) {
    final record = VaultRecord.create(type: type, title: 'A ${type.name}');
    document.records.add(record.copyWith(
      notes: 'note of ${type.name}',
      fields: <VaultField>[
        for (final field in record.fields)
          field.copyWith(value: '${field.key} value'),
      ],
    ));
  }
  document.trash.add(VaultRecord.create(type: RecordType.login, title: 'Gone')
      .copyWith(categoryId: bin.id));
  document.deleted['0123456789abcdef0123456789abcdef'] =
      DateTime.utc(2026, 2, 3, 4, 5, 6);
  return document;
}

KdbxKdf get fastKdf =>
    KdbxKdf.argon2id(memoryKib: 1024, iterations: 2, lanes: 2);

/// What matters in a document, without milliseconds, which KDBX can't store.
Object comparable(VaultDocument d) {
  Object? strip(Object? v) => switch (v) {
        final Map<dynamic, dynamic> m => <String, Object?>{
            for (final e in m.entries)
              if (e.key != 'extra' && e.key != 'updatedAt' || m['id'] == null)
                if (e.key != 'extra') '${e.key}': strip(e.value),
          },
        final List<dynamic> l => l.map(strip).toList(),
        final String s => s.replaceFirstMapped(
            RegExp(r'^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)\.\d+Z$'),
            (m) => '${m[1]}Z'),
        _ => v,
      };
  final json = d.toJson()
    ..remove('updatedAt')
    ..remove('createdAt');
  // KDBX keeps items inside their groups, so the overall order can differ.
  (json['records']! as List<Map<String, Object?>>)
      .sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
  return strip(json)!;
}

void main() {
  final key = KeyFile.compositeKey(password: kPassword);

  for (final cipher in KdbxCipher.values) {
    test('a database with ${cipher.label} keeps everything', () async {
      final document = sampleDocument();
      final settings = KdbxSettings(kdf: fastKdf, cipher: cipher);
      final bytes = await KdbxDatabase.save(
          document, settings, await KdbxDatabase.transform(settings.kdf, key));
      final opened = await KdbxDatabase.open(bytes, key);
      expect(opened.settings.cipher, cipher);
      expect(comparable(opened.document), comparable(document));

      // And again, now with what was read from the file.
      final again = await KdbxDatabase.open(
          await KdbxDatabase.save(
              opened.document, opened.settings, opened.transformedKey),
          key);
      expect(comparable(again.document), comparable(document));
    });
  }

  test('wrong passwords and changed files are rejected', () async {
    final settings = KdbxSettings(kdf: fastKdf);
    final bytes = await KdbxDatabase.save(sampleDocument(), settings,
        await KdbxDatabase.transform(settings.kdf, key));
    await expectLater(
        KdbxDatabase.open(bytes, KeyFile.compositeKey(password: 'wrong')),
        throwsA(isA<InvalidPassphraseException>()));
    for (final at in <int>[20, 120, bytes.length ~/ 2, bytes.length - 50]) {
      final changed = Uint8List.fromList(bytes)..[at] ^= 1;
      await expectLater(
          KdbxDatabase.open(changed, key), throwsA(isA<AppException>()),
          reason: 'byte $at');
    }
    await expectLater(
        KdbxDatabase.open(Uint8List.sublistView(bytes, 0, 400), key),
        throwsA(isA<AppException>()));
    final text = latin1.decode(bytes);
    for (final secret in <String>['Mail', 'example.com', '1234', 'Family']) {
      expect(text.contains(secret), isFalse);
    }
  });

  test('a file that asks for too much memory is refused before deriving', () {
    expect(
        () => KdbxFile.parse(KdbxFile.write(
            KdbxSettings(
                kdf: KdbxKdf.argon2id(
                    memoryKib: 3 * 1024 * 1024, iterations: 1)),
            Uint8List(32),
            KdbxCodec.encode(VaultDocument.empty()))),
        throwsA(isA<UnsupportedFormatException>()));
  });

  test('elements of other apps survive', () {
    const xml =
        '''<?xml version="1.0"?><KeePassFile><Meta><Generator>X</Generator>
<DatabaseName>N</DatabaseName><Color>#123456</Color>
<MasterKeyChanged>2020-01-02T03:04:05Z</MasterKeyChanged></Meta><Root><Group>
<UUID>AAECAwQFBgcICQoLDA0ODw==</UUID><Name>Top</Name><IconID>49</IconID>
<Entry><UUID>AQECAwQFBgcICQoLDA0ODw==</UUID><IconID>33</IconID>
<ForegroundColor>#FF0000</ForegroundColor><OverrideURL>cmd://x</OverrideURL>
<Times><UsageCount>7</UsageCount><LastModificationTime>2020-01-02T03:04:05Z</LastModificationTime></Times>
<String><Key>Title</Key><Value> spaced </Value></String>
<AutoType><Enabled>True</Enabled><Association><Window>W*</Window></Association></AutoType>
<CustomData><Item><Key>Other</Key><Value>v</Value></Item></CustomData>
</Entry></Group></Root></KeePassFile>''';
    final document = KdbxCodec.decode(KdbxPayload(
        xml: utf8.encode(xml), innerStreamId: 0, innerStreamKey: Uint8List(0)));
    expect(document.records.single.title, ' spaced ');
    expect(
        document.records.single.updatedAt, DateTime.utc(2020, 1, 2, 3, 4, 5));
    final out = utf8.decode(KdbxCodec.encode(document).xml);
    for (final part in <String>[
      '<Color>#123456</Color>',
      '<MasterKeyChanged>pVSf1Q4AAAA=</MasterKeyChanged>',
      '<LastModificationTime>pVSf1Q4AAAA=</LastModificationTime>',
      '<IconID>33</IconID>',
      '<IconID>49</IconID>',
      '<OverrideURL>cmd://x</OverrideURL>',
      '<UsageCount>7</UsageCount>',
      '<Window>W*</Window>',
      '<Key>Other</Key>',
      '<Value> spaced </Value>',
    ]) {
      expect(out, contains(part));
    }
  });

  test('key files of every kind give the right key', () {
    final raw = Uint8List.fromList(List<int>.generate(32, (i) => i));
    expect(KeyFile.keyOf(raw), raw);
    expect(KeyFile.keyOf(utf8.encode(bytesToHex(raw))), raw);
    expect(
        KeyFile.keyOf(utf8.encode(
            '<?xml version="1.0"?><KeyFile><Meta><Version>1.00</Version></Meta>'
            '<Key><Data>${base64.encode(raw)}</Data></Key></KeyFile>')),
        raw);
    expect(KeyFile.keyOf(utf8.encode('any file')),
        sha256.convert(utf8.encode('any file')).bytes);
    final made = KeyFile.create();
    expect(KeyFile.keyOf(made), hasLength(32));
    expect(KeyFile.keyOf(made), isNot(sha256.convert(made).bytes));
  });

  // These run where KeePassXC is installed, and prove that both apps read each
  // other's files.
  final cli = <String?>[
    Platform.environment['KEEPASSXC_CLI'],
    r'D:\KeyPassXC\keepassxc-cli.exe',
    r'C:\Program Files\KeePassXC\keepassxc-cli.exe',
  ].whereType<String>().where((p) => File(p).existsSync()).firstOrNull;

  group('KeePassXC', skip: cli == null ? 'KeePassXC is not installed' : null,
      () {
    late Directory directory;
    setUp(() async =>
        directory = await Directory.systemTemp.createTemp('passnest_kdbx_'));
    tearDown(() => directory.delete(recursive: true));

    Future<String> run(List<String> arguments,
        {List<String> input = const <String>[kPassword]}) async {
      final process = await Process.start(cli!, arguments);
      for (final line in input) {
        process.stdin.add(utf8.encode('$line\n'));
      }
      await process.stdin.close();
      final out = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.transform(utf8.decoder).join();
      expect(await process.exitCode, 0,
          reason: '${arguments.first}: ${await errors}');
      return out;
    }

    for (final cipher in KdbxCipher.values) {
      test('opens our database with ${cipher.label}', () async {
        final settings = KdbxSettings(kdf: fastKdf, cipher: cipher);
        final file = File('${directory.path}/ours.kdbx');
        await file.writeAsBytes(await KdbxDatabase.save(sampleDocument(),
            settings, await KdbxDatabase.transform(settings.kdf, key)));
        final xml = await run(<String>['export', '-q', file.path]);
        for (final part in <String>[
          'p&lt;ä&gt;&amp;ss 🔒',
          'Mail &lt;&amp;&gt;',
          '<Key>PIN</Key>',
          '1234',
          '<Name>Servers</Name>',
          'key.bin',
          'Old title',
          'secret=JBSWY3DPEHPK3PXP',
          'codes value',
        ]) {
          expect(xml, contains(part));
        }
      }, timeout: const Timeout(Duration(minutes: 1)));
    }

    test('makes a database with a key file that we open and save', () async {
      final keyFile = File('${directory.path}/k.keyx');
      await keyFile.writeAsBytes(KeyFile.create());
      final path = '${directory.path}/theirs.kdbx';
      await run(<String>[
        'db-create',
        '-q',
        '-p',
        '-k',
        keyFile.path,
        '-t',
        '100',
        path
      ], input: <String>[
        kPassword,
        kPassword
      ]);
      await run(<String>['mkdir', '-q', '-k', keyFile.path, path, 'Bank']);
      await run(<String>[
        'add', '-q', '-k', keyFile.path, '-u', 'anna', '--url', //
        'https://bank.example', '-p', path, 'Bank/Savings',
      ], input: <String>[
        kPassword,
        'sécret&<1>'
      ]);
      final attachment = File('${directory.path}/a.txt');
      await attachment.writeAsString('attached');
      await run(<String>[
        'attachment-import', '-q', '-k', keyFile.path, path, //
        'Bank/Savings', 'a.txt', attachment.path,
      ]);

      final composite = KeyFile.compositeKey(
          password: kPassword,
          keyFileKey: KeyFile.keyOf(await keyFile.readAsBytes()));
      final opened =
          await KdbxDatabase.open(await File(path).readAsBytes(), composite);
      final record = opened.document.records.single;
      expect(record.title, 'Savings');
      expect(record.valueOf('username'), 'anna');
      expect(record.valueOf('password'), 'sécret&<1>');
      expect(opened.document.categoryPath(record.categoryId), 'Bank');
      expect(utf8.decode(record.attachments.single.bytes), 'attached');

      opened.document.records[0] = record.withFieldValue('password', 'changed');
      await File(path).writeAsBytes(await KdbxDatabase.save(
          opened.document, opened.settings, opened.transformedKey));
      final shown = await run(<String>[
        'show', '-q', '-s', '-a', 'Password', '-k', keyFile.path, path, //
        'Bank/Savings',
      ]);
      expect(shown.trim(), 'changed');
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('opens the KDBX 3 file that we use to test reading it', () async {
      final bytes = writeKdbx3(sampleDocument(), key);
      final file = File('${directory.path}/v3.kdbx');
      await file.writeAsBytes(bytes);
      expect(await run(<String>['export', '-q', file.path]),
          contains('p&lt;ä&gt;&amp;ss 🔒'));
    }, timeout: const Timeout(Duration(minutes: 1)));
  });

  test('a KDBX 3 database opens and is saved as KDBX 4', () async {
    final document = sampleDocument();
    final opened = await KdbxDatabase.open(writeKdbx3(document, key), key);
    expect(opened.settings.major, 3);
    expect(opened.settings.kdf.isAes, isTrue);
    expect(opened.document.records.length, document.records.length);
    String password(VaultDocument d) => d.records
        .firstWhere((r) => r.title.startsWith('Mail'))
        .valueOf('password');
    expect(password(opened.document), 'p<ä>&ss 🔒');
    final again = await KdbxDatabase.open(
        await KdbxDatabase.save(
            opened.document, opened.settings, opened.transformedKey),
        key);
    expect(again.settings.major, 4);
    expect(password(again.document), 'p<ä>&ss 🔒');
  });

  test('a login sample converts without losing fields', () {
    final document = VaultDocument.empty()..records.add(sampleLogin());
    final payload = KdbxCodec.encode(document);
    final back = KdbxCodec.decode(payload).records.single;
    expect(back.title, 'GitHub');
    expect(back.tags, <String>['work']);
    expect(back.valueOf('website'), 'https://github.com');
  });
}

/// A small KDBX 3.1 writer, only for tests: the app always writes KDBX 4.
Uint8List writeKdbx3(VaultDocument document, Uint8List compositeKey) {
  Uint8List le32(int v) =>
      (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();
  Uint8List le64(int v) =>
      (ByteData(8)..setUint64(0, v, Endian.little)).buffer.asUint8List();
  Uint8List fill(int v) => Uint8List(32)..fillRange(0, 32, v);
  const rounds = 6000;
  final seed = fill(1), salt = fill(2), start = fill(4), streamKey = fill(3);
  final iv = Uint8List(16)..fillRange(0, 16, 5);
  final header = BytesBuilder()
    ..add(le32(0x9aa2d903))
    ..add(le32(0xb54bfb67))
    ..add(le32(3 << 16 | 1));
  void field(int id, List<int> v) => header
    ..addByte(id)
    ..add(<int>[v.length & 255, v.length >> 8])
    ..add(v);
  field(2, hexToBytes(KdbxCipher.aes256.uuid));
  field(3, le32(0));
  field(4, seed);
  field(5, salt);
  field(6, le64(rounds));
  field(7, iv);
  field(8, streamKey);
  field(9, start);
  field(10, le32(2));
  field(0, <int>[13, 10, 13, 10]);
  final head = header.takeBytes();

  // Takes our KDBX 4 contents apart, and covers them the older way.
  final payload = KdbxCodec.encode(document);
  final old = KdbxCiphers.innerStream(3, payload.innerStreamKey);
  final covered = KdbxCiphers.innerStream(2, streamKey);
  var xml = utf8.decode(payload.xml).replaceAllMapped(
      RegExp('Protected="True">([^<]+)<'),
      (m) => 'Protected="True">'
          '${base64.encode(covered.process(old.process(base64.decode(m[1]!))))}<');
  xml = xml.replaceAllMapped(
      RegExp(r'<(\w*(?:Time|Changed))>([A-Za-z0-9+/=]{12})</'), (m) {
    final seconds =
        ByteData.sublistView(base64.decode(m[2]!)).getInt64(0, Endian.little);
    final time = DateTime.fromMillisecondsSinceEpoch(
        (seconds - 62135596800) * 1000,
        isUtc: true);
    return '<${m[1]}>${time.toIso8601String().split('.').first}Z</';
  });
  xml = xml.replaceFirst(
      '</Meta>',
      '<HeaderHash>${base64.encode(sha256.convert(head).bytes)}</HeaderHash>'
          '<Binaries>${<String>[
        for (var i = 0; i < payload.binaries.length; i++)
          '<Binary ID="$i" Compressed="True">'
              '${base64.encode(gzip.encode(payload.binaries[i]))}</Binary>',
      ].join()}</Binaries></Meta>');
  final data = utf8.encode(xml);
  final body = BytesBuilder()
    ..add(start)
    ..add(le32(0))
    ..add(sha256.convert(data).bytes)
    ..add(le32(data.length))
    ..add(data)
    ..add(le32(1))
    ..add(Uint8List(32))
    ..add(le32(0));
  return (BytesBuilder()
        ..add(head)
        ..add(KdbxCiphers.aesCbc(
            sha256All(<List<int>>[seed, aesKdf(compositeKey, salt, rounds)]),
            iv,
            body.takeBytes(),
            encrypt: true)))
      .takeBytes();
}
