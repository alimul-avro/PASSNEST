import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/backup/backup_codec.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/domain/models/vault_document.dart';

import '../helpers/test_support.dart';

void main() {
  late BackupCodec codec;

  setUp(() {
    codec = BackupCodec(engine: FastKdfCryptoEngine());
  });

  VaultDocument sampleDocument() {
    final document = VaultDocument.empty();
    document.records
      ..add(sampleLogin(title: 'GitHub', password: 'BackupSecretValue!42'))
      ..add(sampleLogin(title: 'Google', username: 'me@example.com'));
    return document;
  }

  Future<Uint8List> createSample({String platform = 'windows'}) {
    return codec.create(
      document: sampleDocument(),
      passphrase: 'backup passphrase 2026',
      sourcePlatform: platform,
      appVersion: '0.2.0',
    );
  }

  test('creates a backup that opens on the same passphrase', () async {
    final bytes = await createSample();
    final contents = await codec.open(
      bytes: bytes,
      passphrase: 'backup passphrase 2026',
    );
    expect(contents.document.records.length, 2);
    expect(contents.metadata.recordCount, 2);
    expect(contents.metadata.sourcePlatform, 'windows');
    expect(contents.metadata.formatVersion, 1);
    expect(contents.metadata.schemaVersion, 1);
    expect(contents.metadata.appVersion, '0.2.0');
  });

  test('backup bytes contain no plaintext secrets, titles or usernames',
      () async {
    final bytes = await createSample();
    final text = latin1.decode(bytes, allowInvalid: true);
    expect(text, contains('passnest.backup'));
    expect(text, isNot(contains('BackupSecretValue!42')));
    expect(text, isNot(contains('GitHub')));
    expect(text, isNot(contains('me@example.com')));
    expect(text, isNot(contains('backup passphrase 2026')));
  });

  test('a wrong pasphrase is rejected without partial plaintext', () async {
    final bytes = await createSample();
    await expectLater(
      codec.open(bytes: bytes, passphrase: 'the wrong backup passphrase'),
      throwsA(isA<InvalidBackupPassphraseException>()),
    );
  });

  test('a modified ciphertext is rejected', () async {
    final bytes = await createSample();
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final cipher = base64Decode(json['ciphertext'] as String);
    cipher[10] = cipher[10] ^ 0x40;
    json['ciphertext'] = base64Encode(cipher);
    final tampered = Uint8List.fromList(utf8.encode(jsonEncode(json)));

    await expectLater(
      codec.open(bytes: tampered, passphrase: 'backup passphrase 2026'),
      throwsA(isA<InvalidBackupPassphraseException>()),
    );
  });

  test('a modified authentication tag is rejected', () async {
    final bytes = await createSample();
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final tag = base64Decode(json['tag'] as String);
    tag[0] = tag[0] ^ 0x01;
    json['tag'] = base64Encode(tag);

    await expectLater(
      codec.open(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(json))),
        passphrase: 'backup passphrase 2026',
      ),
      throwsA(isA<InvalidBackupPassphraseException>()),
    );
  });

  test('a modified header (record count) is rejected', () async {
    final bytes = await createSample();
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    json['recordCount'] = 99;

    await expectLater(
      codec.open(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(json))),
        passphrase: 'backup passphrase 2026',
      ),
      throwsA(isA<InvalidBackupPassphraseException>()),
    );
  });

  test('a downgraded KDF cost is rejected', () async {
    final bytes = await createSample();
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final kdf = json['kdf'] as Map<String, dynamic>;
    kdf['memoryKib'] = 20480;

    await expectLater(
      codec.open(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(json))),
        passphrase: 'backup passphrase 2026',
      ),
      throwsA(isA<AppException>()),
    );
  });

  test('an unsupported format version is refused', () async {
    final bytes = await createSample();
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    json['formatVersion'] = 2;

    await expectLater(
      codec.open(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(json))),
        passphrase: 'backup passphrase 2026',
      ),
      throwsA(isA<UnsupportedVersionException>()),
    );
  });

  test('a non-PASSNEST file is refused', () async {
    final bytes = Uint8List.fromList(utf8.encode('{"format":"other"}'));
    await expectLater(
      codec.open(bytes: bytes, passphrase: 'x'),
      throwsA(isA<UnsupportedFormatException>()),
    );
  });

  test('a random file is refused as damaged', () async {
    final bytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
    await expectLater(
      codec.open(bytes: bytes, passphrase: 'anything'),
      throwsA(isA<BackupException>()),
    );
  });

  test('an empty file is refused', () async {
    await expectLater(
      codec.open(bytes: Uint8List(0), passphrase: 'anything'),
      throwsA(isA<BackupException>()),
    );
  });

  test('a Windows backup opens identically when labelled Android', () async {
    final bytes = await createSample(platform: 'android');
    final contents = await codec.open(
      bytes: bytes,
      passphrase: 'backup passphrase 2026',
    );
    expect(contents.metadata.sourcePlatform, 'android');
    expect(
        contents.document.records.first.primarySecret, 'BackupSecretValue!42');
  });

  test('two backups of the same vault differ (fresh salt and nonce)', () async {
    final first = await createSample();
    final second = await createSample();
    expect(first, isNot(equals(second)));
    final firstJson = jsonDecode(utf8.decode(first)) as Map<String, dynamic>;
    final secondJson = jsonDecode(utf8.decode(second)) as Map<String, dynamic>;
    expect(firstJson['nonce'], isNot(secondJson['nonce']));
    expect((firstJson['kdf'] as Map)['salt'],
        isNot((secondJson['kdf'] as Map)['salt']));
  });

  test('suggested file names are stable and contain no secrets', () {
    final name = BackupCodec.suggestedFileName(DateTime.utc(2026, 3, 4, 5, 6));
    expect(name, 'passnest-backup-20260304-0506.pnvault');
  });
}
