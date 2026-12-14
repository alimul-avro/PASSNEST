import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_record.dart';
import '../domain/vault/vault_query.dart';
import 'vault_session.dart';

/// Mutations and queries over the unlocked vault.
///
/// Every mutation updates the in-memory document, notifies the UI, and then
/// persists. Persistence is serialized through a queue so rapid edits can never
/// interleave two writes and produce a stale file.
class VaultController extends ChangeNotifier {
  VaultController({required VaultSession session}) : _session = session {
    _session.addListener(_onSessionChanged);
  }

  final VaultSession _session;
  Future<void> _writeQueue = Future<void>.value();
  Object? _lastSaveError;

  Object? get lastSaveError => _lastSaveError;
  VaultSession get session => _session;

  VaultDocument get document => _session.requireDocument();

  List<VaultRecord> get records => document.records;

  bool get isUnlocked => _session.isUnlocked;

  void _onSessionChanged() {
    notifyListeners();
  }

  Future<void> _save() async {
    final previous = _writeQueue;
    final completer = Completer<void>();
    _writeQueue = completer.future;
    try {
      await previous;
    } catch (_) {
      // A previous failure must not block later writes.
    }
    try {
      await _session.persist();
      _lastSaveError = null;
      completer.complete();
    } catch (error) {
      _lastSaveError = error;
      completer.complete();
      notifyListeners();
      rethrow;
    }
  }

  List<VaultRecord> applyQuery(VaultQuery query) =>
      query.apply(document.records, categoryNames: document.categoryNames);

  List<VaultRecord> get recentlyUpdated => document.recentlyUpdated;

  VaultDocumentStats get stats => document.stats;

  int countForType(RecordType type) => document.countForType(type);

  int countForCategory(String id) => document.countForCategory(id);

  VaultRecord? recordById(String id) => document.recordById(id);

  /// Records that would look like duplicates of [candidate] (same type, same
  /// title, same non-secret identifier), excluding the candidate itself.
  List<VaultRecord> duplicatesOf(VaultRecord candidate) {
    return document.records
        .where((record) =>
            record.id != candidate.id &&
            record.duplicateKey == candidate.duplicateKey)
        .toList(growable: false);
  }

  Future<void> addRecord(VaultRecord record) async {
    document.records.add(record);
    notifyListeners();
    await _save();
  }

  Future<void> updateRecord(VaultRecord updated) async {
    final index = document.records.indexWhere((item) => item.id == updated.id);
    if (index < 0) {
      throw const ValidationException(
          'That item no longer exists. It may have been deleted.');
    }
    document.records[index] = updated;
    notifyListeners();
    await _save();
  }

  Future<void> deleteRecord(String id) async {
    final before = document.records.length;
    document.records.removeWhere((item) => item.id == id);
    if (document.records.length == before) {
      throw const ValidationException('That item no longer exists.');
    }
    notifyListeners();
    await _save();
  }

  Future<void> toggleFavorite(String id) async {
    final index = document.records.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw const ValidationException('That item no longer exists.');
    }
    final record = document.records[index];
    document.records[index] = record.copyWith(
      favorite: !record.favorite,
      updatedAt: DateTime.now().toUtc(),
    );
    notifyListeners();
    await _save();
  }

  Future<VaultCategory> addCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Give the category a name.');
    }
    if (trimmed.length > 40) {
      throw const ValidationException(
          'Keep category names under 40 characters.');
    }
    final exists = document.categories.any(
        (category) => category.name.toLowerCase() == trimmed.toLowerCase());
    if (exists) {
      throw ValidationException('A category named "$trimmed" already exists.');
    }
    final category = VaultCategory.create(trimmed);
    document.categories.add(category);
    notifyListeners();
    await _save();
    return category;
  }

  Future<void> renameCategory(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Give the category a name.');
    }
    final index =
        document.categories.indexWhere((category) => category.id == id);
    if (index < 0) {
      throw const ValidationException('That category no longer exists.');
    }
    final clash = document.categories.any((category) =>
        category.id != id &&
        category.name.toLowerCase() == trimmed.toLowerCase());
    if (clash) {
      throw const ValidationException(
          'A category with that name already exists.');
    }
    document.categories[index] =
        document.categories[index].copyWith(name: trimmed);
    notifyListeners();
    await _save();
  }

  /// Deletes a category. Records are kept and simply become uncategorized, so
  /// deleting a category can never delete a password.
  Future<void> deleteCategory(String id) async {
    document.categories.removeWhere((category) => category.id == id);
    for (var i = 0; i < document.records.length; i++) {
      final record = document.records[i];
      if (record.categoryId == id) {
        document.records[i] = record.copyWith(clearCategory: true);
      }
    }
    notifyListeners();
    await _save();
  }

  Future<void> assignCategory(String recordId, String? categoryId) async {
    final index = document.records.indexWhere((item) => item.id == recordId);
    if (index < 0) {
      throw const ValidationException('That item no longer exists.');
    }
    document.records[index] = document.records[index].copyWith(
      categoryId: categoryId,
      clearCategory: categoryId == null,
    );
    notifyListeners();
    await _save();
  }

  /// Atomically applies a staged import batch (new categories, new records,
  /// and updated records) in a single encrypted vault save. If persistence
  /// fails, the in-memory document is rolled back so an interrupted import
  /// never corrupts the vault.
  Future<void> applyImportBatch({
    required List<VaultCategory> categoriesToAdd,
    required List<VaultRecord> recordsToAdd,
    required List<VaultRecord> recordsToUpdate,
  }) async {
    if (categoriesToAdd.isEmpty &&
        recordsToAdd.isEmpty &&
        recordsToUpdate.isEmpty) {
      return;
    }
    final previousRecords = List<VaultRecord>.from(document.records);
    final previousCategories = List<VaultCategory>.from(document.categories);

    try {
      for (final category in categoriesToAdd) {
        final exists = document.categories.any(
          (c) =>
              c.id == category.id ||
              c.name.toLowerCase() == category.name.toLowerCase(),
        );
        if (!exists) {
          document.categories.add(category);
        }
      }
      for (final updated in recordsToUpdate) {
        final index =
            document.records.indexWhere((item) => item.id == updated.id);
        if (index >= 0) {
          document.records[index] = updated;
        }
      }
      document.records.addAll(recordsToAdd);
      notifyListeners();
      await _save();
    } catch (_) {
      document.records
        ..clear()
        ..addAll(previousRecords);
      document.categories
        ..clear()
        ..addAll(previousCategories);
      notifyListeners();
      rethrow;
    }
  }

  /// Replaces the whole vault after a confirmed restore.
  Future<void> restoreDocument(VaultDocument restored) async {
    await _session.replaceDocument(restored);
    notifyListeners();
  }

  /// Wipes the vault and returns the app to first-run setup.
  Future<void> deleteVault() async {
    await _session.deleteVault();
    notifyListeners();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    super.dispose();
  }
}
