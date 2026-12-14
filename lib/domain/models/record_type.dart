import 'vault_field.dart';

/// The six record types supported by PASSNEST.
///
/// Each type owns a template describing its fields. Templates are data, so the
/// form, detail view and backup all share one definition and a new field can be
/// added without duplicating UI code.
enum RecordType {
  login,
  secureNote,
  identity,
  recoveryCodes,
  wifi,
  license;

  static RecordType fromName(Object? value) {
    if (value is String) {
      for (final type in RecordType.values) {
        if (type.name == value) {
          return type;
        }
      }
    }
    return RecordType.login;
  }

  String get id => name;

  String get label {
    switch (this) {
      case RecordType.login:
        return 'Password';
      case RecordType.secureNote:
        return 'Secure note';
      case RecordType.identity:
        return 'Identification';
      case RecordType.recoveryCodes:
        return 'Recovery codes';
      case RecordType.wifi:
        return 'Wi-Fi';
      case RecordType.license:
        return 'Software license';
    }
  }

  String get pluralLabel {
    switch (this) {
      case RecordType.login:
        return 'Passwords';
      case RecordType.secureNote:
        return 'Secure notes';
      case RecordType.identity:
        return 'Identification';
      case RecordType.recoveryCodes:
        return 'Recovery codes';
      case RecordType.wifi:
        return 'Wi-Fi';
      case RecordType.license:
        return 'Software licenses';
    }
  }

  String get description {
    switch (this) {
      case RecordType.login:
        return 'Website or app credentials, with optional custom fields.';
      case RecordType.secureNote:
        return 'A private text note, stored encrypted like everything else.';
      case RecordType.identity:
        return 'Personal identification details and document numbers.';
      case RecordType.recoveryCodes:
        return 'One-time recovery codes, kept line by line for quick copying.';
      case RecordType.wifi:
        return 'Wireless network name and password.';
      case RecordType.license:
        return 'Software license keys, purchase dates and expiry.';
    }
  }

  /// Field template. `key` values are stable and part of the data format.
  List<VaultFieldSpec> get template {
    switch (this) {
      case RecordType.login:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
              key: 'username', label: 'Username', kind: FieldKind.text),
          VaultFieldSpec(
            key: 'password',
            label: 'Password',
            kind: FieldKind.secret,
            sensitive: true,
          ),
          VaultFieldSpec(key: 'website', label: 'Website', kind: FieldKind.url),
        ];
      case RecordType.secureNote:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
            key: 'body',
            label: 'Note',
            kind: FieldKind.multiline,
            maxLines: 12,
          ),
        ];
      case RecordType.identity:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
              key: 'fullName', label: 'Full name', kind: FieldKind.text),
          VaultFieldSpec(key: 'email', label: 'Email', kind: FieldKind.email),
          VaultFieldSpec(key: 'phone', label: 'Phone', kind: FieldKind.phone),
          VaultFieldSpec(
            key: 'address',
            label: 'Address',
            kind: FieldKind.multiline,
          ),
          VaultFieldSpec(
            key: 'documentNumber',
            label: 'Document number',
            kind: FieldKind.secret,
            sensitive: true,
          ),
          VaultFieldSpec(
            key: 'dateOfBirth',
            label: 'Date of birth',
            kind: FieldKind.date,
          ),
        ];
      case RecordType.recoveryCodes:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
              key: 'service', label: 'Service', kind: FieldKind.text),
          VaultFieldSpec(
              key: 'account', label: 'Account', kind: FieldKind.text),
          VaultFieldSpec(
            key: 'codes',
            label: 'Recovery codes (one per line)',
            kind: FieldKind.codes,
            sensitive: true,
            maxLines: 10,
          ),
        ];
      case RecordType.wifi:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
              key: 'ssid', label: 'Network name (SSID)', kind: FieldKind.text),
          VaultFieldSpec(
            key: 'password',
            label: 'Password',
            kind: FieldKind.secret,
            sensitive: true,
          ),
          VaultFieldSpec(
            key: 'security',
            label: 'Security type',
            kind: FieldKind.text,
            hint: 'WPA2, WPA3, Open…',
          ),
        ];
      case RecordType.license:
        return const <VaultFieldSpec>[
          VaultFieldSpec(
              key: 'product', label: 'Product', kind: FieldKind.text),
          VaultFieldSpec(
            key: 'licenseKey',
            label: 'License key',
            kind: FieldKind.secret,
            sensitive: true,
          ),
          VaultFieldSpec(
              key: 'licensedTo', label: 'Licensed to', kind: FieldKind.text),
          VaultFieldSpec(
              key: 'purchaseDate',
              label: 'Purchase date',
              kind: FieldKind.date),
          VaultFieldSpec(
              key: 'expiryDate', label: 'Expiry date', kind: FieldKind.date),
        ];
    }
  }

  /// The key of the primary secret field, if the type has one.
  String? get primarySecretKey {
    switch (this) {
      case RecordType.login:
      case RecordType.wifi:
        return 'password';
      case RecordType.identity:
        return 'documentNumber';
      case RecordType.recoveryCodes:
        return 'codes';
      case RecordType.license:
        return 'licenseKey';
      case RecordType.secureNote:
        return null;
    }
  }

  /// Key used to build the secondary line in list rows. Never a secret.
  String? get subtitleKey {
    switch (this) {
      case RecordType.login:
        return 'username';
      case RecordType.secureNote:
        return null;
      case RecordType.identity:
        return 'email';
      case RecordType.recoveryCodes:
        return 'account';
      case RecordType.wifi:
        return 'ssid';
      case RecordType.license:
        return 'licensedTo';
    }
  }

  /// Field keys that may be shown in previews and included in search.
  Iterable<String> get searchableFieldKeys => template
      .where((spec) => !spec.sensitive && spec.kind != FieldKind.secret)
      .map((spec) => spec.key);
}
