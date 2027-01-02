import '../domain/models/record_type.dart';
import '../domain/models/vault_record.dart';
import '../domain/otp/otp_setup.dart';
import '../kdbx/field_references.dart';
import 'autofill_models.dart';
import 'domain_matcher.dart';

/// Shared credential-matching engine for Android Autofill and Windows Browser
/// Autofill.
///
/// Only matches `RecordType.login` entries. Never returns credentials for
/// unrelated or lookalike domains, and ranks matches deterministically:
/// exact host/package > www-equivalent > subdomain > same site > known app map,
/// breaking ties by favorite flag, updatedAt descending, then title.
class AutofillMatcher {
  const AutofillMatcher._();

  static List<AutofillMatch> findMatches({
    required AutofillQuery query,
    required Iterable<VaultRecord> records,
  }) {
    if (query.isEmpty) {
      return const <AutofillMatch>[];
    }

    final webTarget = query.effectiveWebTarget;
    final targetHost =
        webTarget == null ? null : DomainMatcher.normalizeHost(webTarget);
    final targetPackage = query.androidPackage?.trim();
    final hasValidPackage = targetPackage != null &&
        targetPackage.isNotEmpty &&
        DomainMatcher.isValidAndroidPackage(targetPackage);

    // If caller supplied a web target that failed normalization (e.g.
    // `javascript:`, `chrome://`, malformed host) and has no valid Android
    // package, return nothing.
    if (targetHost == null && !hasValidPackage) {
      return const <AutofillMatch>[];
    }

    final knownDomains = hasValidPackage
        ? (DomainMatcher.wellKnownAndroidPackages[targetPackage] ??
            const <String>[])
        : const <String>[];

    final results = <AutofillMatch>[];

    for (final record in records) {
      if (record.type != RecordType.login) {
        continue;
      }

      // Skip records that have neither username nor email nor password.
      final hasUsername = record.valueOf('username').trim().isNotEmpty;
      final hasEmail = (record.field('email')?.value.trim() ?? '').isNotEmpty;
      final hasPassword = record.valueOf('password').isNotEmpty;
      if (!hasUsername && !hasEmail && !hasPassword) {
        continue;
      }

      final match = _evaluateRecord(
        record: record,
        targetHost: targetHost,
        targetPackage: hasValidPackage ? targetPackage : null,
        knownDomains: knownDomains,
      );
      if (match != null) {
        results.add(match);
      }
    }

    results.sort((a, b) {
      final scoreCmp = b.matchType.score.compareTo(a.matchType.score);
      if (scoreCmp != 0) {
        return scoreCmp;
      }
      if (a.record.favorite != b.record.favorite) {
        return a.record.favorite ? -1 : 1;
      }
      final timeCmp = b.record.updatedAt.compareTo(a.record.updatedAt);
      if (timeCmp != 0) {
        return timeCmp;
      }
      return a.record.title
          .toLowerCase()
          .compareTo(b.record.title.toLowerCase());
    });

    return results;
  }

  /// Verifies that [record] is genuinely authorized for [query] before
  /// releasing its password. Prevents a compromised or buggy caller from
  /// requesting an arbitrary record ID for an unrelated domain.
  static AutofillCredential? resolveCredential({
    required String recordId,
    required AutofillQuery query,
    required Iterable<VaultRecord> records,
  }) {
    final matches = findMatches(query: query, records: records);
    for (final match in matches) {
      if (match.record.id == recordId) {
        return credentialOf(match.record, records, match.matchedTarget);
      }
    }
    return null;
  }

  /// The values to fill in, with references to other items replaced.
  static AutofillCredential credentialOf(
      VaultRecord record, Iterable<VaultRecord> records, String target) {
    String value(String key) =>
        FieldReferences.resolve(record.valueOf(key), records);
    final username = value('username').trim();
    final email = value('email').trim();
    return AutofillCredential(
      recordId: record.id,
      title: record.title,
      username: username,
      email: email.isNotEmpty
          ? email
          : username.contains('@')
              ? username
              : '',
      password: value('password'),
      matchedTarget: target,
      otp: codeOf(record),
    );
  }

  /// The one-time code of this moment. Codes that count up are left out,
  /// because each look at one uses it up.
  static String codeOf(VaultRecord record) {
    final setup = OtpSetup.of(record);
    return setup == null || setup.type == OtpType.hotp
        ? ''
        : setup.codeAt(DateTime.now());
  }

  static AutofillMatch? _evaluateRecord({
    required VaultRecord record,
    required String? targetHost,
    required String? targetPackage,
    required List<String> knownDomains,
  }) {
    final candidateUrls = _extractUrls(record);
    final candidatePackages = _extractPackages(record);

    AutofillMatch? best;

    void consider(AutofillMatchType type, String matchedTarget) {
      if (best == null || type.score > best!.matchType.score) {
        best = AutofillMatch(
          record: record,
          matchType: type,
          matchedTarget: matchedTarget,
        );
      }
    }

    // 1. Web domain matching
    if (targetHost != null) {
      for (final rawUrl in candidateUrls) {
        final kind = DomainMatcher.matchHost(
          targetHost: targetHost,
          savedUrl: rawUrl,
        );
        switch (kind) {
          case HostMatchKind.exactHost:
            consider(AutofillMatchType.exactHost, targetHost);
          case HostMatchKind.equivalentWww:
            consider(AutofillMatchType.equivalentWww, targetHost);
          case HostMatchKind.subdomain:
            consider(AutofillMatchType.subdomain, targetHost);
          case HostMatchKind.sameRegistrableDomain:
            consider(AutofillMatchType.sameRegistrableDomain, targetHost);
          case HostMatchKind.none:
            break;
        }
      }
    }

    // 2. Android package matching
    if (targetPackage != null) {
      for (final pkg in candidatePackages) {
        if (pkg == targetPackage) {
          consider(AutofillMatchType.exactPackage, targetPackage);
        }
      }
      // If no web target was provided (native Android app), match curated
      // official app-to-domain associations.
      if (targetHost == null && knownDomains.isNotEmpty) {
        for (final knownDomain in knownDomains) {
          for (final rawUrl in candidateUrls) {
            final kind = DomainMatcher.matchHost(
              targetHost: knownDomain,
              savedUrl: rawUrl,
            );
            if (kind.isMatch) {
              consider(AutofillMatchType.knownAppDomain, knownDomain);
            }
          }
        }
      }
    }

    return best;
  }

  static List<String> _extractUrls(VaultRecord record) {
    final urls = <String>[];
    final primary = record.valueOf('website').trim();
    if (primary.isNotEmpty) {
      urls.add(primary);
    }
    for (final field in record.fields) {
      if (field.key == 'website' || field.isSecret) {
        continue;
      }
      final val = field.value.trim();
      if (val.isEmpty) {
        continue;
      }
      final lowerLabel = field.label.toLowerCase();
      if (field.kind.name == 'url' ||
          lowerLabel.contains('url') ||
          lowerLabel.contains('website') ||
          lowerLabel.contains('uri')) {
        urls.add(val);
      }
    }
    return urls;
  }

  static List<String> _extractPackages(VaultRecord record) {
    final packages = <String>[];
    final primary = record.valueOf('website').trim();
    final fromPrimary = DomainMatcher.extractAndroidPackage(primary);
    if (fromPrimary != null) {
      packages.add(fromPrimary);
    }
    for (final field in record.fields) {
      if (field.isSecret) {
        continue;
      }
      final val = field.value.trim();
      if (val.isEmpty) {
        continue;
      }
      final fromUri = DomainMatcher.extractAndroidPackage(val);
      if (fromUri != null) {
        packages.add(fromUri);
        continue;
      }
      final lowerKey = field.key.toLowerCase();
      final lowerLabel = field.label.toLowerCase();
      if (lowerKey == 'androidpackage' ||
          lowerKey == 'package' ||
          lowerLabel.contains('android') && lowerLabel.contains('package') ||
          lowerLabel == 'app id') {
        if (DomainMatcher.isValidAndroidPackage(val)) {
          packages.add(val);
        }
      }
    }
    return packages;
  }
}
