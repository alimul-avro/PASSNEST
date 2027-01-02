import 'dart:async';
import 'dart:convert';

import '../core/utils/id_generator.dart';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_record.dart';
import '../domain/vault/vault_query.dart';
import '../sync/vault_merge.dart';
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

  List<VaultRecord> applyQuery(VaultQuery query) => query.apply(
      document.records,
      categoryNames: document.categoryNames,
      groups:
          query.categoryId == null ? null : _withSubgroups(query.categoryId!));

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
    document.records[index] = _nextVersion(document.records[index], updated);
    notifyListeners();
    await _save();
  }

  /// Gives [updated] its date, and keeps what it replaces in its history.
  VaultRecord _nextVersion(VaultRecord before, VaultRecord updated) {
    final history = <VaultRecord>[
      ...before.history,
      if (VaultMerge.contentOf(before) != VaultMerge.contentOf(updated))
        before.copyWith(
            updatedAt: before.updatedAt, history: const <VaultRecord>[]),
    ];
    final extra = history.length - document.historyLimit;
    return updated.copyWith(
      updatedAt: VaultMerge.nextStamp(before.updatedAt),
      history: extra > 0 ? history.sublist(extra) : history,
    );
  }

  /// Moves an item to the recycle bin, where it can be restored.
  Future<void> deleteRecord(String id) async {
    final index = document.records.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw const ValidationException('That item no longer exists.');
    }
    final record = document.records.removeAt(index);
    final now = VaultMerge.nextStamp(record.updatedAt);
    if (document.recycleBinEnabled) {
      document.trash.add(record.copyWith(
        categoryId: VaultMerge.ensureRecycleBin(document),
        updatedAt: now,
      ));
    } else {
      document.deleted[id] = now;
    }
    notifyListeners();
    await _save();
  }

  List<VaultRecord> get trash => document.trash;

  Future<void> restoreRecord(String id) async {
    final index = document.trash.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw const ValidationException('That item no longer exists.');
    }
    final record = document.trash.removeAt(index);
    document.records.add(record.copyWith(
      clearCategory: true,
      updatedAt: VaultMerge.nextStamp(record.updatedAt),
    ));
    notifyListeners();
    await _save();
  }

  /// Deletes items in the recycle bin for good: [id], or all of them.
  Future<void> purgeTrash([String? id]) async {
    for (final record in document.trash) {
      if (id == null || record.id == id) {
        document.deleted[record.id] = VaultMerge.nextStamp(record.updatedAt);
      }
    }
    document.trash.removeWhere((item) => id == null || item.id == id);
    notifyListeners();
    await _save();
  }

  /// Puts an earlier version of an item back. The current one goes into the
  /// history, so this can be undone as well.
  Future<void> restoreVersion(String id, VaultRecord version) async {
    final current = document.recordById(id);
    if (current == null) {
      throw const ValidationException('That item no longer exists.');
    }
    await updateRecord(version.copyWith(
      id: id,
      categoryId: current.categoryId,
      clearCategory: current.categoryId == null,
    ));
  }

  /// Saves what sync changed, and shows it.
  Future<void> saveImported() async {
    notifyListeners();
    await _save();
  }

  /// Takes over changes that another app made to the open file.
  Future<int> mergeFromFile() async {
    final previous = _writeQueue;
    final completer = Completer<void>();
    _writeQueue = completer.future;
    try {
      await previous;
      return await _session.mergeFromFile();
    } finally {
      completer.complete();
    }
  }

  Future<void> toggleFavorite(String id) async {
    final index = document.records.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw const ValidationException('That item no longer exists.');
    }
    final record = document.records[index];
    document.records[index] = record.copyWith(
      favorite: !record.favorite,
      updatedAt: VaultMerge.nextStamp(record.updatedAt),
    );
    notifyListeners();
    await _save();
  }

  Future<VaultCategory> addCategory(String name, {String? parentId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Give the category a name.');
    }
    if (trimmed.length > 40) {
      throw const ValidationException(
          'Keep category names under 40 characters.');
    }
    final exists = document.visibleCategories.any((category) =>
        category.parentId == parentId &&
        category.name.toLowerCase() == trimmed.toLowerCase());
    if (exists) {
      throw ValidationException('A category named "$trimmed" already exists.');
    }
    final category = VaultCategory.create(trimmed, parentId: parentId);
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
    final clash = document.visibleCategories.any((category) =>
        category.id != id &&
        category.parentId == document.categories[index].parentId &&
        category.name.toLowerCase() == trimmed.toLowerCase());
    if (clash) {
      throw const ValidationException(
          'A category with that name already exists.');
    }
    document.categories[index] = document.categories[index].copyWith(
      name: trimmed,
      updatedAt: VaultMerge.nextStamp(document.categories[index].updatedAt),
    );
    notifyListeners();
    await _save();
  }

  /// Deletes a category. Records are kept and simply become uncategorized, so
  /// deleting a category can never delete a password.
  Future<void> deleteCategory(String id) async {
    final gone = document.categoryById(id);
    if (gone == null || id == document.recycleBinId) {
      return;
    }
    document.categories.removeWhere((category) => category.id == id);
    document.deleted[id] = VaultMerge.nextStamp(gone.updatedAt);
    // What was inside moves up one level.
    for (var i = 0; i < document.categories.length; i++) {
      final category = document.categories[i];
      if (category.parentId == id) {
        document.categories[i] = category.copyWith(
          parentId: gone.parentId,
          clearParent: gone.parentId == null,
          updatedAt: VaultMerge.nextStamp(category.updatedAt),
        );
      }
    }
    for (var i = 0; i < document.records.length; i++) {
      final record = document.records[i];
      if (record.categoryId == id) {
        document.records[i] = record.copyWith(
          categoryId: gone.parentId,
          clearCategory: gone.parentId == null,
          updatedAt: VaultMerge.nextStamp(record.updatedAt),
        );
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
      updatedAt: VaultMerge.nextStamp(document.records[index].updatedAt),
    );
    notifyListeners();
    await _save();
  }

  /// Atomically applies a staged import batch (new categories, new records,
  /// and updated records) in a single encrypted vault save. If persistence
  /// fails, the in-memory document is rolled back so an interrupted import
  /// never corrupts the vault.
  /// A group and all the groups inside it.
  Set<String> _withSubgroups(String id) {
    final found = <String>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final c in document.categories) {
        if (found.contains(c.parentId) && found.add(c.id)) {
          grew = true;
        }
      }
    }
    return found;
  }

  /// Takes over the items of another file. Returns how many were new; items
  /// that are here already, with the same login, are left out.
  Future<int> addFrom(VaultDocument source) async {
    String keyOf(VaultRecord r) => jsonEncode(<Object?>[
          r.type.name,
          r.title.toLowerCase(),
          r.notes,
          for (final f in r.fields) '${f.key}=${f.value}',
        ]);
    final previousRecords = List<VaultRecord>.from(document.records);
    final previousCategories = List<VaultCategory>.from(document.categories);
    final here = <String>{for (final r in document.records) keyOf(r)};
    final ids = <String>{
      for (final r in document.records) r.id,
      for (final r in document.trash) r.id,
    };
    final groups = <String?, String?>{null: null};
    String? groupFor(String? id, [int depth = 0]) {
      if (groups.containsKey(id)) {
        return groups[id];
      }
      final from = source.categoryById(id);
      if (from == null || id == source.recycleBinId || depth > 50) {
        return null;
      }
      final parent = groupFor(from.parentId, depth + 1);
      final same = document.categories.where((c) =>
          c.parentId == parent &&
          c.name.toLowerCase() == from.name.toLowerCase());
      if (same.isNotEmpty) {
        return groups[id] = same.first.id;
      }
      final added = VaultCategory.create(from.name, parentId: parent);
      document.categories.add(added);
      return groups[id] = added.id;
    }

    try {
      var count = 0;
      for (final record in source.records) {
        if (!here.add(keyOf(record))) {
          continue;
        }
        final group = groupFor(record.categoryId);
        document.records.add(record.copyWith(
          id: ids.add(record.id) ? record.id : IdGenerator.newId(),
          categoryId: group,
          clearCategory: group == null,
        ));
        count++;
      }
      if (count > 0) {
        notifyListeners();
        await _save();
      }
      return count;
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
          document.records[index] =
              _nextVersion(document.records[index], updated);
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
