import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_category.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/domain/vault/vault_query.dart';

import '../helpers/test_support.dart';

void main() {
  group('record model', () {
    test('every record type exposes a template with stable keys', () {
      for (final type in RecordType.values) {
        expect(type.template, isNotEmpty);
        final keys = type.template.map((spec) => spec.key).toList();
        expect(keys.toSet().length, keys.length);
        expect(
            type.primarySecretKey == null ||
                keys.contains(type.primarySecretKey),
            isTrue);
      }
    });

    test('creating from a template fills every field', () {
      final record = VaultRecord.create(type: RecordType.license);
      expect(record.fields.length, RecordType.license.template.length);
      expect(record.fields.every((field) => field.value.isEmpty), isTrue);
      expect(record.title, isEmpty);
      expect(record.favorite, isFalse);
    });

    test('serialization round trips every field', () {
      final record = sampleLogin(
        title: 'GitHub',
        username: 'octocat',
        tags: const <String>['work', 'dev'],
        notes: 'Recovery email is on the other account.',
      ).copyWith(categoryId: 'work-id');
      final restored = VaultRecord.fromJson(record.toJson());

      expect(restored.id, record.id);
      expect(restored.type, record.type);
      expect(restored.title, record.title);
      expect(restored.categoryId, 'work-id');
      expect(restored.tags, record.tags);
      expect(restored.notes, record.notes);
      expect(restored.fields.length, record.fields.length);
      expect(
          restored.field('password')?.value, record.field('password')?.value);
      expect(restored.field('password')?.isSecret, isTrue);
      expect(restored.createdAt, record.createdAt);
    });

    test('search text never contains a secret value', () {
      final record = sampleLogin(password: 'SuperSecretValue123!');
      expect(record.searchableText, contains('github'));
      expect(record.searchableText, contains('octocat@example.com'));
      expect(record.searchableText, isNot(contains('SuperSecretValue123!')));
    });

    test('searching a secret value finds nothing', () {
      final record = sampleLogin(password: 'SuperSecretValue123!');
      const query = VaultQuery(search: 'SuperSecretValue123!');
      expect(query.apply(<VaultRecord>[record]), isEmpty);
    });

    test('searching a non-secret value finds the record', () {
      final record = sampleLogin();
      expect(
        const VaultQuery(search: 'octocat').apply(<VaultRecord>[record]).length,
        1,
      );
    });

    test('duplicate keys ignore secrets but include the identifier', () {
      final a = sampleLogin(username: 'same@example.com', password: 'one');
      final b = sampleLogin(username: 'same@example.com', password: 'two');
      final c = sampleLogin(username: 'other@example.com', password: 'one');
      expect(a.duplicateKey, b.duplicateKey);
      expect(a.duplicateKey, isNot(c.duplicateKey));
    });

    test('withFieldValue updates only the targeted field', () {
      final record = sampleLogin();
      final updated = record.withFieldValue('password', 'new-value');
      expect(updated.field('password')?.value, 'new-value');
      expect(updated.field('username')?.value, record.field('username')?.value);
      expect(
          updated.updatedAt.isAfter(record.updatedAt) ||
              updated.updatedAt.isAtSameMomentAs(record.updatedAt),
          isTrue);
    });

    test('initials are derived safely', () {
      expect(sampleLogin(title: 'GitHub').initials, 'G');
      expect(sampleLogin(title: 'Bank of America').initials, 'BA');
      expect(sampleLogin(title: '   ').initials, '?');
    });

    test('subtitle prefers the type identifier and never a secret', () {
      expect(sampleLogin().subtitle, 'octocat@example.com');
      final wifi = VaultRecord(
        id: 'w',
        type: RecordType.wifi,
        title: 'Home',
        fields: <VaultField>[
          const VaultField(
            key: 'ssid',
            label: 'SSID',
            value: 'Nest-5G',
            kind: FieldKind.text,
          ),
          const VaultField(
            key: 'password',
            label: 'Password',
            value: 'wifi-secret',
            kind: FieldKind.secret,
            sensitive: true,
          ),
        ],
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      expect(wifi.subtitle, 'Nest-5G');
      expect(wifi.subtitle, isNot(contains('wifi-secret')));
    });
  });

  group('query', () {
    VaultRecord login(String title,
            {bool favorite = false, String? category}) =>
        sampleLogin(title: title, favorite: favorite)
            .copyWith(categoryId: category);

    test('filters by favorites, type, category, tag and text', () {
      final records = <VaultRecord>[
        login('GitHub', favorite: true),
        login('Google'),
        VaultRecord.create(type: RecordType.secureNote, title: 'Recovery plan'),
      ];
      expect(
        const VaultQuery(favoritesOnly: true).apply(records).length,
        1,
      );
      expect(
        const VaultQuery(types: <RecordType>{RecordType.secureNote})
            .apply(records)
            .length,
        1,
      );
      expect(
        const VaultQuery(search: 'goog').apply(records).length,
        1,
      );
      expect(
        const VaultQuery(tag: 'nonexistent').apply(records),
        isEmpty,
      );
    });

    test('sorts by name and by modification time', () {
      final older = login('Zebra').copyWith(
        updatedAt: DateTime.utc(2025, 1, 1),
      );
      final newer = login('Apple').copyWith(
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final byName = const VaultQuery(sort: VaultSort.nameAscending)
          .apply(<VaultRecord>[older, newer]);
      expect(byName.first.title, 'Apple');
      final byDate = const VaultQuery(sort: VaultSort.recentlyUpdated)
          .apply(<VaultRecord>[older, newer]);
      expect(byDate.first.title, 'Apple');
    });

    test('category names participate in text search', () {
      final record = login('GitHub').copyWith(categoryId: 'c1');
      final result = const VaultQuery(search: 'banking').apply(
        <VaultRecord>[record],
        categoryNames: <String, String>{'c1': 'Banking'},
      );
      expect(result.length, 1);
    });
  });

  group('document', () {
    test('computes stats, duplicates and security signals', () {
      final document = VaultDocument(
        vaultId: 'id',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        records: <VaultRecord>[
          sampleLogin(title: 'A', username: 'same', password: 'weak'),
          sampleLogin(title: 'A', username: 'same', password: 'weak'),
          sampleLogin(title: 'B', username: 'other', password: 'weak'),
          VaultRecord.create(type: RecordType.secureNote, title: 'Note'),
        ],
        categories: <VaultCategory>[],
      );
      final stats = document.stats;
      expect(stats.total, 4);
      expect(stats.duplicates, 2);
      expect(stats.reusedSecrets, 3);
      expect(stats.weakSecrets, 3);
      expect(stats.countOf(RecordType.secureNote), 1);
    });

    test('rejects a newer schema version', () {
      expect(
        () => VaultDocument.fromJson(<String, Object?>{
          'schemaVersion': VaultDocument.currentSchemaVersion + 1,
          'vaultId': 'x',
          'createdAt': DateTime.utc(2026).toIso8601String(),
          'updatedAt': DateTime.utc(2026).toIso8601String(),
          'records': <Object>[],
          'categories': <Object>[],
        }),
        throwsA(isA<Exception>()),
      );
    });

    test('serialization preserves records and categories', () {
      final document = VaultDocument.empty();
      document.records.add(sampleLogin(title: 'Round trip'));
      final restored = VaultDocument.fromJson(document.toJson());
      expect(restored.records.length, 1);
      expect(restored.records.first.title, 'Round trip');
      expect(restored.vaultId, document.vaultId);
    });
  });
}
