import '../../core/utils/formatters.dart';
import '../../core/utils/id_generator.dart';
import 'record_type.dart';
import 'vault_field.dart';

/// A single vault item.
///
/// Secret values live in [fields] with `sensitive`/`secret` markers so that the
/// UI can mask them by default and search can deliberately skip them.
class VaultRecord {
  const VaultRecord({
    required this.id,
    required this.type,
    required this.title,
    required this.fields,
    required this.createdAt,
    required this.updatedAt,
    this.categoryId,
    this.favorite = false,
    this.tags = const <String>[],
    this.notes = '',
  });

  final String id;
  final RecordType type;
  final String title;
  final List<VaultField> fields;
  final String? categoryId;
  final bool favorite;
  final List<String> tags;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Creates a brand-new record from a type template.
  factory VaultRecord.create({
    required RecordType type,
    String title = '',
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    return VaultRecord(
      id: IdGenerator.newId(),
      type: type,
      title: title,
      fields: type.template.map((spec) => spec.create()).toList(growable: true),
      createdAt: timestamp,
      updatedAt: timestamp,
    );
  }

  VaultField? field(String key) {
    for (final item in fields) {
      if (item.key == key) {
        return item;
      }
    }
    return null;
  }

  String valueOf(String key) => field(key)?.value ?? '';

  /// The primary secret for this record (password, license key, codes…).
  String? get primarySecret {
    final key = type.primarySecretKey;
    if (key == null) {
      return null;
    }
    final value = valueOf(key);
    return value.isEmpty ? null : value;
  }

  bool get hasSecret => primarySecret != null;

  /// Non-secret line shown under the title in lists. Never contains a password.
  String get subtitle {
    final key = type.subtitleKey;
    if (key != null) {
      final value = valueOf(key).trim();
      if (value.isNotEmpty) {
        return value;
      }
    }
    final category = tags.isNotEmpty ? tags.first : '';
    if (category.isNotEmpty) {
      return category;
    }
    return type.label;
  }

  String get initials {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return '?';
    }
    final parts = trimmed.split(RegExp(r'\s+'));
    final first = parts.first.isEmpty ? '?' : parts.first.substring(0, 1);
    if (parts.length == 1) {
      return first.toUpperCase();
    }
    final last = parts.last.isEmpty ? '' : parts.last.substring(0, 1);
    return (first + last).toUpperCase();
  }

  /// Text used by search. Excludes every sensitive field and notes, so secrets
  /// can never leak into a search result snippet.
  String get searchableText {
    final buffer = StringBuffer(title.toLowerCase());
    for (final field in fields) {
      if (field.isSecret) {
        continue;
      }
      buffer.write(' ');
      buffer.write(field.value.toLowerCase());
    }
    for (final tag in tags) {
      buffer.write(' ');
      buffer.write(tag.toLowerCase());
    }
    return buffer.toString();
  }

  /// Key used to detect likely duplicates (same type, same title, same
  /// non-secret identifier). Secrets are intentionally not part of the key.
  String get duplicateKey {
    final identifierKey = type.subtitleKey;
    final identifier = identifierKey == null
        ? ''
        : valueOf(identifierKey).trim().toLowerCase();
    return '${type.id}|${title.trim().toLowerCase()}|$identifier';
  }

  int get secretFieldCount => fields.where((field) => field.isSecret).length;

  VaultRecord copyWith({
    String? title,
    List<VaultField>? fields,
    String? categoryId,
    bool clearCategory = false,
    bool? favorite,
    List<String>? tags,
    String? notes,
    DateTime? updatedAt,
  }) {
    return VaultRecord(
      id: id,
      type: type,
      title: title ?? this.title,
      fields: fields ?? this.fields,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      favorite: favorite ?? this.favorite,
      tags: tags ?? this.tags,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now().toUtc(),
    );
  }

  VaultRecord withFieldValue(String key, String value) {
    final updated = <VaultField>[];
    for (final field in fields) {
      updated.add(field.key == key ? field.copyWith(value: value) : field);
    }
    return copyWith(fields: updated, updatedAt: DateTime.now().toUtc());
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type.id,
        'title': title,
        'categoryId': categoryId,
        'favorite': favorite,
        'tags': tags,
        'fields': fields.map((field) => field.toJson()).toList(growable: false),
        'notes': notes,
        'createdAt': Formats.isoUtc(createdAt),
        'updatedAt': Formats.isoUtc(updatedAt),
      };

  static VaultRecord fromJson(Object? raw) {
    final map = raw is Map ? raw : const <String, Object?>{};
    final createdAt =
        Formats.parseIso(map['createdAt']) ?? DateTime.now().toUtc();
    final rawTags = map['tags'];
    return VaultRecord(
      id: map['id'] is String && (map['id'] as String).isNotEmpty
          ? map['id'] as String
          : IdGenerator.newId(),
      type: RecordType.fromName(map['type']),
      title: map['title'] is String ? map['title'] as String : 'Untitled',
      fields: parseFieldList(map['fields']),
      categoryId:
          map['categoryId'] is String ? map['categoryId'] as String : null,
      favorite: map['favorite'] == true,
      tags: rawTags is List
          ? rawTags
              .whereType<String>()
              .where((tag) => tag.isNotEmpty)
              .toList(growable: false)
          : const <String>[],
      notes: map['notes'] is String ? map['notes'] as String : '',
      createdAt: createdAt,
      updatedAt: Formats.parseIso(map['updatedAt']) ?? createdAt,
    );
  }
}
