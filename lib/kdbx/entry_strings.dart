import '../domain/models/record_type.dart';
import '../domain/models/vault_field.dart';
import '../domain/models/vault_record.dart';

/// One named text of a KDBX entry.
typedef EntryString = ({String name, String value, bool protected});

/// Maps the fields of an item to the texts of a KDBX entry and back.
///
/// The main values use the standard names, so that KeePassXC, KeePass and the
/// phone apps show them in the usual places. Everything else becomes an
/// additional attribute under its label.
class EntryStrings {
  const EntryStrings._();

  static const String title = 'Title';
  static const String userName = 'UserName';
  static const String password = 'Password';
  static const String url = 'URL';
  static const String notes = 'Notes';
  static const String otp = 'otp';
  static const String moreNotes = 'More notes';

  static const Map<RecordType, Map<String, String>> _standard =
      <RecordType, Map<String, String>>{
    RecordType.login: <String, String>{
      'username': userName,
      'password': password,
      'website': url,
    },
    RecordType.secureNote: <String, String>{'body': notes},
    RecordType.identity: <String, String>{
      'email': userName,
      'documentNumber': password,
    },
    RecordType.recoveryCodes: <String, String>{'account': userName},
    RecordType.wifi: <String, String>{'ssid': userName, 'password': password},
    RecordType.license: <String, String>{
      'licensedTo': userName,
      'licenseKey': password,
    },
  };

  static String _nameFor(RecordType type, VaultField field) {
    if (field.isCustom) {
      final label = field.label.trim();
      return label.isEmpty ? 'Field' : label;
    }
    if (field.key == otp) {
      return otp;
    }
    final standard = _standard[type]?[field.key];
    if (standard != null) {
      return standard;
    }
    for (final spec in type.template) {
      if (spec.key == field.key) {
        return spec.label;
      }
    }
    return field.label.trim().isEmpty ? field.key : field.label.trim();
  }

  static List<EntryString> of(VaultRecord record) {
    final out = <EntryString>[];
    final used = <String>{};
    void add(String name, String value, bool protected) {
      var unique = name;
      for (var i = 2; !used.add(unique); i++) {
        unique = '$name ($i)';
      }
      out.add((name: unique, value: value, protected: protected));
    }

    add(title, record.title, false);
    final custom = <VaultField>[];
    for (final field in record.fields) {
      if (field.isCustom) {
        custom.add(field);
        continue;
      }
      final name = _nameFor(record.type, field);
      final always = name == userName || name == password || name == url;
      if (field.value.isNotEmpty || always) {
        add(name, field.value, field.isSecret || name == otp);
      }
    }
    final body = record.type == RecordType.secureNote;
    if (body && used.contains(notes)) {
      if (record.notes.isNotEmpty) {
        add(moreNotes, record.notes, false);
      }
    } else {
      add(notes, record.notes, false);
    }
    for (final name in const <String>[userName, password, url]) {
      if (!used.contains(name) &&
          !custom.any((field) => _nameFor(record.type, field) == name)) {
        add(name, '', name == password);
      }
    }
    for (final field in custom) {
      add(_nameFor(record.type, field), field.value, field.isSecret);
    }
    return out;
  }

  /// Rebuilds the fields. Returns the title and the notes separately.
  static ({String title, String notes, List<VaultField> fields}) toFields(
      RecordType type, List<EntryString> strings) {
    final left = <String, EntryString>{for (final s in strings) s.name: s};
    String take(String name) => left.remove(name)?.value ?? '';
    final itemTitle = take(title);
    final fields = <VaultField>[];
    for (final spec in type.template) {
      final name = _nameFor(type, spec.create());
      fields.add(spec.create(take(name)));
    }
    final itemNotes = take(type == RecordType.secureNote ? moreNotes : notes);
    final code = take(otp);
    if (code.isNotEmpty) {
      fields.add(otpField(code));
    }
    for (final s in left.values) {
      final standard =
          s.name == userName || s.name == password || s.name == url;
      if (standard && s.value.isEmpty) {
        continue;
      }
      fields.add(VaultField(
        key: 'custom:${s.name}',
        label: s.name,
        value: s.value,
        kind: s.protected
            ? FieldKind.secret
            : s.value.contains('\n')
                ? FieldKind.multiline
                : FieldKind.text,
        sensitive: s.protected,
        isCustom: true,
      ));
    }
    return (title: itemTitle, notes: itemNotes, fields: fields);
  }

  static VaultField otpField(String value) => VaultField(
        key: otp,
        label: 'One-time code',
        value: value,
        kind: FieldKind.otp,
        sensitive: true,
      );
}
