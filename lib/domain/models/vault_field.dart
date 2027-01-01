/// How a field is rendered and copied.
enum FieldKind {
  text,
  secret,
  multiline,
  url,
  email,
  phone,
  date,
  codes,

  /// The setup of a one-time code: an otpauth:// address.
  otp;

  static FieldKind fromName(Object? value) {
    if (value is String) {
      for (final kind in FieldKind.values) {
        if (kind.name == value) {
          return kind;
        }
      }
    }
    return FieldKind.text;
  }

  bool get isMultiline =>
      this == FieldKind.multiline || this == FieldKind.codes;
}

/// Declarative definition of a template field.
class VaultFieldSpec {
  const VaultFieldSpec({
    required this.key,
    required this.label,
    required this.kind,
    this.sensitive = false,
    this.hint,
    this.maxLines = 1,
  });

  final String key;
  final String label;
  final FieldKind kind;

  /// Sensitive fields are masked by default and excluded from search.
  final bool sensitive;
  final String? hint;
  final int maxLines;

  VaultField create([String value = '']) => VaultField(
        key: key,
        label: label,
        value: value,
        kind: kind,
        sensitive: sensitive,
      );
}

/// A single stored field value.
class VaultField {
  const VaultField({
    required this.key,
    required this.label,
    required this.value,
    required this.kind,
    this.sensitive = false,
    this.isCustom = false,
  });

  final String key;
  final String label;
  final String value;
  final FieldKind kind;
  final bool sensitive;
  final bool isCustom;

  bool get isSecret => sensitive || kind == FieldKind.secret;

  VaultField copyWith(
      {String? label, String? value, FieldKind? kind, bool? sensitive}) {
    return VaultField(
      key: key,
      label: label ?? this.label,
      value: value ?? this.value,
      kind: kind ?? this.kind,
      sensitive: sensitive ?? this.sensitive,
      isCustom: isCustom,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'key': key,
        'label': label,
        'value': value,
        'kind': kind.name,
        'sensitive': sensitive,
        'custom': isCustom,
      };

  static VaultField fromJson(Object? raw) {
    if (raw is! Map) {
      return const VaultField(
        key: 'field',
        label: 'Field',
        value: '',
        kind: FieldKind.text,
      );
    }
    final key = raw['key'];
    final value = raw['value'];
    return VaultField(
      key: key is String && key.isNotEmpty ? key : 'field',
      label: raw['label'] is String ? raw['label'] as String : 'Field',
      value: value is String ? value : '',
      kind: FieldKind.fromName(raw['kind']),
      sensitive: raw['sensitive'] == true,
      isCustom: raw['custom'] == true,
    );
  }
}

/// Parses the raw `fields` array of a record, ignoring malformed entries.
List<VaultField> parseFieldList(Object? raw) {
  if (raw is! List) {
    return const <VaultField>[];
  }
  return raw
      .whereType<Map>()
      .map<VaultField>(VaultField.fromJson)
      .toList(growable: true);
}
