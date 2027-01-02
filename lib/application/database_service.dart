import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../data/preferences_store.dart';
import '../data/vault_storage.dart';
import '../domain/models/vault_document.dart';
import '../import/file_reader.dart';
import '../kdbx/kdbx_database.dart';
import '../kdbx/kdbx_file.dart';
import 'vault_session.dart';

/// A database that was opened on this device before.
class KnownDatabase {
  const KnownDatabase({required this.path, this.keyFilePath});

  final String path;

  /// Where the key file was, to fill it in next time. Never its contents.
  final String? keyFilePath;

  String get name {
    final file = path.split(RegExp(r'[\\/]')).last;
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  bool get exists => File(path).existsSync();
}

/// Knows the databases of this device, and which one is in use.
///
/// A new vault is a KDBX file in the private folder of the app. On Windows, a
/// database can also stay where it is, and KeePassXC or a cloud drive may use
/// the same file. On Android, an opened file is copied into the private folder.
class DatabaseService extends ChangeNotifier {
  DatabaseService({
    required VaultSession session,
    required VaultStorage home,
    required PreferencesStore preferences,
    Future<KdbxKdf> Function()? newKdf,
  })  : _session = session,
        _home = home,
        _preferences = preferences,
        _newKdf = newKdf ?? KdbxDatabase.tunedKdf;

  /// Makes the key derivation settings of a new database.
  final Future<KdbxKdf> Function() _newKdf;

  final VaultSession _session;
  final VaultStorage _home;
  final PreferencesStore _preferences;

  List<KnownDatabase> _known = <KnownDatabase>[];

  List<KnownDatabase> get known => List<KnownDatabase>.unmodifiable(_known);

  KnownDatabase get current {
    final path = _session.storage.path;
    return _known.firstWhere((d) => _same(d.path, path),
        orElse: () => KnownDatabase(path: path));
  }

  /// Whether the file in use belongs to the app alone.
  bool get isPrivate => _isPrivate(_session.storage.path);

  bool _isPrivate(String path) => path.toLowerCase().startsWith(
      '${_home.directory.path}${Platform.pathSeparator}'.toLowerCase());

  static bool _same(String a, String b) =>
      Platform.isWindows ? a.toLowerCase() == b.toLowerCase() : a == b;

  String _private(String name) =>
      '${_home.directory.path}${Platform.pathSeparator}$name';

  /// Names the secrets of this device that belong to one database.
  String _scopeOf(String path) {
    if (_same(path, _home.path)) {
      return '';
    }
    final hash = '${sha256.convert(utf8.encode(path.toLowerCase()))}';
    return '.${hash.substring(0, 16)}';
  }

  VaultStorage _storageAt(String path) =>
      _same(path, _home.path) ? _home : VaultStorage.at(path, home: _home);

  /// Opens the lock screen of the database that was used last.
  Future<void> start() async {
    try {
      final saved = jsonDecode(_preferences.readDatabases() ?? '[]');
      _known = <KnownDatabase>[
        if (saved is List)
          for (final item in saved)
            if (item is Map && item['path'] is String)
              KnownDatabase(
                path: item['path'] as String,
                keyFilePath: item['keyFile'] as String?,
              ),
      ];
    } on FormatException {
      _known = <KnownDatabase>[];
    }
    for (final path in <String>[
      _private(VaultStorage.newVaultName),
      _home.path,
    ]) {
      if (!_known.any((d) => _same(d.path, path)) &&
          await _storageAt(path).hasAnyVaultFile()) {
        _known.add(KnownDatabase(path: path));
      }
    }
    var chosen = _private(VaultStorage.newVaultName);
    for (final database in _known) {
      if (await _storageAt(database.path).hasAnyVaultFile()) {
        chosen = database.path;
        break;
      }
    }
    await _select(chosen);
  }

  Future<void> _select(String path) =>
      _session.selectStorage(_storageAt(path), scope: _scopeOf(path));

  Future<void> select(KnownDatabase database) async {
    if (!await _storageAt(database.path).hasAnyVaultFile()) {
      throw StorageException(
          '"${database.name}" is not at its place any more: ${database.path}');
    }
    await _remember(database);
    await _select(database.path);
  }

  Future<void> _remember(KnownDatabase database) async {
    _known = <KnownDatabase>[
      database,
      ..._known.where((d) => !_same(d.path, database.path)),
    ];
    await _store();
  }

  Future<void> _store() async {
    await _preferences.writeDatabases(jsonEncode(<Object?>[
      for (final d in _known)
        <String, Object?>{'path': d.path, 'keyFile': d.keyFilePath},
    ]));
    notifyListeners();
  }

  /// Called after the current database was unlocked.
  Future<void> rememberKeyFile(String? keyFilePath) => _remember(
      KnownDatabase(path: _session.storage.path, keyFilePath: keyFilePath));

  /// Shows the lock screen for a file that the person chose. Without a path,
  /// the contents are copied into the private folder first.
  Future<void> openFile(
      {required String name, required Uint8List bytes, String? path}) async {
    final kind = FileReader.kindOf(name, bytes);
    final own = kind == PasswordFileKind.passnest;
    if (kind != PasswordFileKind.kdbx && !own) {
      throw const ValidationException(
          'This file is not a database. Use Import a file in the settings to '
          'take its items over.');
    }
    var place = path;
    if (place == null) {
      place = await _freePlace(name, own ? VaultStorage.ownEnding : '.kdbx');
      await File(place).parent.create(recursive: true);
      await File(place).writeAsBytes(bytes, flush: true);
    }
    final old = _known.where((d) => _same(d.path, place!)).firstOrNull;
    await select(KnownDatabase(path: place, keyFilePath: old?.keyFilePath));
  }

  /// A file name in the private folder that isn't taken.
  Future<String> _freePlace(String name, [String ending = '.kdbx']) async {
    var base = name
        .replaceAll(RegExp(r'\.(kdbx|passnest)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .trim();
    if (base.isEmpty) {
      base = 'Database';
    }
    if (base.length > 80) {
      base = base.substring(0, 80);
    }
    final folder = _private('databases');
    for (var i = 1;; i++) {
      final number = i == 1 ? '' : ' ($i)';
      final path = '$folder${Platform.pathSeparator}$base$number$ending';
      if (!await File(path).exists()) {
        return path;
      }
    }
  }

  /// Creates a database and opens it. Without [path] it gets a place in the
  /// private folder.
  Future<void> create({
    required String passphrase,
    Uint8List? keyFileKey,
    String? keyFilePath,
    String? name,
    String? path,
    KdbxCipher cipher = KdbxCipher.aes256,
    bool ownFormat = false,
    VaultDocument? document,
  }) async {
    final ending = ownFormat ? VaultStorage.ownEnding : '.kdbx';
    final standard = _private(VaultStorage.newVaultName);
    final named = name != null && name.trim().isNotEmpty;
    var place = path ?? standard;
    if (path == null && (ownFormat || named || await File(standard).exists())) {
      place = await _freePlace(named ? name : 'PASSNEST', ending);
    }
    if (!place.toLowerCase().endsWith(ending)) {
      place = '$place$ending';
    }
    await File(place).parent.create(recursive: true);
    if (ownFormat) {
      await _session.createVaultFromRestore(
        masterPassphrase: passphrase,
        document: document ?? VaultDocument.empty(),
        storage: _storageAt(place),
        scope: _scopeOf(place),
      );
      keyFilePath = null;
    } else {
      await _session.createDatabase(
        passphrase: passphrase,
        keyFileKey: keyFileKey,
        document: document,
        cipher: cipher,
        kdf: await _newKdf(),
        storage: _storageAt(place),
        scope: _scopeOf(place),
      );
    }
    await _remember(KnownDatabase(path: place, keyFilePath: keyFilePath));
  }

  /// Turns the vault of an older version of PASSNEST into a KDBX database with
  /// the same password. The old file stays, under another name.
  Future<void> convert(String passphrase) async {
    if (_session.isKdbx) {
      return;
    }
    if (!await _session.verifyPassphrase(passphrase)) {
      throw const InvalidPassphraseException(
          'That is not the master passphrase of this vault.');
    }
    final old = _session.storage;
    final place = _private(VaultStorage.newVaultName);
    final target = _storageAt(place);
    if (await target.exists()) {
      throw const ValidationException(
          'The new database exists already. Lock PASSNEST and choose it.');
    }
    await _session.secureKeyStore.deleteDeviceKey();
    await _session.createDatabase(
      passphrase: passphrase,
      document: _session.requireDocument(),
      kdf: await _newKdf(),
      storage: target,
      scope: _scopeOf(place),
      requireStrength: false,
    );
    if (await old.vaultFile.exists()) {
      await old.vaultFile.rename(_private(VaultStorage.convertedName));
    }
    if (await old.backupFile.exists()) {
      await old.backupFile.delete();
    }
    _known.removeWhere((d) => _same(d.path, old.path));
    await _remember(KnownDatabase(path: place));
  }

  /// Takes a database off the list. The file of another folder stays there.
  /// A private copy is deleted, so the person has to confirm it first.
  Future<void> forget(KnownDatabase database) async {
    final wasCurrent = _same(database.path, _session.storage.path);
    if (_isPrivate(database.path)) {
      await _storageAt(database.path).deleteVault();
    }
    _known.removeWhere((d) => _same(d.path, database.path));
    await _store();
    if (wasCurrent) {
      await start();
    }
  }

  /// Deletes the open vault, or only forgets it when the file isn't private.
  Future<void> removeCurrent() async {
    _session.requireDataKey();
    final database = current;
    await _session.secureKeyStore.deleteDeviceKey();
    final converted = File(_private(VaultStorage.convertedName));
    if (_same(database.path, _private(VaultStorage.newVaultName)) &&
        await converted.exists()) {
      await converted.delete();
    }
    _session.lock();
    await forget(database);
  }
}
