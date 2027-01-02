import '../domain/models/vault_record.dart';
import 'entry_strings.dart';
import 'kdbx_ciphers.dart';

/// KeePass values that point to another item, such as
/// {REF:P@I:46C9B1FFBD4ABC4BBB260C6190BAD20C} for its password.
class FieldReferences {
  const FieldReferences._();

  static final RegExp _pattern =
      RegExp(r'\{REF:([TUPANI])@([TUPANIO]):([^}]*)\}', caseSensitive: false);

  static const Map<String, String> _names = <String, String>{
    'T': EntryStrings.title,
    'U': EntryStrings.userName,
    'P': EntryStrings.password,
    'A': EntryStrings.url,
    'N': EntryStrings.notes,
  };

  static bool isIn(String text) => _pattern.hasMatch(text);

  /// [text] with the values instead of the references. A reference to
  /// something that doesn't exist stays as it is.
  static String resolve(String text, Iterable<VaultRecord> records,
      [int depth = 0]) {
    if (depth > 8 || !text.contains('{') || !isIn(text)) {
      return text;
    }
    return text.replaceAllMapped(_pattern, (match) {
      final wanted = match[1]!.toUpperCase();
      final by = match[2]!.toUpperCase();
      final needle = match[3]!.toLowerCase();
      for (final record in records) {
        if (_matches(record, by, needle)) {
          return wanted == 'I'
              ? _id(record).toUpperCase()
              : resolve(valueOf(record, _names[wanted]!), records, depth + 1);
        }
      }
      return match[0]!;
    });
  }

  static String _id(VaultRecord record) => idForUuid(uuidForId(record.id));

  static bool _matches(VaultRecord record, String by, String needle) {
    if (by == 'I') {
      return _id(record) == needle;
    }
    if (by == 'O') {
      return record.fields.any((field) =>
          field.isCustom && field.value.toLowerCase().contains(needle));
    }
    return needle.isNotEmpty &&
        valueOf(record, _names[by]!).toLowerCase().contains(needle);
  }

  /// The value that a KeePass app shows under [name].
  static String valueOf(VaultRecord record, String name) {
    for (final string in EntryStrings.of(record)) {
      if (string.name.toLowerCase() == name.toLowerCase()) {
        return string.value;
      }
    }
    return '';
  }
}
