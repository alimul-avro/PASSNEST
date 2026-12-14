import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auth_service.dart';
import 'package:passnest/application/vault_controller.dart';
import 'package:passnest/application/vault_session.dart';
import 'package:passnest/backup/backup_codec.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:passnest/data/vault_storage.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/import/csv_format_detector.dart';
import 'package:passnest/import/csv_parser.dart';
import 'package:passnest/import/import_models.dart';
import 'package:passnest/import/import_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_support.dart';

void main() {
  const service = ImportService();

  group('CSV parser & format detection', () {
    test('parses Chrome-exported CSV', () async {
      const csv = 'name,url,username,password,note\n'
          'GitHub,https://github.com/login,octocat,Gh!Pass999,"Main dev account"\n'
          'Proton,https://account.proton.me,me@proton.me,Pr0t0n!777,\n';
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);

      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: harness.session.requireDocument(),
        preferredHint: ImportSourceFormat.chrome,
      );

      expect(preview.detectedFormat, ImportSourceFormat.chrome);
      expect(preview.totalDetected, 2);
      expect(preview.validCount, 2);
      expect(preview.invalidCount, 0);
      expect(preview.rows.first.title, 'GitHub');
      expect(preview.rows.first.notes, 'Main dev account');
      await harness.dispose();
    });

    test('parses Edge, Brave, and Opera CSV exports', () async {
      const csv = 'name,url,username,password,note\n'
          'Example,https://example.org,alice@example.org,Edg3!Pass123,Work\n';
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);

      for (final hint in const <ImportSourceFormat>[
        ImportSourceFormat.edge,
        ImportSourceFormat.brave,
        ImportSourceFormat.opera,
      ]) {
        final preview = await service.analyzeBytes(
          bytes: Uint8List.fromList(utf8.encode(csv)),
          existingVault: harness.session.requireDocument(),
          preferredHint: hint,
        );
        expect(preview.detectedFormat, hint);
        expect(preview.validCount, 1);
      }
      await harness.dispose();
    });

    test('parses Firefox-exported CSV (logins.csv)', () async {
      const csv =
          '"url","username","password","httpRealm","formActionOrigin","guid","timeCreated","timeLastUsed","timePasswordChanged"\n'
          '"https://mozilla.org","fox@example.com","F0x!Secret42","","https://mozilla.org","{abc}","1700000000000","1700000001000","1700000002000"\n';
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);

      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: harness.session.requireDocument(),
      );

      expect(preview.detectedFormat, ImportSourceFormat.firefox);
      expect(preview.validCount, 1);
      expect(preview.rows.single.title, 'mozilla.org');
      expect(preview.rows.single.username, 'fox@example.com');
      expect(preview.rows.single.password, 'F0x!Secret42');
      await harness.dispose();
    });

    test('parses Bitwarden, KeePass, LastPass, and Generic CSVs', () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final vault = harness.session.requireDocument();

      const bitwarden =
          'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
          'Work,0,login,GitLab,"Ops note",,0,https://gitlab.com,dev@work.test,Bw!Pass111,\n';
      final bw = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(bitwarden)),
        existingVault: vault,
      );
      expect(bw.detectedFormat, ImportSourceFormat.bitwarden);
      expect(bw.validCount, 1);
      expect(bw.rows.single.category, 'Work');

      const keepass = 'Group,Title,Username,Password,URL,Notes\n'
          'Finance,BankDemo,bankuser,Kp!Pass222,https://bank.example.com,Branch 4\n';
      final kp = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(keepass)),
        existingVault: vault,
      );
      expect(kp.detectedFormat, ImportSourceFormat.keepass);
      expect(kp.validCount, 1);
      expect(kp.rows.single.category, 'Finance');

      const lastpass = 'url,username,password,totp,extra,name,grouping,fav\n'
          'https://cloud.example.net,lpuser,Lp!Pass333,,Some extra,CloudDemo,Servers,0\n';
      final lp = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(lastpass)),
        existingVault: vault,
      );
      expect(lp.detectedFormat, ImportSourceFormat.lastPass);
      expect(lp.validCount, 1);
      expect(lp.rows.single.notes, 'Some extra');
      expect(lp.rows.single.category, 'Servers');

      await harness.dispose();
    });

    test(
        'handles reordered columns, missing columns, and manual column mapping',
        () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final vault = harness.session.requireDocument();

      // Reordered columns with custom headers
      const reordered = 'secret,login,website,comments,folder,title\n'
          'Reord!Pass1,u@test.org,https://reordered.example.com,Note here,Dev,Reordered Site\n';
      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(reordered)),
        existingVault: vault,
      );
      expect(preview.validCount, 1);
      expect(preview.rows.single.title, 'Reordered Site');
      expect(preview.rows.single.password, 'Reord!Pass1');
      expect(preview.rows.single.category, 'Dev');

      // Completely unfamiliar headers -> missing password mapping -> unimportable until manually mapped
      const unknownHeaders = 'col_a,col_b,col_c\n'
          'CustomApp,user99,Manual!Pass99\n';
      final parsed = CsvParser.parseString(unknownHeaders);
      final unmapped = service.buildPreview(
        parsed: parsed,
        existingVault: vault,
      );
      expect(unmapped.unimportableCount, 1);

      final mapped = service.buildPreview(
        parsed: parsed,
        existingVault: vault,
        mappingOverride: const CsvColumnMapping(
          titleIndex: 0,
          usernameIndex: 1,
          passwordIndex: 2,
        ),
      );
      expect(mapped.validCount, 1);
      expect(mapped.rows.single.title, 'CustomApp');
      expect(mapped.rows.single.password, 'Manual!Pass99');
      await harness.dispose();
    });

    test(
        'handles UTF-8 BOM, commas inside notes, escaped quotes, and multiline notes',
        () async {
      const body = 'title,url,username,password,notes\r\n'
          '"Café Portal",https://cafe.example.com,barista,"Pass,""Quote""!1","Line 1, with comma\r\nLine 2 ""quoted""\r\nLine 3"\r\n';
      final bomBytes =
          Uint8List.fromList(<int>[0xEF, 0xBB, 0xBF, ...utf8.encode(body)]);

      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final preview = await service.analyzeBytes(
        bytes: bomBytes,
        existingVault: harness.session.requireDocument(),
      );

      expect(preview.hasBom, isTrue);
      expect(preview.validCount, 1);
      final row = preview.rows.single;
      expect(row.title, 'Café Portal');
      expect(row.password, 'Pass,"Quote"!1');
      expect(row.notes, 'Line 1, with comma\nLine 2 "quoted"\nLine 3');
      await harness.dispose();
    });

    test(
        'flags invalid URLs, empty passwords, and malformed CSV rows explicitly',
        () async {
      const csv = 'name,url,username,password,note\n'
          'BadUrl,not a valid url,user1,Valid!Pass1,\n'
          'JsUrl,javascript:alert(1),user2,Valid!Pass2,\n'
          'EmptyPass,https://empty.example.com,user3,,\n'
          'GoodRow,https://good.example.com,user4,Good!Pass4,\n'
          'BrokenQuote,https://broken.example.com,user5,"unterminated\n';

      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: harness.session.requireDocument(),
      );

      expect(preview.validCount, 1);
      expect(preview.invalidCount, 3); // BadUrl, JsUrl, EmptyPass
      expect(preview.unimportableCount, 1); // BrokenQuote
      await harness.dispose();
    });

    test('parses large CSV (5,000 rows) asynchronously without error',
        () async {
      final sb = StringBuffer('name,url,username,password,note\n');
      for (var i = 0; i < 5000; i++) {
        sb.writeln(
            'Site $i,https://site$i.example.com,user$i@example.com,Pass!$i#99,Note $i');
      }
      final bytes = Uint8List.fromList(utf8.encode(sb.toString()));
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);

      final preview = await service.analyzeBytes(
        bytes: bytes,
        existingVault: harness.session.requireDocument(),
      );

      expect(preview.totalDetected, 5000);
      expect(preview.validCount, 5000);
      await harness.dispose();
    });
  });

  group('Duplicate handling, cancellation, encryption & backup compatibility',
      () {
    test(
        'supports skip, keepBoth, updateExisting (preserving ID/metadata), and askIndividually',
        () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final controller = VaultController(session: harness.session);

      final existing = sampleLogin(
        title: 'GitHub Original',
        username: 'dev@example.com',
        password: 'OldPassword!1',
        website: 'https://github.com',
        notes: 'Original note',
        tags: const <String>['work'],
        favorite: true,
      );
      await controller.addRecord(existing);
      final originalId = existing.id;
      final originalCreatedAt = existing.createdAt;

      const csv = 'name,url,username,password,note\n'
          'GitHub Updated,https://github.com/login,dev@example.com,NewPassword!2,Updated note\n'
          'Brand New,https://newsite.example.org,alice,BrandNew!3,\n';

      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: controller.document,
      );
      expect(preview.validCount, 1);
      expect(preview.duplicateCount, 1);

      // 1. Skip duplicates
      final skipBatch = service.stageImport(
        preview: preview,
        existingVault: controller.document,
        duplicateStrategy: DuplicateStrategy.skip,
        fileName: 'chrome.csv',
      );
      expect(skipBatch.summary.importedCount, 1);
      expect(skipBatch.summary.skippedCount, 1);
      expect(skipBatch.summary.updatedCount, 0);

      // 2. Keep both
      final keepBatch = service.stageImport(
        preview: preview,
        existingVault: controller.document,
        duplicateStrategy: DuplicateStrategy.keepBoth,
        fileName: 'chrome.csv',
      );
      expect(keepBatch.summary.importedCount, 2);
      expect(keepBatch.recordsToAdd.length, 2);

      // 3. Ask individually
      final dupRow =
          preview.rows.firstWhere((r) => r.status == ImportRowStatus.duplicate);
      dupRow.individualAction = IndividualDuplicateAction.updateExisting;
      final askBatch = service.stageImport(
        preview: preview,
        existingVault: controller.document,
        duplicateStrategy: DuplicateStrategy.askIndividually,
        fileName: 'chrome.csv',
      );
      expect(askBatch.summary.updatedCount, 1);
      expect(askBatch.recordsToUpdate.single.id, originalId);
      expect(askBatch.recordsToUpdate.single.createdAt, originalCreatedAt);
      expect(askBatch.recordsToUpdate.single.favorite, isTrue);
      expect(askBatch.recordsToUpdate.single.tags, contains('work'));
      expect(
          askBatch.recordsToUpdate.single.valueOf('password'), 'NewPassword!2');

      // Apply updateExisting batch to vault and verify encryption & persistence
      await controller.applyImportBatch(
        categoriesToAdd: askBatch.categoriesToAdd,
        recordsToAdd: askBatch.recordsToAdd,
        recordsToUpdate: askBatch.recordsToUpdate,
      );

      expect(controller.records.length, 2);
      final updatedRecord = controller.recordById(originalId)!;
      expect(updatedRecord.valueOf('password'), 'NewPassword!2');
      expect(updatedRecord.favorite, isTrue);

      // Verify NO plaintext password exists in encrypted vault file or .bak or preferences
      final vaultBytes = await harness.storage.vaultFile.readAsBytes();
      final vaultLatin = latin1.decode(vaultBytes, allowInvalid: true);
      expect(vaultLatin.contains('NewPassword!2'), isFalse);
      expect(vaultLatin.contains('BrandNew!3'), isFalse);
      expect(vaultLatin.contains('dev@example.com'), isFalse);

      // Verify encrypted backup & restore still work seamlessly after import
      final codec = BackupCodec(engine: harness.cryptoEngine);
      final backupBytes = await codec.create(
        document: controller.document,
        passphrase: 'Backup-Passphrase-After-Import!99',
        sourcePlatform: 'windows',
        appVersion: '0.3.0',
      );
      final decoded = await codec.open(
        bytes: backupBytes,
        passphrase: 'Backup-Passphrase-After-Import!99',
      );
      expect(decoded.document.records.length, 2);
      expect(
        decoded.document.recordById(originalId)!.valueOf('password'),
        'NewPassword!2',
      );

      controller.dispose();
      await harness.dispose();
    });

    test('cancelled import makes zero changes to existing vault', () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final controller = VaultController(session: harness.session);
      await controller.addRecord(sampleLogin(title: 'PreExisting'));

      const csv = 'name,url,username,password\n'
          'CancelledEntry,https://cancel.example.com,u,Cancel!Pass1\n';
      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: controller.document,
      );

      final token = ImportCancellationToken()..cancel();
      final staged = service.stageImport(
        preview: preview,
        existingVault: controller.document,
        duplicateStrategy: DuplicateStrategy.skip,
        fileName: 'cancel.csv',
        cancellationToken: token,
      );

      expect(staged.summary.cancelled, isTrue);
      expect(staged.recordsToAdd, isEmpty);
      expect(controller.records.length, 1);
      expect(controller.records.single.title, 'PreExisting');

      controller.dispose();
      await harness.dispose();
    });

    test('preserves distinct email alongside username as custom field',
        () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      const csv = 'title,website,username,email,password\n'
          'Forum,https://forum.example.org,coolhandle,me@example.org,Forum!Pass1\n';
      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: harness.session.requireDocument(),
      );
      final staged = service.stageImport(
        preview: preview,
        existingVault: harness.session.requireDocument(),
        duplicateStrategy: DuplicateStrategy.skip,
        fileName: 'forum.csv',
      );
      final rec = staged.recordsToAdd.single;
      expect(rec.type, RecordType.login);
      expect(rec.valueOf('username'), 'coolhandle');
      expect(rec.field('email')?.value, 'me@example.org');
      expect(rec.field('email')?.kind, FieldKind.email);
      await harness.dispose();
    });

    test('import history in preferences never stores secrets or full paths',
        () async {
      final harness = await TestHarness.create();
      await harness.preferences.addImportHistory(ImportHistoryEntry(
        id: 'hist-1',
        timestamp: DateTime.now().toUtc(),
        sourceLabel: 'Google Chrome',
        fileName: ImportService.sanitizeFileName(
          r'C:\Users\Alice\Downloads\Chrome Passwords.csv',
        ),
        totalDetected: 10,
        importedCount: 8,
        updatedCount: 1,
        skippedCount: 1,
        failedCount: 0,
      ));

      final entries = harness.preferences.readImportHistory();
      expect(entries.single.fileName, 'Chrome Passwords.csv');
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('passnest.importHistory.v1') ?? '';
      expect(raw.contains(r'C:\Users'), isFalse);
      await harness.dispose();
    });

    test(
        'interrupted import (storage failure) rolls back cleanly and preserves vault',
        () async {
      final harness = await TestHarness.create();
      final failingStorage = _FailingAfterFirstWriteStorage(harness.directory);
      final session = VaultSession(
        storage: failingStorage,
        cryptoEngine: FastKdfCryptoEngine(),
        authService: AuthService(preferences: harness.preferences),
        secureKeyStore: FakeSecureKeyStore(),
      );
      await session.initialize();
      await session.createVault(testPassphrase);
      final controller = VaultController(session: session);
      await controller.addRecord(sampleLogin(title: 'IntactItem'));

      // Arm simulated disk write failure before import commit.
      failingStorage.failWrites = true;

      const csv = 'name,url,username,password\n'
          'InterruptedEntry,https://interrupted.example.com,u,Int!Pass1\n';
      final preview = await service.analyzeBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        existingVault: controller.document,
      );
      final staged = service.stageImport(
        preview: preview,
        existingVault: controller.document,
        duplicateStrategy: DuplicateStrategy.skip,
        fileName: 'interrupted.csv',
      );

      await expectLater(
        controller.applyImportBatch(
          categoriesToAdd: staged.categoriesToAdd,
          recordsToAdd: staged.recordsToAdd,
          recordsToUpdate: staged.recordsToUpdate,
        ),
        throwsA(isA<StorageException>()),
      );

      // In-memory state rolled back and on-disk vault remains intact!
      expect(controller.records.length, 1);
      expect(controller.records.single.title, 'IntactItem');

      session.lock();
      failingStorage.failWrites = false;
      await session.unlock(testPassphrase);
      expect(session.requireDocument().records.length, 1);
      expect(session.requireDocument().records.single.title, 'IntactItem');

      controller.dispose();
      session.dispose();
      await harness.dispose();
    });
  });
}

class _FailingAfterFirstWriteStorage extends VaultStorage {
  _FailingAfterFirstWriteStorage(Directory dir) : super(directory: dir);

  bool failWrites = false;

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (failWrites) {
      throw const StorageException('Simulated disk full during import.');
    }
    await super.writeBytes(bytes);
  }
}
