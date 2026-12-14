import '../../core/errors/app_exception.dart';
import '../../core/security/secure_random.dart';
import '../generator/password_strength.dart';
import 'record_type.dart';
import 'vault_category.dart';
import 'vault_record.dart';

/// The decrypted vault contents. This object only ever exists in memory after
/// a successful unlock; it is serialized directly into the AEAD payload.
class VaultDocument {
  VaultDocument({
    required this.vaultId,
    required this.createdAt,
    required this.updatedAt,
    required this.records,
    required this.categories,
    this.schemaVersion = currentSchemaVersion,
  });

  static const int currentSchemaVersion = 1;

  final String vaultId;
  final DateTime createdAt;
  DateTime updatedAt;
  final List<VaultRecord> records;
  final List<VaultCategory> categories;
  final int schemaVersion;

  factory VaultDocument.empty() {
    final now = DateTime.now().toUtc();
    return VaultDocument(
      vaultId: SecureRandomSource.hex(16),
      createdAt: now,
      updatedAt: now,
      records: <VaultRecord>[],
      categories: <VaultCategory>[],
    );
  }

  VaultCategory? categoryById(String? id) {
    if (id == null) {
      return null;
    }
    for (final category in categories) {
      if (category.id == id) {
        return category;
      }
    }
    return null;
  }

  String categoryName(String? id) => categoryById(id)?.name ?? '';

  VaultRecord? recordById(String id) {
    for (final record in records) {
      if (record.id == id) {
        return record;
      }
    }
    return null;
  }

  Map<String, String> get categoryNames => <String, String>{
        for (final category in categories) category.id: category.name,
      };

  /// All tags in use, sorted and de-duplicated (case-insensitive).
  List<String> get allTags {
    final seen = <String, String>{};
    for (final record in records) {
      for (final tag in record.tags) {
        final key = tag.toLowerCase();
        seen.putIfAbsent(key, () => tag);
      }
    }
    final values = seen.values.toList(growable: false);
    values.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return values;
  }

  int countForCategory(String categoryId) =>
      records.where((record) => record.categoryId == categoryId).length;

  int countForType(RecordType type) =>
      records.where((record) => record.type == type).length;

  /// Records that look like duplicates: identical type + title + identifier.
  /// Only flagged, never merged or deleted automatically.
  Map<String, List<VaultRecord>> get duplicateGroups {
    final groups = <String, List<VaultRecord>>{};
    for (final record in records) {
      groups
          .putIfAbsent(record.duplicateKey, () => <VaultRecord>[])
          .add(record);
    }
    groups.removeWhere((_, value) => value.length < 2);
    return groups;
  }

  int get duplicateCount =>
      duplicateGroups.values.fold(0, (sum, group) => sum + group.length);

  /// Number of records whose primary secret is weak according to
  /// [PasswordStrength]. Only passwords/codes-like secrets are scored.
  int get weakSecretCount {
    var count = 0;
    for (final record in records) {
      final secret = record.primarySecret;
      if (secret == null || secret.isEmpty) {
        continue;
      }
      if (record.type == RecordType.login || record.type == RecordType.wifi) {
        if (PasswordStrength.evaluate(secret).score < 0.5) {
          count++;
        }
      }
    }
    return count;
  }

  /// Number of records sharing the exact same primary secret (reuse).
  int get reusedSecretCount {
    final seen = <String, int>{};
    for (final record in records) {
      final secret = record.primarySecret;
      if (secret == null || secret.isEmpty) {
        continue;
      }
      seen[secret] = (seen[secret] ?? 0) + 1;
    }
    var reused = 0;
    for (final entry in seen.entries) {
      if (entry.value > 1) {
        reused += entry.value;
      }
    }
    return reused;
  }

  List<VaultRecord> get recentlyUpdated {
    final sorted = List<VaultRecord>.from(records)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sorted.take(5).toList(growable: false);
  }

  VaultDocumentStats get stats => VaultDocumentStats(
        total: records.length,
        favorites: records.where((record) => record.favorite).length,
        byType: <RecordType, int>{
          for (final type in RecordType.values) type: countForType(type),
        },
        categories: categories.length,
        tags: allTags.length,
        duplicates: duplicateCount,
        weakSecrets: weakSecretCount,
        reusedSecrets: reusedSecretCount,
      );

  VaultDocument copyWith(
      {List<VaultRecord>? records, List<VaultCategory>? categories}) {
    return VaultDocument(
      vaultId: vaultId,
      createdAt: createdAt,
      updatedAt: DateTime.now().toUtc(),
      records: records ?? List<VaultRecord>.from(this.records),
      categories: categories ?? List<VaultCategory>.from(this.categories),
      schemaVersion: schemaVersion,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': currentSchemaVersion,
        'vaultId': vaultId,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'categories': categories
            .map((category) => category.toJson())
            .toList(growable: false),
        'records':
            records.map((record) => record.toJson()).toList(growable: false),
      };

  /// Parses a decrypted payload, applying migrations when required.
  ///
  /// A payload claiming a newer schema is rejected rather than guessed at, so
  /// an older PASSNEST can never corrupt a newer vault.
  static VaultDocument fromJson(Object? raw) {
    if (raw is! Map) {
      throw const CorruptedVaultException('The vault payload is not readable.');
    }
    final version = raw['schemaVersion'];
    if (version is! int) {
      throw const CorruptedVaultException(
          'The vault is missing its schema version.');
    }
    if (version > currentSchemaVersion) {
      throw const UnsupportedVersionException(
          'This vault was created by a newer version of PASSNEST. Update the app to open it.');
    }
    if (version < 1) {
      throw const CorruptedVaultException('Unknown vault schema version.');
    }

    final rawRecords = raw['records'];
    final rawCategories = raw['categories'];
    final records = rawRecords is List
        ? rawRecords.map(VaultRecord.fromJson).toList(growable: true)
        : <VaultRecord>[];
    final categories = rawCategories is List
        ? rawCategories.map(VaultCategory.fromJson).toList(growable: true)
        : <VaultCategory>[];

    final createdAt =
        DateTime.tryParse(raw['createdAt']?.toString() ?? '')?.toUtc() ??
            DateTime.now().toUtc();
    final updatedAt =
        DateTime.tryParse(raw['updatedAt']?.toString() ?? '')?.toUtc() ??
            createdAt;

    return VaultDocument(
      vaultId: raw['vaultId'] is String
          ? raw['vaultId'] as String
          : SecureRandomSource.hex(16),
      createdAt: createdAt,
      updatedAt: updatedAt,
      records: records,
      categories: categories,
      schemaVersion: version,
    );
  }
}

class VaultDocumentStats {
  const VaultDocumentStats({
    required this.total,
    required this.favorites,
    required this.byType,
    required this.categories,
    required this.tags,
    required this.duplicates,
    required this.weakSecrets,
    required this.reusedSecrets,
  });

  final int total;
  final int favorites;
  final Map<RecordType, int> byType;
  final int categories;
  final int tags;
  final int duplicates;
  final int weakSecrets;
  final int reusedSecrets;

  int countOf(RecordType type) => byType[type] ?? 0;
}
