import 'dart:convert';
import 'dart:typed_data';

/// A file kept inside an item.
class VaultAttachment {
  const VaultAttachment({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  /// Keeps the whole vault small enough to load and sync on a phone.
  static const int maxBytes = 10 * 1024 * 1024;

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'data': base64Encode(bytes),
      };

  static VaultAttachment fromJson(Object? raw) {
    final map = raw is Map ? raw : const <String, Object?>{};
    return VaultAttachment(
      name: map['name'] is String ? map['name'] as String : 'File',
      bytes: map['data'] is String
          ? base64Decode(map['data'] as String)
          : Uint8List(0),
    );
  }
}
