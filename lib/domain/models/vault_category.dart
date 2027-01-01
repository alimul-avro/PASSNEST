import '../../core/utils/id_generator.dart';

/// A user-defined category. Categories are user data, not enum values, so a
/// vault can be organized without schema changes.
class VaultCategory {
  const VaultCategory({
    required this.id,
    required this.name,
    required this.createdAt,
    DateTime? updatedAt,
    this.parentId,
    this.notes = '',
    this.extra,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The category that contains this one, or null at the top level.
  final String? parentId;
  final String notes;

  /// KDBX elements of this group that PASSNEST doesn't use, kept unchanged.
  final String? extra;

  factory VaultCategory.create(String name, {String? parentId}) =>
      VaultCategory(
        id: IdGenerator.newId(),
        name: name.trim(),
        createdAt: DateTime.now().toUtc(),
        parentId: parentId,
      );

  VaultCategory copyWith({
    String? name,
    String? parentId,
    bool clearParent = false,
    DateTime? updatedAt,
    String? extra,
  }) =>
      VaultCategory(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        parentId: clearParent ? null : (parentId ?? this.parentId),
        notes: notes,
        extra: extra ?? this.extra,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        if (updatedAt != createdAt) 'updatedAt': updatedAt.toIso8601String(),
        if (parentId != null) 'parentId': parentId,
        if (notes.isNotEmpty) 'notes': notes,
        if (extra != null) 'extra': extra,
      };

  static VaultCategory fromJson(Object? raw) {
    final map = raw is Map ? raw : const <String, Object?>{};
    return VaultCategory(
      id: map['id'] is String && (map['id'] as String).isNotEmpty
          ? map['id'] as String
          : IdGenerator.newId(),
      name: map['name'] is String ? map['name'] as String : 'Category',
      createdAt:
          DateTime.tryParse(map['createdAt']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      updatedAt:
          DateTime.tryParse(map['updatedAt']?.toString() ?? '')?.toUtc(),
      parentId: map['parentId'] is String ? map['parentId'] as String : null,
      notes: map['notes'] is String ? map['notes'] as String : '',
      extra: map['extra'] is String ? map['extra'] as String : null,
    );
  }
}
