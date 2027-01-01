import 'package:flutter/foundation.dart';

import '../domain/models/vault_record.dart';
import '../domain/otp/otp_setup.dart';
import '../domain/passkeys/passkey.dart';

/// Platform-neutral description of a credential autofill query.
@immutable
class AutofillQuery {
  const AutofillQuery({
    this.url,
    this.webDomain,
    this.androidPackage,
  });

  final String? url;
  final String? webDomain;
  final String? androidPackage;

  /// Effective web target string (prefers explicit URL, falls back to webDomain).
  String? get effectiveWebTarget {
    final u = url?.trim();
    if (u != null && u.isNotEmpty) {
      return u;
    }
    final d = webDomain?.trim();
    if (d != null && d.isNotEmpty) {
      return d;
    }
    return null;
  }

  bool get isEmpty =>
      effectiveWebTarget == null &&
      (androidPackage == null || androidPackage!.trim().isEmpty);
}

enum AutofillMatchType {
  exactHost,
  exactPackage,
  equivalentWww,
  subdomain,
  sameRegistrableDomain,
  knownAppDomain;

  String get label {
    switch (this) {
      case AutofillMatchType.exactHost:
        return 'Exact domain match';
      case AutofillMatchType.exactPackage:
        return 'Exact app match';
      case AutofillMatchType.equivalentWww:
        return 'Domain match';
      case AutofillMatchType.subdomain:
        return 'Subdomain match';
      case AutofillMatchType.sameRegistrableDomain:
        return 'Related site match';
      case AutofillMatchType.knownAppDomain:
        return 'App-to-site match';
    }
  }

  int get score {
    switch (this) {
      case AutofillMatchType.exactHost:
        return 100;
      case AutofillMatchType.exactPackage:
        return 98;
      case AutofillMatchType.equivalentWww:
        return 90;
      case AutofillMatchType.subdomain:
        return 75;
      case AutofillMatchType.sameRegistrableDomain:
        return 60;
      case AutofillMatchType.knownAppDomain:
        return 55;
    }
  }
}

/// A matched login record with match metadata.
@immutable
class AutofillMatch {
  const AutofillMatch({
    required this.record,
    required this.matchType,
    required this.matchedTarget,
  });

  final VaultRecord record;
  final AutofillMatchType matchType;
  final String matchedTarget;

  String get username => record.valueOf('username').trim();

  String get email {
    final emailField = record.field('email')?.value.trim() ?? '';
    if (emailField.isNotEmpty) {
      return emailField;
    }
    final u = username;
    return u.contains('@') ? u : '';
  }

  String get displayAccount {
    if (username.isNotEmpty) {
      return username;
    }
    if (email.isNotEmpty) {
      return email;
    }
    return 'Saved login';
  }

  String get password => record.valueOf('password');
  String get website => record.valueOf('website').trim();

  /// Non-secret summary safe to display in pickers and send in `list_matches`.
  /// Deliberately omits the password.
  Map<String, Object?> toSummaryJson() => <String, Object?>{
        'id': record.id,
        'title': record.title,
        'username': username,
        'email': email,
        'website': website,
        'matchedTarget': matchedTarget,
        'matchType': matchType.name,
        'matchLabel': matchType.label,
        'favorite': record.favorite,
        'hasPassword': password.isNotEmpty,
        'hasCode': (OtpSetup.of(record)?.type ?? OtpType.hotp) != OtpType.hotp,
        'hasPasskey': Passkey.of(record) != null,
      };
}

/// Single credential payload returned ONLY after the user explicitly selects
/// a matched account for a verified target.
@immutable
class AutofillCredential {
  const AutofillCredential({
    required this.recordId,
    required this.title,
    required this.username,
    required this.email,
    required this.password,
    required this.matchedTarget,
    this.otp = '',
  });

  final String recordId;
  final String title;
  final String username;
  final String email;
  final String password;
  final String matchedTarget;

  /// The one-time code of this moment, or an empty text.
  final String otp;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': recordId,
        'title': title,
        'username': username,
        'email': email,
        'password': password,
        'matchedTarget': matchedTarget,
      };
}
