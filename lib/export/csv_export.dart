import '../domain/models/vault_document.dart';
import '../domain/models/vault_record.dart';
import '../domain/otp/otp_setup.dart';
import '../kdbx/field_references.dart';

/// Writes the items as an unencrypted table with the columns of KeePassXC, so
/// that other password managers can read it. Attachments, history, passkeys
/// and custom fields don't fit into it.
class CsvExport {
  const CsvExport._();

  static const List<String> _columns = <String>[
    'Group', 'Title', 'Username', 'Password', 'URL', 'Notes', 'TOTP', //
    'Icon', 'Last Modified', 'Created',
  ];

  static String write(VaultDocument document) {
    String cell(String value) => '"${value.replaceAll('"', '""')}"';
    final rows = <List<String>>[
      _columns,
      for (final record in document.records) _row(document, record),
    ];
    return rows.map((row) => '${row.map(cell).join(',')}\r\n').join();
  }

  static List<String> _row(VaultDocument document, VaultRecord record) {
    String value(String name) => FieldReferences.resolve(
        FieldReferences.valueOf(record, name), document.records);
    return <String>[
      _group(document, record.categoryId),
      record.title,
      value('UserName'),
      value('Password'),
      value('URL'),
      value('Notes'),
      OtpSetup.of(record)
              ?.toUri(issuer: record.title, account: value('UserName')) ??
          '',
      '0',
      _time(record.updatedAt),
      _time(record.createdAt),
    ];
  }

  static String _time(DateTime time) =>
      '${time.toUtc().toIso8601String().split('.').first.replaceAll('Z', '')}Z';

  static String _group(VaultDocument document, String? id) {
    final names = <String>[];
    final seen = <String>{};
    var at = id == null ? null : document.categoryById(id);
    while (at != null && seen.add(at.id)) {
      names.insert(0, at.name);
      final parent = at.parentId;
      at = parent == null ? null : document.categoryById(parent);
    }
    return <String>['Root', ...names].join('/');
  }
}
