import '../../core/utils/id_generator.dart';

/// A user-defined category. Categories are user data, not enum values, so a
/// vault can be organized without schema changes.
class VaultCategory {
  const VaultCategory({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  final String id;
  final String name;
  final DateTime createdAt;

  factory VaultCategory.create(String name) => VaultCategory(
        id: IdGenerator.newId(),
        name: name.trim(),
        createdAt: DateTime.now().toUtc(),
      );

  VaultCategory copyWith({String? name}) => VaultCategory(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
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
    );
  }
}
