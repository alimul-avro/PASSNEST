import '../generator/password_strength.dart';
import '../models/record_type.dart';
import '../models/vault_record.dart';

enum HealthProblem {
  leaked('Found in a data breach'),
  reused('Used more than once'),
  weak('Weak'),
  expired('Expired'),
  expiresSoon('Expires within 30 days'),
  old('Not changed for two years');

  const HealthProblem(this.label);

  final String label;
}

/// Finds passwords that should be changed. Everything here runs on the device.
class VaultHealth {
  const VaultHealth(this.problems);

  /// Only items that have a problem, the worst ones first.
  final Map<VaultRecord, Set<HealthProblem>> problems;

  static VaultHealth of(List<VaultRecord> records,
      {Set<String> leaked = const <String>{}, DateTime? now}) {
    final at = (now ?? DateTime.now()).toUtc();
    final uses = <String, int>{};
    for (final record in records) {
      final secret = passwordOf(record);
      if (secret != null) {
        uses[secret] = (uses[secret] ?? 0) + 1;
      }
    }
    final found = <VaultRecord, Set<HealthProblem>>{};
    for (final record in records) {
      final secret = passwordOf(record);
      final expires = record.expiresAt;
      final problems = <HealthProblem>{
        if (secret != null) ...<HealthProblem>{
          if (leaked.contains(record.id)) HealthProblem.leaked,
          if (uses[secret]! > 1) HealthProblem.reused,
          if (PasswordStrength.evaluate(secret).score < 0.5) HealthProblem.weak,
          if (at.difference(passwordSince(record)).inDays > 730)
            HealthProblem.old,
        },
        if (expires != null && expires.isBefore(at))
          HealthProblem.expired
        else if (expires != null && expires.difference(at).inDays < 30)
          HealthProblem.expiresSoon,
      };
      if (problems.isNotEmpty) {
        found[record] = problems;
      }
    }
    int rank(Set<HealthProblem> set) =>
        set.fold(0, (sum, problem) => sum | 32 >> problem.index);
    final sorted = found.entries.toList()
      ..sort((a, b) => rank(b.value).compareTo(rank(a.value)));
    return VaultHealth(
        Map<VaultRecord, Set<HealthProblem>>.fromEntries(sorted));
  }

  int count(HealthProblem problem) =>
      problems.values.where((set) => set.contains(problem)).length;

  static String? passwordOf(VaultRecord record) =>
      record.type == RecordType.login || record.type == RecordType.wifi
          ? record.primarySecret
          : null;

  /// When the current password was set, as far as the history tells.
  static DateTime passwordSince(VaultRecord record) {
    final password = passwordOf(record);
    var since = record.updatedAt;
    for (final version in record.history.reversed) {
      if (passwordOf(version) != password) {
        return since;
      }
      since = version.updatedAt;
    }
    return record.history.isEmpty ? record.createdAt : since;
  }
}
