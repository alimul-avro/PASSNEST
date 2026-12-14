import 'package:flutter/foundation.dart';

import 'csv_format_detector.dart';

/// How duplicates are resolved during import.
enum DuplicateStrategy {
  skip,
  keepBoth,
  updateExisting,
  askIndividually;

  String get label {
    switch (this) {
      case DuplicateStrategy.skip:
        return 'Skip duplicates';
      case DuplicateStrategy.keepBoth:
        return 'Keep both entries';
      case DuplicateStrategy.updateExisting:
        return 'Update existing entries';
      case DuplicateStrategy.askIndividually:
        return 'Ask individually';
    }
  }

  String get description {
    switch (this) {
      case DuplicateStrategy.skip:
        return 'Leave existing vault items untouched and skip matching imported rows.';
      case DuplicateStrategy.keepBoth:
        return 'Import duplicates as new entries alongside existing items.';
      case DuplicateStrategy.updateExisting:
        return 'Update existing items with imported values while preserving their vault ID and history.';
      case DuplicateStrategy.askIndividually:
        return 'Choose skip, keep both, or update for each duplicate item in the preview.';
    }
  }
}

/// Per-row resolution when [DuplicateStrategy.askIndividually] is active.
enum IndividualDuplicateAction {
  skip,
  keepBoth,
  updateExisting;

  String get label {
    switch (this) {
      case IndividualDuplicateAction.skip:
        return 'Skip';
      case IndividualDuplicateAction.keepBoth:
        return 'Keep both';
      case IndividualDuplicateAction.updateExisting:
        return 'Update';
    }
  }
}

/// Classification of a single row in the import preview.
enum ImportRowStatus {
  valid,
  duplicate,
  invalid,
  unimportable;

  String get label {
    switch (this) {
      case ImportRowStatus.valid:
        return 'Valid';
      case ImportRowStatus.duplicate:
        return 'Duplicate';
      case ImportRowStatus.invalid:
        return 'Invalid / incomplete';
      case ImportRowStatus.unimportable:
        return 'Cannot import';
    }
  }
}

/// A single mapped row ready for preview and optional import.
class ImportCandidateRow {
  ImportCandidateRow({
    required this.lineNumber,
    required this.title,
    required this.website,
    required this.username,
    required this.email,
    required this.password,
    required this.notes,
    required this.category,
    required this.status,
    this.issues = const <String>[],
    this.existingRecordId,
    this.existingRecordTitle,
    this.individualAction = IndividualDuplicateAction.skip,
  });

  final int lineNumber;
  final String title;
  final String website;
  final String username;
  final String email;
  final String password;
  final String notes;
  final String category;
  final ImportRowStatus status;
  final List<String> issues;
  final String? existingRecordId;
  final String? existingRecordTitle;
  IndividualDuplicateAction individualAction;

  String get primaryIdentifier =>
      username.isNotEmpty ? username : (email.isNotEmpty ? email : '—');
}

/// Analysis output displayed in the import preview screen.
class ImportPreview {
  const ImportPreview({
    required this.detectedFormat,
    required this.formatConfident,
    required this.headers,
    required this.mapping,
    required this.rows,
    required this.hasBom,
    required this.malformedRowCount,
  });

  final ImportSourceFormat detectedFormat;
  final bool formatConfident;
  final List<String> headers;
  final CsvColumnMapping mapping;
  final List<ImportCandidateRow> rows;
  final bool hasBom;
  final int malformedRowCount;

  int get totalDetected => rows.length;
  int get validCount =>
      rows.where((r) => r.status == ImportRowStatus.valid).length;
  int get duplicateCount =>
      rows.where((r) => r.status == ImportRowStatus.duplicate).length;
  int get invalidCount =>
      rows.where((r) => r.status == ImportRowStatus.invalid).length;
  int get unimportableCount =>
      rows.where((r) => r.status == ImportRowStatus.unimportable).length;
}

/// Detailed summary presented after an import finishes.
@immutable
class ImportSummary {
  const ImportSummary({
    required this.sourceFormat,
    required this.fileName,
    required this.totalDetected,
    required this.importedCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.failedCount,
    required this.createdCategories,
    required this.completedAt,
    this.cancelled = false,
  });

  final ImportSourceFormat sourceFormat;
  final String fileName;
  final int totalDetected;
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final int failedCount;
  final List<String> createdCategories;
  final DateTime completedAt;
  final bool cancelled;
}

/// Non-sensitive import audit record stored in preferences for Import History.
/// Deliberately contains ZERO credentials, usernames, URLs, or full local paths.
@immutable
class ImportHistoryEntry {
  const ImportHistoryEntry({
    required this.id,
    required this.timestamp,
    required this.sourceLabel,
    required this.fileName,
    required this.totalDetected,
    required this.importedCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.failedCount,
  });

  final String id;
  final DateTime timestamp;
  final String sourceLabel;
  final String fileName;
  final int totalDetected;
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final int failedCount;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'sourceLabel': sourceLabel,
        'fileName': fileName,
        'totalDetected': totalDetected,
        'importedCount': importedCount,
        'updatedCount': updatedCount,
        'skippedCount': skippedCount,
        'failedCount': failedCount,
      };

  static ImportHistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final ts = DateTime.tryParse(raw['timestamp']?.toString() ?? '')?.toUtc();
    if (ts == null) {
      return null;
    }
    int intOf(String key) => raw[key] is int ? raw[key] as int : 0;
    return ImportHistoryEntry(
      id: raw['id']?.toString() ?? ts.millisecondsSinceEpoch.toString(),
      timestamp: ts,
      sourceLabel: raw['sourceLabel']?.toString() ?? 'CSV Import',
      fileName: raw['fileName']?.toString() ?? 'import.csv',
      totalDetected: intOf('totalDetected'),
      importedCount: intOf('importedCount'),
      updatedCount: intOf('updatedCount'),
      skippedCount: intOf('skippedCount'),
      failedCount: intOf('failedCount'),
    );
  }
}

/// Cooperative cancellation token for long-running or user-cancelled imports.
class ImportCancellationToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}
