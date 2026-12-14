import 'package:flutter/foundation.dart';

/// Recognized browser and password-manager CSV formats.
enum ImportSourceFormat {
  chrome,
  edge,
  firefox,
  brave,
  opera,
  bitwarden,
  onePassword,
  keepass,
  lastPass,
  dashlane,
  genericCsv;

  String get label {
    switch (this) {
      case ImportSourceFormat.chrome:
        return 'Google Chrome';
      case ImportSourceFormat.edge:
        return 'Microsoft Edge';
      case ImportSourceFormat.firefox:
        return 'Mozilla Firefox';
      case ImportSourceFormat.brave:
        return 'Brave Browser';
      case ImportSourceFormat.opera:
        return 'Opera';
      case ImportSourceFormat.bitwarden:
        return 'Bitwarden';
      case ImportSourceFormat.onePassword:
        return '1Password';
      case ImportSourceFormat.keepass:
        return 'KeePass / KeePassXC';
      case ImportSourceFormat.lastPass:
        return 'LastPass';
      case ImportSourceFormat.dashlane:
        return 'Dashlane';
      case ImportSourceFormat.genericCsv:
        return 'Generic CSV';
    }
  }

  bool get isBrowser =>
      this == ImportSourceFormat.chrome ||
      this == ImportSourceFormat.edge ||
      this == ImportSourceFormat.firefox ||
      this == ImportSourceFormat.brave ||
      this == ImportSourceFormat.opera;
}

/// Target PASSNEST fields for CSV column mapping.
enum ImportTargetField {
  title,
  website,
  username,
  email,
  password,
  notes,
  category;

  String get label {
    switch (this) {
      case ImportTargetField.title:
        return 'Title';
      case ImportTargetField.website:
        return 'Website';
      case ImportTargetField.username:
        return 'Username';
      case ImportTargetField.email:
        return 'Email';
      case ImportTargetField.password:
        return 'Password';
      case ImportTargetField.notes:
        return 'Notes';
      case ImportTargetField.category:
        return 'Category';
    }
  }

  bool get isRecommended =>
      this == ImportTargetField.website ||
      this == ImportTargetField.username ||
      this == ImportTargetField.password;
}

/// Maps each PASSNEST [ImportTargetField] to a 0-based CSV column index
/// (or `null` if unmapped).
@immutable
class CsvColumnMapping {
  const CsvColumnMapping({
    this.titleIndex,
    this.websiteIndex,
    this.usernameIndex,
    this.emailIndex,
    this.passwordIndex,
    this.notesIndex,
    this.categoryIndex,
  });

  final int? titleIndex;
  final int? websiteIndex;
  final int? usernameIndex;
  final int? emailIndex;
  final int? passwordIndex;
  final int? notesIndex;
  final int? categoryIndex;

  int? indexFor(ImportTargetField field) {
    switch (field) {
      case ImportTargetField.title:
        return titleIndex;
      case ImportTargetField.website:
        return websiteIndex;
      case ImportTargetField.username:
        return usernameIndex;
      case ImportTargetField.email:
        return emailIndex;
      case ImportTargetField.password:
        return passwordIndex;
      case ImportTargetField.notes:
        return notesIndex;
      case ImportTargetField.category:
        return categoryIndex;
    }
  }

  CsvColumnMapping withField(ImportTargetField field, int? columnIndex) {
    return CsvColumnMapping(
      titleIndex: field == ImportTargetField.title ? columnIndex : titleIndex,
      websiteIndex:
          field == ImportTargetField.website ? columnIndex : websiteIndex,
      usernameIndex:
          field == ImportTargetField.username ? columnIndex : usernameIndex,
      emailIndex: field == ImportTargetField.email ? columnIndex : emailIndex,
      passwordIndex:
          field == ImportTargetField.password ? columnIndex : passwordIndex,
      notesIndex: field == ImportTargetField.notes ? columnIndex : notesIndex,
      categoryIndex:
          field == ImportTargetField.category ? columnIndex : categoryIndex,
    );
  }

  bool get hasMinimumMapping => passwordIndex != null;
}

@immutable
class CsvFormatDetectionResult {
  const CsvFormatDetectionResult({
    required this.format,
    required this.mapping,
    required this.confident,
  });

  final ImportSourceFormat format;
  final CsvColumnMapping mapping;
  final bool confident;
}

/// Detects browser and password-manager CSV layouts purely from column header
/// names, never assuming fixed column ordering.
class CsvFormatDetector {
  const CsvFormatDetector._();

  static String _norm(String header) =>
      header.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');

  static CsvFormatDetectionResult detect(
    List<String> headers, {
    ImportSourceFormat? preferredHint,
  }) {
    final normalized = headers.map(_norm).toList(growable: false);
    final headerSet = normalized.toSet();

    int? findFirst(List<String> candidates) {
      for (final candidate in candidates) {
        final idx = normalized.indexOf(candidate);
        if (idx >= 0) {
          return idx;
        }
      }
      return null;
    }

    // 1. Identify specific well-known formats by signature headers.
    ImportSourceFormat format;
    var confident = true;

    if (headerSet.contains('login_uri') &&
        headerSet.contains('login_password')) {
      format = ImportSourceFormat.bitwarden;
    } else if (headerSet.contains('httprealm') ||
        headerSet.contains('formactionorigin') ||
        headerSet.contains('timepasswordchanged')) {
      format = ImportSourceFormat.firefox;
    } else if (headerSet.contains('grouping') && headerSet.contains('extra')) {
      format = ImportSourceFormat.lastPass;
    } else if (headerSet.contains('username2') &&
        headerSet.contains('otpsecret')) {
      format = ImportSourceFormat.dashlane;
    } else if ((headerSet.contains('group') &&
            headerSet.contains('title') &&
            headerSet.contains('url')) ||
        (headerSet.contains('login_name') && headerSet.contains('web_site'))) {
      format = ImportSourceFormat.keepass;
    } else if (headerSet.contains('name') &&
        headerSet.contains('url') &&
        headerSet.contains('username') &&
        headerSet.contains('password')) {
      // Chromium-family CSV format (Chrome, Edge, Brave, Opera share identical
      // `name,url,username,password[,note]` columns). Honor the user's selected
      // browser hint when provided, defaulting to Chrome.
      if (preferredHint != null &&
          (preferredHint == ImportSourceFormat.chrome ||
              preferredHint == ImportSourceFormat.edge ||
              preferredHint == ImportSourceFormat.brave ||
              preferredHint == ImportSourceFormat.opera)) {
        format = preferredHint;
      } else {
        format = ImportSourceFormat.chrome;
      }
    } else if (headerSet.contains('title') &&
        (headerSet.contains('website') || headerSet.contains('url')) &&
        headerSet.contains('password')) {
      format = ImportSourceFormat.onePassword;
    } else {
      format = preferredHint ?? ImportSourceFormat.genericCsv;
      confident = false;
    }

    // 2. Map headers regardless of column order.
    final mapping = CsvColumnMapping(
      titleIndex: findFirst(const <String>[
        'name',
        'title',
        'account',
        'site_name',
        'service',
        'website_name',
        'label',
      ]),
      websiteIndex: findFirst(const <String>[
        'url',
        'login_uri',
        'website',
        'web_site',
        'uri',
        'origin',
        'hostname',
        'domain',
        'site',
        'address',
      ]),
      usernameIndex: findFirst(const <String>[
        'username',
        'login_username',
        'login_name',
        'login',
        'user',
        'user_name',
        'userid',
        'account_name',
      ]),
      emailIndex: findFirst(const <String>[
        'email',
        'e_mail',
        'email_address',
        'mail',
        'username2',
      ]),
      passwordIndex: findFirst(const <String>[
        'password',
        'login_password',
        'secret',
        'pass',
        'passwd',
      ]),
      notesIndex: findFirst(const <String>[
        'notes',
        'note',
        'extra',
        'comments',
        'comment',
        'description',
        'memo',
      ]),
      categoryIndex: findFirst(const <String>[
        'category',
        'folder',
        'group',
        'grouping',
        'collection',
        'tags',
      ]),
    );

    if (!mapping.hasMinimumMapping) {
      confident = false;
    }

    return CsvFormatDetectionResult(
      format: format,
      mapping: mapping,
      confident: confident,
    );
  }
}
