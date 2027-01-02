import '../application/vault_controller.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_record.dart';
import 'autofill_matcher.dart';
import 'autofill_models.dart';

enum LoginState { known, changed, isNew }

/// Saves logins that the person typed into a website or an app.
class LoginSaver {
  const LoginSaver._();

  /// Whether the vault has this login, and which one to change if not.
  static ({LoginState state, VaultRecord? record}) check({
    required AutofillQuery query,
    required Iterable<VaultRecord> records,
    required String username,
    required String password,
  }) {
    final name = username.trim().toLowerCase();
    final same = <VaultRecord>[
      for (final match
          in AutofillMatcher.findMatches(query: query, records: records))
        if (name.isEmpty ||
            match.username.toLowerCase() == name ||
            match.email.toLowerCase() == name)
          match.record,
    ];
    for (final record in same) {
      if (AutofillMatcher.credentialOf(record, records, '').password ==
          password) {
        return (state: LoginState.known, record: record);
      }
    }
    // Without a user name it is only clear which login changed when there is
    // a single one.
    return same.isEmpty || name.isEmpty && same.length > 1
        ? (state: LoginState.isNew, record: null)
        : (state: LoginState.changed, record: same.first);
  }

  static Future<void> add(
    VaultController vault, {
    required String title,
    required String website,
    required String username,
    required String password,
  }) =>
      vault.addRecord(VaultRecord.create(type: RecordType.login, title: title)
          .withFieldValue('username', username.trim())
          .withFieldValue('password', password)
          .withFieldValue('website', website));

  /// The old password stays in the history of the login.
  static Future<void> update(
          VaultController vault, VaultRecord record, String password) =>
      vault.updateRecord(record.withFieldValue('password', password));
}
