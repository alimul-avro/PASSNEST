import 'dart:typed_data';

import '../autofill/domain_matcher.dart';
import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../core/security/secret_bytes.dart';
import '../core/utils/id_generator.dart';
import '../core/utils/validators.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_field.dart';
import '../domain/models/vault_record.dart';
import 'csv_format_detector.dart';
import 'csv_parser.dart';
import 'import_models.dart';

/// Staged vault mutation batch produced by [ImportService.stageImport].
class StagedImportBatch {
  const StagedImportBatch({
    required this.recordsToAdd,
    required this.recordsToUpdate,
    required this.categoriesToAdd,
    required this.summary,
  });

  final List<VaultRecord> recordsToAdd;
  final List<VaultRecord> recordsToUpdate;
  final List<VaultCategory> categoriesToAdd;
  final ImportSummary summary;
}

/// Offline browser & universal CSV import engine.
///
/// Security properties:
///  * Processes all data strictly locally in memory.
///  * Wipes raw input byte buffers once parsed.
///  * Never writes plaintext credentials to logs or temporary files.
///  * Never overwrites existing vault entries unless the user explicitly
///    chooses `DuplicateStrategy.updateExisting` or approves an individual row.
///  * Preserves existing record IDs, creation timestamps, favorites, tags and
///    unrelated custom fields when updating.
class ImportService {
  const ImportService();

  /// Parses raw CSV bytes, detects format & columns, validates every row, and
  /// classifies records against [existingVault].
  Future<ImportPreview> analyzeBytes({
    required Uint8List bytes,
    required VaultDocument existingVault,
    ImportSourceFormat? preferredHint,
    CsvColumnMapping? mappingOverride,
  }) async {
    final copy = Uint8List.fromList(bytes);
    try {
      final parsed = await CsvParser.parseBytesAsync(copy);
      return buildPreview(
        parsed: parsed,
        existingVault: existingVault,
        preferredHint: preferredHint,
        mappingOverride: mappingOverride,
      );
    } finally {
      wipeBytes(copy);
    }
  }

  /// Re-evaluates a parsed CSV with a new manual [mappingOverride] without
  /// re-reading the file from disk.
  ImportPreview buildPreview({
    required CsvParseResult parsed,
    required VaultDocument existingVault,
    ImportSourceFormat? preferredHint,
    CsvColumnMapping? mappingOverride,
  }) {
    final detected = CsvFormatDetector.detect(
      parsed.headers,
      preferredHint: preferredHint,
    );
    final mapping = mappingOverride ?? detected.mapping;

    // Index existing login records for fast O(1) duplicate lookup.
    final existingByDomainUser = <String, VaultRecord>{};
    final existingByDuplicateKey = <String, VaultRecord>{};
    for (final record in existingVault.records) {
      if (record.type != RecordType.login) {
        continue;
      }
      existingByDuplicateKey.putIfAbsent(record.duplicateKey, () => record);
      final key = _loginIdentityKey(
        website: record.valueOf('website'),
        username: record.valueOf('username'),
        email: record.field('email')?.value ?? '',
      );
      if (key != null) {
        existingByDomainUser.putIfAbsent(key, () => record);
      }
    }

    // Track intra-CSV duplicates as well so duplicate rows within the same
    // export are flagged cleanly instead of silently duplicated.
    final seenInFile = <String, String>{};
    final candidates = <ImportCandidateRow>[];

    for (final row in parsed.rows) {
      if (row.isMalformed) {
        candidates.add(ImportCandidateRow(
          lineNumber: row.lineNumber,
          title: 'Row ${row.lineNumber}',
          website: '',
          username: '',
          email: '',
          password: '',
          notes: '',
          category: '',
          status: ImportRowStatus.unimportable,
          issues: <String>[row.malformedReason ?? 'Malformed CSV row.'],
        ));
        continue;
      }

      String cell(int? idx) {
        if (idx == null || idx < 0 || idx >= row.fields.length) {
          return '';
        }
        return row.fields[idx];
      }

      final rawTitle = cell(mapping.titleIndex).trim();
      final rawWebsite = cell(mapping.websiteIndex).trim();
      final rawUsername = cell(mapping.usernameIndex).trim();
      final rawEmail = cell(mapping.emailIndex).trim();
      final rawPassword = cell(mapping.passwordIndex);
      final rawNotes = cell(mapping.notesIndex);
      final rawCategory = cell(mapping.categoryIndex).trim();

      final issues = <String>[];

      // Validate and normalize URL.
      var normalizedWebsite = '';
      if (rawWebsite.isNotEmpty) {
        final normalized = _normalizeWebsite(rawWebsite);
        if (normalized == null) {
          issues.add('Invalid website URL.');
        } else {
          normalizedWebsite = normalized;
        }
      }

      // Validate email if explicitly mapped and present.
      if (rawEmail.isNotEmpty) {
        final emailErr = Validators.email(rawEmail);
        if (emailErr != null) {
          issues.add('Invalid email format.');
        }
      }

      // Determine effective username and fallback title.
      final effectiveUsername = rawUsername.isNotEmpty ? rawUsername : rawEmail;
      var effectiveTitle = rawTitle;
      if (effectiveTitle.isEmpty && normalizedWebsite.isNotEmpty) {
        effectiveTitle = DomainMatcher.normalizeHost(normalizedWebsite) ??
            DomainMatcher.extractAndroidPackage(normalizedWebsite) ??
            normalizedWebsite;
      }
      if (effectiveTitle.isEmpty && effectiveUsername.isNotEmpty) {
        effectiveTitle = effectiveUsername;
      }
      if (effectiveTitle.length > 120) {
        effectiveTitle = effectiveTitle.substring(0, 120);
      }

      // Check for completely unimportable / empty login row.
      if (effectiveTitle.isEmpty &&
          rawPassword.isEmpty &&
          effectiveUsername.isEmpty &&
          rawWebsite.isEmpty) {
        candidates.add(ImportCandidateRow(
          lineNumber: row.lineNumber,
          title: 'Row ${row.lineNumber}',
          website: '',
          username: '',
          email: '',
          password: '',
          notes: '',
          category: '',
          status: ImportRowStatus.unimportable,
          issues: const <String>['Row contains no usable login fields.'],
        ));
        continue;
      }

      if (mapping.passwordIndex == null) {
        issues.add('No password column is mapped.');
      } else if (rawPassword.isEmpty) {
        issues.add('Password is empty.');
      }

      if (effectiveTitle.isEmpty) {
        issues.add('Missing title or website.');
      }

      if (issues.isNotEmpty) {
        final isUnimportable = mapping.passwordIndex == null ||
            (effectiveTitle.isEmpty && rawPassword.isEmpty);
        candidates.add(ImportCandidateRow(
          lineNumber: row.lineNumber,
          title:
              effectiveTitle.isEmpty ? 'Row ${row.lineNumber}' : effectiveTitle,
          website:
              normalizedWebsite.isNotEmpty ? normalizedWebsite : rawWebsite,
          username: rawUsername,
          email: rawEmail,
          password: rawPassword,
          notes: rawNotes,
          category: rawCategory,
          status: isUnimportable
              ? ImportRowStatus.unimportable
              : ImportRowStatus.invalid,
          issues: issues,
        ));
        continue;
      }

      // Check duplicates against existing vault first, then within the file.
      final idKey = _loginIdentityKey(
        website: normalizedWebsite,
        username: effectiveUsername,
        email: rawEmail,
      );
      final dupKey =
          '${RecordType.login.id}|${effectiveTitle.toLowerCase()}|${effectiveUsername.toLowerCase()}';

      final matchedExisting =
          (idKey != null ? existingByDomainUser[idKey] : null) ??
              existingByDuplicateKey[dupKey];

      if (matchedExisting != null) {
        candidates.add(ImportCandidateRow(
          lineNumber: row.lineNumber,
          title: effectiveTitle,
          website: normalizedWebsite,
          username: rawUsername,
          email: rawEmail,
          password: rawPassword,
          notes: rawNotes,
          category: rawCategory,
          status: ImportRowStatus.duplicate,
          existingRecordId: matchedExisting.id,
          existingRecordTitle: matchedExisting.title,
          issues: <String>[
            'Matches existing item "${matchedExisting.title}".',
          ],
        ));
        continue;
      }

      final fileKey = idKey ?? dupKey;
      if (seenInFile.containsKey(fileKey)) {
        candidates.add(ImportCandidateRow(
          lineNumber: row.lineNumber,
          title: effectiveTitle,
          website: normalizedWebsite,
          username: rawUsername,
          email: rawEmail,
          password: rawPassword,
          notes: rawNotes,
          category: rawCategory,
          status: ImportRowStatus.duplicate,
          existingRecordTitle: seenInFile[fileKey],
          issues: const <String>['Duplicate row within this CSV file.'],
        ));
        continue;
      }

      seenInFile[fileKey] = effectiveTitle;
      candidates.add(ImportCandidateRow(
        lineNumber: row.lineNumber,
        title: effectiveTitle,
        website: normalizedWebsite,
        username: rawUsername,
        email: rawEmail,
        password: rawPassword,
        notes: rawNotes,
        category: rawCategory,
        status: ImportRowStatus.valid,
      ));
    }

    SafeLogger.debugEvent('csv_preview_analyzed', fields: <String, Object?>{
      'count': candidates.length,
      'type': detected.format.name,
    });

    return ImportPreview(
      detectedFormat: detected.format,
      formatConfident: detected.confident,
      headers: parsed.headers,
      mapping: mapping,
      rows: candidates,
      hasBom: parsed.hasBom,
      malformedRowCount: parsed.malformedRowCount,
    );
  }

  /// Builds an atomic batch of additions/updates without mutating [existingVault].
  /// Supports cooperative cancellation so cancelled imports leave the vault
  /// completely unchanged.
  StagedImportBatch stageImport({
    required ImportPreview preview,
    required VaultDocument existingVault,
    required DuplicateStrategy duplicateStrategy,
    required String fileName,
    ImportCancellationToken? cancellationToken,
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final categoriesByLower = <String, VaultCategory>{
      for (final c in existingVault.categories) c.name.toLowerCase(): c,
    };
    final newCategories = <VaultCategory>[];
    final recordsToAdd = <VaultRecord>[];
    final updatesById = <String, VaultRecord>{};

    final existingById = <String, VaultRecord>{
      for (final r in existingVault.records) r.id: r,
    };

    String? resolveCategoryId(String rawCategory) {
      var trimmed = rawCategory.trim();
      if (trimmed.isEmpty) {
        return null;
      }
      if (trimmed.length > 40) {
        trimmed = trimmed.substring(0, 40).trim();
      }
      if (trimmed.isEmpty) {
        return null;
      }
      final key = trimmed.toLowerCase();
      final existing = categoriesByLower[key];
      if (existing != null) {
        return existing.id;
      }
      final created = VaultCategory.create(trimmed);
      categoriesByLower[key] = created;
      newCategories.add(created);
      return created.id;
    }

    var importedCount = 0;
    var updatedCount = 0;
    var skippedCount = 0;
    var failedCount = 0;

    for (final row in preview.rows) {
      if (cancellationToken != null && cancellationToken.isCancelled) {
        return StagedImportBatch(
          recordsToAdd: const <VaultRecord>[],
          recordsToUpdate: const <VaultRecord>[],
          categoriesToAdd: const <VaultCategory>[],
          summary: ImportSummary(
            sourceFormat: preview.detectedFormat,
            fileName: sanitizeFileName(fileName),
            totalDetected: preview.totalDetected,
            importedCount: 0,
            updatedCount: 0,
            skippedCount: 0,
            failedCount: 0,
            createdCategories: const <String>[],
            completedAt: timestamp,
            cancelled: true,
          ),
        );
      }

      if (row.status == ImportRowStatus.invalid ||
          row.status == ImportRowStatus.unimportable) {
        failedCount++;
        continue;
      }

      if (row.status == ImportRowStatus.duplicate) {
        final action = _resolveAction(duplicateStrategy, row.individualAction);
        switch (action) {
          case IndividualDuplicateAction.skip:
            skippedCount++;
            continue;
          case IndividualDuplicateAction.keepBoth:
            final catId = resolveCategoryId(row.category);
            recordsToAdd.add(_createLoginRecord(row, catId, timestamp));
            importedCount++;
            continue;
          case IndividualDuplicateAction.updateExisting:
            final targetId = row.existingRecordId;
            if (targetId == null) {
              // Intra-CSV duplicate with no existing vault ID: skip safely.
              skippedCount++;
              continue;
            }
            final base = updatesById[targetId] ?? existingById[targetId];
            if (base == null) {
              skippedCount++;
              continue;
            }
            final catId = row.category.isNotEmpty
                ? resolveCategoryId(row.category)
                : base.categoryId;
            updatesById[targetId] = _mergeIntoExisting(
              existing: base,
              row: row,
              categoryId: catId,
              now: timestamp,
            );
            updatedCount++;
            continue;
        }
      }

      // Valid non-duplicate row
      final catId = resolveCategoryId(row.category);
      recordsToAdd.add(_createLoginRecord(row, catId, timestamp));
      importedCount++;
    }

    SafeLogger.debugEvent('csv_import_staged', fields: <String, Object?>{
      'count': importedCount + updatedCount,
      'type': preview.detectedFormat.name,
    });

    return StagedImportBatch(
      recordsToAdd: recordsToAdd,
      recordsToUpdate: updatesById.values.toList(growable: false),
      categoriesToAdd: newCategories,
      summary: ImportSummary(
        sourceFormat: preview.detectedFormat,
        fileName: sanitizeFileName(fileName),
        totalDetected: preview.totalDetected,
        importedCount: importedCount,
        updatedCount: updatedCount,
        skippedCount: skippedCount,
        failedCount: failedCount,
        createdCategories:
            newCategories.map((c) => c.name).toList(growable: false),
        completedAt: timestamp,
      ),
    );
  }

  static IndividualDuplicateAction _resolveAction(
    DuplicateStrategy strategy,
    IndividualDuplicateAction individual,
  ) {
    switch (strategy) {
      case DuplicateStrategy.skip:
        return IndividualDuplicateAction.skip;
      case DuplicateStrategy.keepBoth:
        return IndividualDuplicateAction.keepBoth;
      case DuplicateStrategy.updateExisting:
        return IndividualDuplicateAction.updateExisting;
      case DuplicateStrategy.askIndividually:
        return individual;
    }
  }

  static VaultRecord _createLoginRecord(
    ImportCandidateRow row,
    String? categoryId,
    DateTime now,
  ) {
    final effectiveUsername =
        row.username.isNotEmpty ? row.username : row.email;
    final fields = <VaultField>[
      VaultField(
        key: 'username',
        label: 'Username',
        value: effectiveUsername,
        kind: FieldKind.text,
      ),
      VaultField(
        key: 'password',
        label: 'Password',
        value: row.password,
        kind: FieldKind.secret,
        sensitive: true,
      ),
      VaultField(
        key: 'website',
        label: 'Website',
        value: row.website,
        kind: FieldKind.url,
      ),
    ];

    // Preserve distinct email in a custom field when both username and email
    // were supplied so no user data is lost.
    if (row.email.isNotEmpty &&
        row.email.toLowerCase() != effectiveUsername.toLowerCase()) {
      fields.add(VaultField(
        key: 'email',
        label: 'Email',
        value: row.email,
        kind: FieldKind.email,
        isCustom: true,
      ));
    }

    return VaultRecord(
      id: IdGenerator.newId(),
      type: RecordType.login,
      title: row.title,
      fields: fields,
      categoryId: categoryId,
      notes: row.notes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Preserves existing record ID, createdAt, favorite, tags, and unrelated
  /// custom fields while updating credentials.
  static VaultRecord _mergeIntoExisting({
    required VaultRecord existing,
    required ImportCandidateRow row,
    required String? categoryId,
    required DateTime now,
  }) {
    final effectiveUsername =
        row.username.isNotEmpty ? row.username : row.email;
    final updatedFields = <VaultField>[];
    var hasUsername = false;
    var hasPassword = false;
    var hasWebsite = false;
    var hasEmail = false;

    for (final field in existing.fields) {
      if (field.key == 'username') {
        hasUsername = true;
        updatedFields.add(field.copyWith(
          value: effectiveUsername.isNotEmpty ? effectiveUsername : field.value,
        ));
      } else if (field.key == 'password') {
        hasPassword = true;
        updatedFields.add(field.copyWith(value: row.password));
      } else if (field.key == 'website') {
        hasWebsite = true;
        updatedFields.add(field.copyWith(
          value: row.website.isNotEmpty ? row.website : field.value,
        ));
      } else if (field.key == 'email') {
        hasEmail = true;
        updatedFields.add(field.copyWith(
          value: row.email.isNotEmpty ? row.email : field.value,
        ));
      } else {
        updatedFields.add(field);
      }
    }

    if (!hasUsername) {
      updatedFields.add(VaultField(
        key: 'username',
        label: 'Username',
        value: effectiveUsername,
        kind: FieldKind.text,
      ));
    }
    if (!hasPassword) {
      updatedFields.add(VaultField(
        key: 'password',
        label: 'Password',
        value: row.password,
        kind: FieldKind.secret,
        sensitive: true,
      ));
    }
    if (!hasWebsite) {
      updatedFields.add(VaultField(
        key: 'website',
        label: 'Website',
        value: row.website,
        kind: FieldKind.url,
      ));
    }
    if (!hasEmail &&
        row.email.isNotEmpty &&
        row.email.toLowerCase() != effectiveUsername.toLowerCase()) {
      updatedFields.add(VaultField(
        key: 'email',
        label: 'Email',
        value: row.email,
        kind: FieldKind.email,
        isCustom: true,
      ));
    }

    final mergedNotes = row.notes.isNotEmpty ? row.notes : existing.notes;

    return existing.copyWith(
      title: row.title.isNotEmpty ? row.title : existing.title,
      fields: updatedFields,
      categoryId: categoryId,
      notes: mergedNotes,
      updatedAt: now,
    );
  }

  static String? _normalizeWebsite(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    // Support Android app URIs (e.g. from Chrome/Bitwarden exports).
    final androidPkg = DomainMatcher.extractAndroidPackage(trimmed);
    if (androidPkg != null) {
      return 'android://$androidPkg';
    }
    if (RegExp(r'[\s\x00-\x1F]').hasMatch(trimmed)) {
      return null;
    }
    final candidate = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    final host = DomainMatcher.normalizeHost(candidate);
    if (host == null) {
      return null;
    }
    // Require a dot or localhost or IP address so junk strings like "mybank"
    // don't silently pass as URLs.
    if (!host.contains('.') &&
        host != 'localhost' &&
        !DomainMatcher.isIpAddress(host)) {
      return null;
    }
    return candidate;
  }

  static String? _loginIdentityKey({
    required String website,
    required String username,
    required String email,
  }) {
    final user =
        (username.trim().isNotEmpty ? username : email).trim().toLowerCase();
    final pkg = DomainMatcher.extractAndroidPackage(website);
    if (pkg != null) {
      return 'android:$pkg|$user';
    }
    final host = DomainMatcher.normalizeHost(website);
    if (host == null) {
      return null;
    }
    final reg = DomainMatcher.registrableDomain(host) ?? host;
    return 'web:$reg|$user';
  }

  /// Strips directory paths so only the file basename is kept in non-sensitive
  /// import history.
  static String sanitizeFileName(String pathOrName) {
    final idx = pathOrName.lastIndexOf(RegExp(r'[/\\]'));
    final base = idx < 0 ? pathOrName : pathOrName.substring(idx + 1);
    return base.isEmpty ? 'import.csv' : base;
  }

  /// Helper that validates a CSV file size before loading into memory.
  static void validateFileSize(int byteLength,
      {int maxBytes = 25 * 1024 * 1024}) {
    if (byteLength <= 0) {
      throw const ValidationException('The selected CSV file is empty.');
    }
    if (byteLength > maxBytes) {
      throw const ValidationException(
        'The selected CSV file exceeds the 25 MB safety limit. Split it into smaller files.',
      );
    }
  }
}
