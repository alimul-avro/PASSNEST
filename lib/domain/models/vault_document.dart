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
    List<VaultRecord>? trash,
    Map<String, DateTime>? deleted,
    this.recycleBinId,
    this.recycleBinEnabled = true,
    this.historyLimit = 10,
    this.name = '',
    this.extra,
    this.schemaVersion = currentSchemaVersion,
  })  : trash = trash ?? <VaultRecord>[],
        deleted = deleted ?? <String, DateTime>{};

  /// Version 2 added the recycle bin, item history, files and expiry dates.
  static const int currentSchemaVersion = 2;

  final String vaultId;
  final DateTime createdAt;
  DateTime updatedAt;
  final List<VaultRecord> records;
  final List<VaultCategory> categories;

  /// Items in the recycle bin. They take no part in search or autofill.
  final List<VaultRecord> trash;

  /// Ids of items and categories that were deleted for good, and when. Sync
  /// needs them, so that another device doesn't bring the items back.
  final Map<String, DateTime> deleted;

  /// The category that is the recycle bin in a KDBX database.
  String? recycleBinId;
  final bool recycleBinEnabled;

  /// How many earlier versions an item keeps.
  final int historyLimit;
  String name;

  /// KDBX settings that PASSNEST doesn't use, kept unchanged.
  final String? extra;
  final int schemaVersion;

  /// Whether [id] is the recycle bin or a category inside it.
  bool isInRecycleBin(String? id) {
    var at = id;
    for (var i = 0; at != null && i < 64; i++) {
      if (at == recycleBinId) {
        return true;
      }
      at = categoryById(at)?.parentId;
    }
    return false;
  }

  /// The categories to show: all but the recycle bin.
  List<VaultCategory> get visibleCategories => recycleBinId == null
      ? categories
      : categories
          .where((category) => !isInRecycleBin(category.id))
          .toList(growable: false);

  /// The full path of a category, such as "Work / Servers".
  String categoryPath(String? id) {
    final parts = <String>[];
    var at = categoryById(id);
    for (var i = 0; at != null && i < 64; i++) {
      parts.insert(0, at.name);
      at = categoryById(at.parentId);
    }
    return parts.join(' / ');
  }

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
        for (final category in categories)
          category.id: categoryPath(category.id),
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
        categories: visibleCategories.length,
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
      trash: List<VaultRecord>.from(trash),
      deleted: Map<String, DateTime>.from(deleted),
      recycleBinId: recycleBinId,
      recycleBinEnabled: recycleBinEnabled,
      historyLimit: historyLimit,
      name: name,
      extra: extra,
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
        if (trash.isNotEmpty)
          'trash':
              trash.map((record) => record.toJson()).toList(growable: false),
        if (deleted.isNotEmpty)
          'deleted': <String, Object?>{
            for (final entry in deleted.entries)
              entry.key: entry.value.toIso8601String(),
          },
        if (recycleBinId != null) 'recycleBinId': recycleBinId,
        if (!recycleBinEnabled) 'recycleBinEnabled': false,
        if (historyLimit != 10) 'historyLimit': historyLimit,
        if (name.isNotEmpty) 'name': name,
        if (extra != null) 'extra': extra,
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
      trash: raw['trash'] is List
          ? (raw['trash'] as List)
              .map(VaultRecord.fromJson)
              .toList(growable: true)
          : null,
      deleted: raw['deleted'] is Map
          ? <String, DateTime>{
              for (final entry in (raw['deleted'] as Map).entries)
                if (DateTime.tryParse('${entry.value}') != null)
                  '${entry.key}': DateTime.parse('${entry.value}').toUtc(),
            }
          : null,
      recycleBinId:
          raw['recycleBinId'] is String ? raw['recycleBinId'] as String : null,
      recycleBinEnabled: raw['recycleBinEnabled'] != false,
      historyLimit:
          raw['historyLimit'] is int ? raw['historyLimit'] as int : 10,
      name: raw['name'] is String ? raw['name'] as String : '',
      extra: raw['extra'] is String ? raw['extra'] as String : null,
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
