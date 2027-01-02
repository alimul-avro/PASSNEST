import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/utils/canonical_json.dart';
import '../domain/models/vault_attachment.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_record.dart';
import '../kdbx/entry_strings.dart';

/// Brings two copies of a vault together, item by item.
///
/// The newer version of an item wins, and the other one goes into its history,
/// so that no password is lost when two devices change the same item. Used for
/// sync, and when another app changed the open database file.
class VaultMerge {
  VaultMerge(this.document);

  final VaultDocument document;

  static final Expando<String> _contents = Expando<String>();
  static final Expando<String> _files = Expando<String>();
  static final RegExp _hexId = RegExp(r'^[0-9a-f]{32}$');

  static int _seconds(DateTime time) =>
      (time.millisecondsSinceEpoch / 1000).floor();

  /// A time for a change of something last changed at [previous]. KDBX stores
  /// whole seconds, so two changes in one second need different ones.
  static DateTime nextStamp(DateTime previous) {
    final now = DateTime.now().toUtc();
    final next = previous.toUtc().add(const Duration(seconds: 1));
    return now.isBefore(next) ? next : now;
  }

  static String _fileHash(VaultAttachment file) =>
      _files[file.bytes] ??= '${sha256.convert(file.bytes)}';

  /// A digest of what the person sees in an item, without dates and history.
  static String contentOf(VaultRecord record) => _contents[record] ??=
          '${sha256.convert(utf8.encode(canonicalJson(<Object?>[
            record.type.name,
            <Object?>[
              for (final s
                  in EntryStrings.of(record)
                    ..sort((a, b) => a.name.compareTo(b.name)))
                <Object?>[s.name, s.value, s.protected],
            ],
            <String>[...record.tags]..sort(),
            record.favorite,
            record.expiresAt == null ? null : _seconds(record.expiresAt!),
            <Object?>[
              for (final file in record.attachments)
                <Object?>[file.name, _fileHash(file)],
            ],
          ])))}';

  /// Larger means newer. The time comes first. Within the same second, a
  /// longer history wins, and then a part of the contents, so that all devices
  /// agree without talking about it.
  static int versionOf(VaultRecord record, {required bool inTrash}) {
    final place = inTrash ? 'trash' : record.categoryId ?? '';
    final digest = sha256.convert(utf8.encode('${contentOf(record)} $place'));
    final history = record.history.length > 255 ? 255 : record.history.length;
    return _seconds(record.updatedAt) << 16 | history << 8 | digest.bytes[0];
  }

  static int _versionOfCategory(VaultCategory c) {
    final digest = sha256.convert(
        utf8.encode(canonicalJson(<Object?>[c.name, c.parentId, c.notes])));
    return _seconds(c.updatedAt) << 16 | digest.bytes[0];
  }

  static int _versionOfDeletion(DateTime time) => _seconds(time) << 16 | 0xffff;

  /// The version of every item, category and deletion, by id.
  Map<String, int> versions() => <String, int>{
        for (final entry in document.deleted.entries)
          if (_hexId.hasMatch(entry.key))
            entry.key: _versionOfDeletion(entry.value),
        for (final c in document.categories)
          if (_hexId.hasMatch(c.id) && !document.isInRecycleBin(c.id))
            c.id: _versionOfCategory(c),
        for (final r in document.records)
          if (_hexId.hasMatch(r.id)) r.id: versionOf(r, inTrash: false),
        for (final r in document.trash)
          if (_hexId.hasMatch(r.id)) r.id: versionOf(r, inTrash: true),
      };

  bool isCategory(String id) => document.categoryById(id) != null;
  bool isDeletion(String id) => document.deleted.containsKey(id);

  /// What another device needs to have [id] as it is here.
  Map<String, Object?>? export(String id) {
    final gone = document.deleted[id];
    final live = document.recordById(id);
    final binned = document.trash.where((r) => r.id == id).firstOrNull;
    final record = live ?? binned;
    if (record != null) {
      return <String, Object?>{
        'id': id,
        'trash': live == null,
        'item': record.toJson(),
      };
    }
    final category = document.categoryById(id);
    if (category != null) {
      return <String, Object?>{'id': id, 'category': category.toJson()};
    }
    if (gone != null) {
      return <String, Object?>{'id': id, 'gone': gone.toIso8601String()};
    }
    return null;
  }

  /// Takes over what [export] returned elsewhere. Returns whether anything
  /// changed here.
  bool import(Map<String, Object?> data) {
    final id = data['id'];
    if (id is! String || !_hexId.hasMatch(id)) {
      throw const FormatException('Unknown item');
    }
    if (data['item'] is Map) {
      final record = VaultRecord.fromJson(data['item']);
      if (record.id != id) {
        throw const FormatException('Unknown item');
      }
      return putRecord(record, inTrash: data['trash'] == true);
    }
    if (data['category'] is Map) {
      final category = VaultCategory.fromJson(data['category']);
      if (category.id != id) {
        throw const FormatException('Unknown category');
      }
      return putCategory(category);
    }
    final gone = DateTime.tryParse('${data['gone']}');
    if (gone == null) {
      throw const FormatException('Unknown change');
    }
    return putDeletion(id, gone.toUtc());
  }

  bool putRecord(VaultRecord incoming, {required bool inTrash}) {
    final gone = document.deleted[incoming.id];
    if (gone != null &&
        _versionOfDeletion(gone) >= versionOf(incoming, inTrash: inTrash)) {
      return false;
    }
    final localTrash = document.trash.indexWhere((r) => r.id == incoming.id);
    final localIndex = document.records.indexWhere((r) => r.id == incoming.id);
    final local = localIndex >= 0
        ? document.records[localIndex]
        : localTrash >= 0
            ? document.trash[localTrash]
            : null;
    if (local == null) {
      document.deleted.remove(incoming.id);
      _place(incoming, inTrash);
      return true;
    }
    final localInTrash = localIndex < 0;
    final localVersion = versionOf(local, inTrash: localInTrash);
    final incomingVersion = versionOf(incoming, inTrash: inTrash);
    final incomingWins = incomingVersion > localVersion;
    final winner = incomingWins ? incoming : local;
    final loser = incomingWins ? local : incoming;
    final history = _joinHistory(winner, loser);
    if (!incomingWins && history.length == local.history.length) {
      return false;
    }
    if (localIndex >= 0) {
      document.records.removeAt(localIndex);
    }
    if (localTrash >= 0) {
      document.trash.removeAt(localTrash);
    }
    _place(winner.copyWith(updatedAt: winner.updatedAt, history: history),
        incomingWins ? inTrash : localInTrash,
        at: localIndex >= 0 ? localIndex : null);
    return true;
  }

  void _place(VaultRecord record, bool inTrash, {int? at}) {
    if (inTrash) {
      ensureRecycleBin(document);
      document.trash.add(document.isInRecycleBin(record.categoryId)
          ? record
          : record.copyWith(
              categoryId: document.recycleBinId, updatedAt: record.updatedAt));
    } else {
      document.records.insert(
          at == null || at > document.records.length
              ? document.records.length
              : at,
          record);
    }
  }

  /// All earlier versions of both, and [loser] itself when it was different.
  List<VaultRecord> _joinHistory(VaultRecord winner, VaultRecord loser) {
    String keyOf(VaultRecord r) => '${_seconds(r.updatedAt)} ${contentOf(r)}';
    final all = <String, VaultRecord>{
      for (final r in loser.history) keyOf(r): r,
      for (final r in winner.history) keyOf(r): r,
    };
    if (contentOf(loser) != contentOf(winner)) {
      all.putIfAbsent(
          keyOf(loser),
          () => loser.copyWith(
              updatedAt: loser.updatedAt, history: const <VaultRecord>[]));
    }
    final sorted = all.values.toList()
      ..sort((a, b) {
        final byTime = _seconds(a.updatedAt).compareTo(_seconds(b.updatedAt));
        return byTime != 0 ? byTime : contentOf(a).compareTo(contentOf(b));
      });
    final extra = sorted.length - document.historyLimit;
    return extra > 0 ? sorted.sublist(extra) : sorted;
  }

  bool putCategory(VaultCategory incoming) {
    final gone = document.deleted[incoming.id];
    if (gone != null &&
        _versionOfDeletion(gone) >= _versionOfCategory(incoming)) {
      return false;
    }
    final index = document.categories.indexWhere((c) => c.id == incoming.id);
    if (index >= 0) {
      if (_versionOfCategory(document.categories[index]) >=
          _versionOfCategory(incoming)) {
        return false;
      }
      document.categories[index] = incoming;
    } else {
      document.deleted.remove(incoming.id);
      document.categories.add(incoming);
    }
    return true;
  }

  bool putDeletion(String id, DateTime time) {
    final known = document.deleted[id];
    if (known != null && !known.isBefore(time)) {
      return false;
    }
    bool newer(DateTime updated) => _seconds(updated) > _seconds(time);
    if (document.records.any((r) => r.id == id && newer(r.updatedAt)) ||
        document.trash.any((r) => r.id == id && newer(r.updatedAt)) ||
        document.categories.any((c) => c.id == id && newer(c.updatedAt)) ||
        id == document.recycleBinId) {
      return false;
    }
    document.records.removeWhere((r) => r.id == id);
    document.trash.removeWhere((r) => r.id == id);
    document.categories.removeWhere((c) => c.id == id);
    document.deleted[id] = time;
    return true;
  }

  /// Takes over everything that is new in [other]. Returns how many items,
  /// categories and deletions changed here.
  int mergeAll(VaultDocument other) {
    var changes = 0;
    for (final c in other.categories) {
      if (other.isInRecycleBin(c.id) && c.id != document.recycleBinId) {
        if (document.recycleBinId == null && c.id == other.recycleBinId) {
          document.categories.add(c);
          document.recycleBinId = c.id;
          changes++;
        }
        continue;
      }
      changes += putCategory(c) ? 1 : 0;
    }
    for (final r in other.records) {
      changes += putRecord(r, inTrash: false) ? 1 : 0;
    }
    for (final r in other.trash) {
      changes += putRecord(r, inTrash: true) ? 1 : 0;
    }
    for (final entry in other.deleted.entries) {
      changes += putDeletion(entry.key, entry.value) ? 1 : 0;
    }
    return changes;
  }

  /// The id of the recycle bin of [document], which is made when missing.
  static String ensureRecycleBin(VaultDocument document) {
    final id = document.recycleBinId;
    if (id != null && document.categoryById(id) != null) {
      return id;
    }
    final bin = VaultCategory.create('Recycle Bin');
    document.categories.add(bin);
    return document.recycleBinId = bin.id;
  }

  static Uint8List pack(Map<String, Object?> data) =>
      utf8.encode(jsonEncode(data));
}
