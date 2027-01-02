import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/security/safe_logger.dart';
import '../core/security/secret_bytes.dart';
import '../core/utils/canonical_json.dart';
import '../crypto/crypto_constants.dart';
import '../crypto/key_comparison.dart';
import '../crypto/kdf_parameters.dart';
import '../crypto/vault_crypto_engine.dart';
import '../data/encrypted_vault_file.dart';
import '../data/secure_key_store.dart';
import '../data/vault_storage.dart';
import '../domain/models/vault_document.dart';
import '../kdbx/kdbx_database.dart';
import '../kdbx/kdbx_file.dart';
import '../kdbx/key_file.dart';
import '../sync/vault_merge.dart';
import 'auth_service.dart';

enum VaultState {
  initializing,
  needsSetup,
  locked,
  unlocked,
}

/// Owns the in-memory vault key and the decrypted document.
///
/// Security invariants:
///  * The master passphrase is only ever a method argument. It is never stored
///    in a field, a preference, a log line, or an exception.
///  * The derived KEK is wiped immediately after wrapping/unwrapping.
///  * The data key lives in a [SecretBytes] buffer and is zeroed on lock.
///  * Locking drops the decrypted document, so no password remains reachable
///    behind the lock screen.
class VaultSession extends ChangeNotifier {
  VaultSession({
    required VaultStorage storage,
    required VaultCryptoEngine cryptoEngine,
    required AuthService authService,
    required SecureKeyStore secureKeyStore,
    DateTime Function()? clock,
  })  : _storage = storage,
        _cryptoEngine = cryptoEngine,
        _authService = authService,
        _secureKeyStore = secureKeyStore,
        _clock = clock ?? DateTime.now;

  VaultStorage _storage;
  final VaultCryptoEngine _cryptoEngine;
  final AuthService _authService;
  final SecureKeyStore _secureKeyStore;
  final DateTime Function() _clock;

  VaultState _state = VaultState.initializing;
  VaultDocument? _document;
  SecretBytes? _dataKey;
  EncryptedVaultFile? _file;

  // For KDBX databases. [_dataKey] is then the combined key of the password
  // and the key file, and [_transformedKey] is the result of the slow key
  // derivation.
  KdbxSettings? _kdbx;
  SecretBytes? _transformedKey;
  SecretBytes? _keyFileKey;
  String? _fileDigest;
  DateTime? _lastActivity;
  bool _recoveredFromBackup = false;
  bool _busy = false;

  VaultState get state => _state;
  bool get isUnlocked => _state == VaultState.unlocked;
  bool get needsSetup => _state == VaultState.needsSetup;
  bool get isInitializing => _state == VaultState.initializing;
  bool get isBusy => _busy;

  VaultDocument? get documentOrNull => _document;
  EncryptedVaultFile? get encryptedFile => _file;
  KdfParameters? get kdfParameters => _file?.kdf;
  DateTime? get lastActivity => _lastActivity;
  bool get recoveredFromBackup => _recoveredFromBackup;
  int get failedAttempts => _authService.failedAttempts;

  String get vaultPathLabel => _storage.vaultFile.path;
  VaultStorage get storage => _storage;
  SecureKeyStore get secureKeyStore => _secureKeyStore;

  /// Whether the open vault is a KDBX database.
  bool get isKdbx => _kdbx != null;
  KdbxSettings? get kdbxSettings => _kdbx;
  bool get usesKeyFile => _keyFileKey != null;

  String get kdfLabel =>
      _kdbx?.kdf.label ?? _file?.kdf.summaryLabel ?? 'Vault locked';
  String get cipherLabel => _kdbx == null
      ? 'AES-256-GCM · 96-bit nonce · 128-bit tag'
      : '${_kdbx!.cipher.label} · HMAC-SHA-256';

  /// Locks, and continues with the database at [storage].
  Future<void> selectStorage(VaultStorage storage, {String scope = ''}) async {
    lock();
    _storage = storage;
    _secureKeyStore.scope = scope;
    await initialize();
  }

  VaultDocument requireDocument() {
    final document = _document;
    if (document == null) {
      throw const VaultLockedException();
    }
    return document;
  }

  SecretBytes requireDataKey() {
    final key = _dataKey;
    if (key == null || key.isDestroyed) {
      throw const VaultLockedException();
    }
    return key;
  }

  Future<VaultStorageInfo?> storageInfo() => _storage.info();

  /// Determines whether a vault exists. Also trusted-device state is not read
  /// here: biometric availability is queried by the unlock screen.
  Future<void> initialize() async {
    _setBusy(true);
    try {
      // `.bak` counts as an existing vault: it is the intact previous file
      // after an interrupted write, and must never be overwritten by setup.
      final exists = await _storage.hasAnyVaultFile();
      _state = exists ? VaultState.locked : VaultState.needsSetup;
      _recoveredFromBackup = false;
    } finally {
      _setBusy(false);
    }
  }

  /// Creates the first vault. Fails if a vault already exists so an existing
  /// vault can never be overwritten by the onboarding flow.
  Future<void> createVault(String passphrase) async {
    if (await _storage.hasAnyVaultFile()) {
      _state = VaultState.locked;
      notifyListeners();
      throw const AppException(
        AppErrorCode.validation,
        'A vault already exists on this device. Unlock it instead.',
      );
    }
    final assessment = _authService.assess(passphrase);
    if (!assessment.isValid) {
      throw ValidationException(assessment.blockingError!);
    }
    _setBusy(true);
    final kdf = _cryptoEngine.newVaultKdfParameters();
    Uint8List? keyEncryptionKey;
    Uint8List? dataKey;
    try {
      keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
        passphrase: passphrase,
        parameters: kdf,
      );
      dataKey = _cryptoEngine.generateDataKey();
      final wrapped = await _cryptoEngine.wrapDataKey(
        keyEncryptionKey: keyEncryptionKey,
        dataKey: dataKey,
        associatedData: EncryptedVaultFile.keyWrapAssociatedDataFor(kdf),
      );
      final document = VaultDocument.empty();
      final payload = await _encryptDocument(
        document: document,
        dataKey: dataKey,
        kdf: kdf,
        writeCounter: 0,
      );
      final file = EncryptedVaultFile(
        schemaVersion: VaultDocument.currentSchemaVersion,
        writeCounter: 0,
        kdf: kdf,
        wrappedKey: wrapped,
        payload: payload,
      );
      await _storage.writeBytes(file.toBytes());
      _installUnlocked(file: file, document: document, dataKey: dataKey);
      SafeLogger.debugEvent('vault_created');
    } finally {
      if (keyEncryptionKey != null) {
        wipeBytes(keyEncryptionKey);
      }
      if (dataKey != null && !_isInstalledDataKey(dataKey)) {
        wipeBytes(dataKey);
      }
      _setBusy(false);
    }
  }

  /// Creates a KDBX database, which KeePassXC and other apps can also open.
  ///
  /// [document] fills it with existing contents. Fails if the file exists,
  /// unless [replace] is set. With [storage], the session continues there
  /// after the file is written.
  Future<void> createDatabase({
    required String passphrase,
    Uint8List? keyFileKey,
    VaultDocument? document,
    KdbxCipher cipher = KdbxCipher.aes256,
    KdbxKdf? kdf,
    bool replace = false,
    VaultStorage? storage,
    String scope = '',
    bool requireStrength = true,
  }) async {
    final target = storage ?? _storage;
    if (!replace && await target.hasAnyVaultFile()) {
      throw const ValidationException(
          'A vault already exists at this place. Unlock it instead.');
    }
    final assessment = _authService.assess(passphrase);
    if (requireStrength &&
        !assessment.isValid &&
        (keyFileKey == null || passphrase.isNotEmpty)) {
      throw ValidationException(assessment.blockingError!);
    }
    _setBusy(true);
    try {
      final contents = document ?? VaultDocument.empty();
      if (contents.trash.isNotEmpty) {
        VaultMerge.ensureRecycleBin(contents);
      }
      final settings = KdbxSettings(
          kdf: kdf ?? await KdbxDatabase.tunedKdf(), cipher: cipher);
      final composite =
          KeyFile.compositeKey(password: passphrase, keyFileKey: keyFileKey);
      final transformed = await KdbxDatabase.transform(settings.kdf, composite);
      final bytes = await KdbxDatabase.save(contents, settings, transformed);
      await target.writeBytes(bytes);
      if (storage != null) {
        _storage = storage;
        _secureKeyStore.scope = scope;
      }
      _installKdbx(
        bytes: bytes,
        opened: OpenedKdbx(
            document: contents,
            settings: settings,
            transformedKey: transformed),
        composite: composite,
        keyFileKey: keyFileKey,
      );
      SafeLogger.debugEvent('vault_created');
    } finally {
      _setBusy(false);
    }
  }

  void _installKdbx({
    required Uint8List bytes,
    required OpenedKdbx opened,
    required Uint8List composite,
    Uint8List? keyFileKey,
  }) {
    _file = null;
    _kdbx = opened.settings;
    _transformedKey?.destroy();
    _transformedKey = SecretBytes(opened.transformedKey);
    _keyFileKey?.destroy();
    _keyFileKey =
        keyFileKey == null ? null : SecretBytes(Uint8List.fromList(keyFileKey));
    _fileDigest = '${sha256.convert(bytes)}';
    _document = opened.document;
    _dataKey?.destroy();
    _dataKey = SecretBytes(composite);
    _state = VaultState.unlocked;
    _lastActivity = _clock();
    notifyListeners();
  }

  /// Takes over what another app or a cloud drive changed in the file.
  /// Returns how many items changed here.
  Future<int> mergeFromFile() async {
    final settings = _kdbx;
    if (settings == null || !isUnlocked) {
      return 0;
    }
    final bytes = (await _storage.loadCandidates()).firstOrNull?.bytes;
    if (bytes == null || '${sha256.convert(bytes)}' == _fileDigest) {
      return 0;
    }
    final composite = requireDataKey().bytes;
    final OpenedKdbx other;
    try {
      other = await KdbxDatabase.open(bytes, Uint8List.fromList(composite));
    } on InvalidPassphraseException {
      throw const StorageException(
          'Another app changed the password of this database. Lock PASSNEST '
          'and unlock with the new password. Your last change is not saved.');
    }
    final document = _document;
    if (document == null) {
      return 0;
    }
    final changes = VaultMerge(document).mergeAll(other.document);
    _kdbx = other.settings;
    _transformedKey?.destroy();
    _transformedKey = SecretBytes(other.transformedKey);
    _fileDigest = '${sha256.convert(bytes)}';
    if (changes > 0) {
      notifyListeners();
    }
    return changes;
  }

  Future<void> _persistKdbx() async {
    await mergeFromFile();
    final document = requireDocument();
    document.updatedAt = _clock().toUtc();
    final bytes = await KdbxDatabase.save(
        document, _kdbx!, Uint8List.fromList(_transformedKey!.bytes));
    await _storage.writeBytes(bytes);
    _fileDigest = '${sha256.convert(bytes)}';
    _kdbx = _kdbx?.copyWith(major: 4);
  }

  /// Changes the password, the key file or the encryption of a KDBX database.
  /// [keyFileKey] is the key file to use from now on, if any.
  Future<void> changeKdbxKey({
    required String currentPassphrase,
    Uint8List? currentKeyFileKey,
    required String newPassphrase,
    required Uint8List? keyFileKey,
    KdbxCipher? cipher,
    KdbxKdf? kdf,
  }) async {
    final assessment = _authService.assess(newPassphrase);
    if (!assessment.isValid &&
        (keyFileKey == null || newPassphrase.isNotEmpty)) {
      throw ValidationException(assessment.blockingError!);
    }
    await _authService.enforceThrottle();
    if (!await verifyPassphrase(currentPassphrase,
        keyFileKey: currentKeyFileKey)) {
      await _authService.recordFailure();
      throw const InvalidPassphraseException(
          'The current passphrase or key file is not correct.');
    }
    _setBusy(true);
    try {
      await mergeFromFile();
      final settings = _kdbx!.copyWith(
          cipher: cipher, kdf: kdf ?? _kdbx!.kdf.withNewSalt(), major: 4);
      final composite =
          KeyFile.compositeKey(password: newPassphrase, keyFileKey: keyFileKey);
      final transformed = await KdbxDatabase.transform(settings.kdf, composite);
      final document = requireDocument();
      final bytes = await KdbxDatabase.save(document, settings, transformed);
      await _storage.writeBytes(bytes);
      if (await _secureKeyStore.hasDeviceKey()) {
        await _secureKeyStore.writeDeviceKey(composite);
      }
      _installKdbx(
        bytes: bytes,
        opened: OpenedKdbx(
            document: document,
            settings: settings,
            transformedKey: transformed),
        composite: composite,
        keyFileKey: keyFileKey,
      );
      await _authService.recordSuccess();
    } finally {
      _setBusy(false);
    }
  }

  /// The open vault as the bytes of a KDBX file with the same key.
  Future<Uint8List> exportKdbx() => KdbxDatabase.save(
      requireDocument(), _kdbx!, Uint8List.fromList(_transformedKey!.bytes));

  /// Unlocks with the master passphrase.
  ///
  /// The `.bak` file is only consulted after the primary file fails to parse,
  /// never as a way to bypass authentication. A recovered backup is written
  /// back as the primary vault so the next launch starts healthy.
  Future<void> unlock(String passphrase, {Uint8List? keyFileKey}) async {
    if (passphrase.isEmpty && keyFileKey == null) {
      throw const InvalidPassphraseException('Enter your master passphrase.');
    }
    await _authService.enforceThrottle();
    _setBusy(true);
    try {
      await _authService.recordFailure();
      await _openWithPassphrase(passphrase, keyFileKey);
      await _authService.recordSuccess();
      _state = VaultState.unlocked;
    } on InvalidPassphraseException {
      _state = VaultState.locked;
      rethrow;
    } catch (_) {
      await _authService.takeBackFailure();
      rethrow;
    } finally {
      _setBusy(false);
      notifyListeners();
    }
  }

  Future<void> _openWithPassphrase(
      String passphrase, Uint8List? keyFileKey) async {
    _recoveredFromBackup = false;
    final candidates = await _storage.loadCandidates();
    if (candidates.isEmpty) {
      _state = VaultState.needsSetup;
      throw const AppException(
        AppErrorCode.noVault,
        'No vault was found on this device. Create one to get started.',
      );
    }

    Object? lastFormatError;
    for (final candidate in candidates) {
      if (KdbxDatabase.recognizes(candidate.bytes)) {
        final composite =
            KeyFile.compositeKey(password: passphrase, keyFileKey: keyFileKey);
        final opened = await KdbxDatabase.open(candidate.bytes, composite);
        _installKdbx(
          bytes: candidate.bytes,
          opened: opened,
          composite: composite,
          keyFileKey: keyFileKey,
        );
        return;
      }
      EncryptedVaultFile file;
      try {
        file = EncryptedVaultFile.parse(candidate.bytes);
      } catch (error) {
        lastFormatError = error;
        continue;
      }
      final keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
        passphrase: passphrase,
        parameters: file.kdf,
      );
      Uint8List dataKey;
      try {
        dataKey = await _cryptoEngine.unwrapDataKey(
          keyEncryptionKey: keyEncryptionKey,
          wrappedKey: file.wrappedKey,
          associatedData: file.keyWrapAssociatedData,
        );
      } finally {
        wipeBytes(keyEncryptionKey);
      }

      final document = await _decryptDocument(document: file, dataKey: dataKey);
      if (candidate.isBackup) {
        // The authenticated backup copy is valid: promote it to the primary
        // file so the vault heals, and tell the user what happened.
        await _storage.writeBytes(file.toBytes());
        _recoveredFromBackup = true;
        SafeLogger.debugEvent('vault_recovered_from_backup_copy');
      }
      _installUnlocked(file: file, document: document, dataKey: dataKey);
      return;
    }

    if (lastFormatError != null) {
      _state = VaultState.locked;
      throw const CorruptedVaultException(
        'The vault file is damaged and no usable backup copy was found. Restore an encrypted backup to continue.',
      );
    }
    throw const InvalidPassphraseException();
  }

  /// Unlocks with the OS-protected device key after a biometric success.
  ///
  /// If the stored key no longer opens the vault (changed enrollment, restored
  /// vault, deleted keystore entry), the enrollment is removed and the user is
  /// sent back to the master passphrase. Authentication is never bypassed.
  ///
  /// With [fromPhone], the key came from [PhoneUnlock] instead, and the
  /// enrollment stays as it is.
  Future<void> unlockWithDeviceKey(Uint8List deviceKey,
      {bool fromPhone = false}) async {
    _setBusy(true);
    try {
      final candidates = await _storage.loadCandidates();
      for (final candidate in candidates) {
        if (KdbxDatabase.recognizes(candidate.bytes)) {
          try {
            final composite = Uint8List.fromList(deviceKey);
            _installKdbx(
              bytes: candidate.bytes,
              opened: await KdbxDatabase.open(candidate.bytes, composite),
              composite: composite,
            );
            await _authService.recordSuccess();
            return;
          } on InvalidPassphraseException {
            continue;
          }
        }
        EncryptedVaultFile file;
        try {
          file = EncryptedVaultFile.parse(candidate.bytes);
        } catch (_) {
          continue;
        }
        try {
          final document =
              await _decryptDocument(document: file, dataKey: deviceKey);
          final keyCopy = Uint8List.fromList(deviceKey);
          _installUnlocked(file: file, document: document, dataKey: keyCopy);
          _recoveredFromBackup = false;
          await _authService.recordSuccess();
          return;
        } on AuthenticationFailedException {
          continue;
        } on CorruptedVaultException {
          continue;
        }
      }
      _state = VaultState.locked;
      if (fromPhone) {
        throw const ValidationException(
          'The passphrase was changed elsewhere. Unlock with the new one once, then the phone works again.',
        );
      }
      await _secureKeyStore.deleteDeviceKey();
      throw const BiometricFailedException(
        'The saved biometric key no longer matches this vault. Unlock with your master passphrase, then enable biometric unlock again.',
      );
    } finally {
      _setBusy(false);
      notifyListeners();
    }
  }

  Future<EncryptedPayload> _encryptDocument({
    required VaultDocument document,
    required Uint8List dataKey,
    required KdfParameters kdf,
    required int writeCounter,
  }) async {
    final plaintext = Uint8List.fromList(
      utf8.encode(canonicalJson(document.toJson())),
    );
    try {
      return await _cryptoEngine.encryptPayload(
        dataKey: dataKey,
        plaintext: plaintext,
        associatedData: EncryptedVaultFile.payloadAssociatedDataFor(
          kdf: kdf,
          schemaVersion: VaultDocument.currentSchemaVersion,
          writeCounter: writeCounter,
        ),
      );
    } finally {
      wipeBytes(plaintext);
    }
  }

  Future<VaultDocument> _decryptDocument({
    required EncryptedVaultFile document,
    required Uint8List dataKey,
  }) async {
    final plaintext = await _cryptoEngine.decryptPayload(
      dataKey: dataKey,
      payload: document.payload,
      associatedData: document.payloadAssociatedData,
    );
    try {
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(plaintext));
      } on FormatException {
        throw const CorruptedVaultException(
            'The decrypted vault contents are not readable.');
      }
      return VaultDocument.fromJson(decoded);
    } finally {
      wipeBytes(plaintext);
    }
  }

  /// Re-encrypts the current document and writes it atomically.
  ///
  /// Every write uses a fresh nonce and increments the authenticated write
  /// counter. If the write fails, the in-memory document is kept so the user
  /// can retry, and the error is surfaced by the caller.
  Future<void> persist() async {
    if (_kdbx != null) {
      requireDataKey();
      return _persistKdbx();
    }
    final document = requireDocument();
    final key = requireDataKey();
    final current = _file;
    if (current == null) {
      throw const VaultLockedException();
    }
    final nextCounter = current.writeCounter + 1;
    if (nextCounter > CryptoConstants.maxWritesPerDataKey) {
      throw const AppException(
        AppErrorCode.storage,
        'This vault has reached its write limit. Export an encrypted backup and restore it to continue safely.',
      );
    }
    document.updatedAt = _clock().toUtc();
    final payload = await _encryptDocument(
      document: document,
      dataKey: key.bytes,
      kdf: current.kdf,
      writeCounter: nextCounter,
    );
    final next = current.copyWith(
      schemaVersion: VaultDocument.currentSchemaVersion,
      writeCounter: nextCounter,
      payload: payload,
    );
    await _storage.writeBytes(next.toBytes());
    _file = next;
  }

  /// Replaces the vault contents (used by restore) and persists immediately.
  Future<void> replaceDocument(VaultDocument document) async {
    requireDataKey();
    if (!isUnlocked) {
      throw const VaultLockedException();
    }
    _document = document;
    await persist();
    notifyListeners();
  }

  /// Creates a new vault directly from restored contents.
  ///
  /// [replaceExisting] is used only from the lock screen recovery flow, where
  /// the user has explicitly confirmed replacing an unreachable vault. The
  /// previous file is kept as `.bak` by the atomic writer, so an interrupted
  /// restore still leaves a recoverable file.
  Future<void> createVaultFromRestore({
    required String masterPassphrase,
    required VaultDocument document,
    bool replaceExisting = false,
    VaultStorage? storage,
    String scope = '',
  }) async {
    final target = storage ?? _storage;
    if (target.isKdbx) {
      return createDatabase(
        passphrase: masterPassphrase,
        document: document,
        replace: replaceExisting,
        storage: storage,
        scope: scope,
      );
    }
    if (!replaceExisting && await target.hasAnyVaultFile()) {
      throw const AppException(
        AppErrorCode.validation,
        'A vault already exists on this device. Unlock it before restoring.',
      );
    }
    final assessment = _authService.assess(masterPassphrase);
    if (!assessment.isValid) {
      throw ValidationException(assessment.blockingError!);
    }
    _setBusy(true);
    Uint8List? dataKey;
    try {
      final (file, key) = await _sealNew(masterPassphrase, document);
      dataKey = key;
      await target.writeBytes(file.toBytes());
      if (storage != null) {
        _storage = storage;
        _secureKeyStore.scope = scope;
      }
      _installUnlocked(file: file, document: document, dataKey: key);
    } finally {
      if (dataKey != null && !_isInstalledDataKey(dataKey)) {
        wipeBytes(dataKey);
      }
      _setBusy(false);
    }
  }

  /// A new file of PASSNEST's own format, and the key of its contents.
  Future<(EncryptedVaultFile, Uint8List)> _sealNew(
      String passphrase, VaultDocument document) async {
    final kdf = _cryptoEngine.newVaultKdfParameters();
    final keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
      passphrase: passphrase,
      parameters: kdf,
    );
    try {
      final dataKey = _cryptoEngine.generateDataKey();
      final wrapped = await _cryptoEngine.wrapDataKey(
        keyEncryptionKey: keyEncryptionKey,
        dataKey: dataKey,
        associatedData: EncryptedVaultFile.keyWrapAssociatedDataFor(kdf),
      );
      final payload = await _encryptDocument(
        document: document,
        dataKey: dataKey,
        kdf: kdf,
        writeCounter: 0,
      );
      return (
        EncryptedVaultFile(
          schemaVersion: VaultDocument.currentSchemaVersion,
          writeCounter: 0,
          kdf: kdf,
          wrappedKey: wrapped,
          payload: payload,
        ),
        dataKey
      );
    } finally {
      wipeBytes(keyEncryptionKey);
    }
  }

  /// The open vault as a new file with its own passphrase, in either format.
  Future<Uint8List> exportCopy(
      {required bool ownFormat,
      required String passphrase,
      KdbxKdf? kdf}) async {
    final assessment = _authService.assess(passphrase);
    if (!assessment.isValid) {
      throw ValidationException(assessment.blockingError!);
    }
    final document = requireDocument();
    if (ownFormat) {
      final (file, key) = await _sealNew(passphrase, document);
      wipeBytes(key);
      return file.toBytes();
    }
    final settings = KdbxSettings(
        kdf: kdf ?? await KdbxDatabase.tunedKdf(), cipher: KdbxCipher.aes256);
    final transformed = await KdbxDatabase.transform(
        settings.kdf, KeyFile.compositeKey(password: passphrase));
    return KdbxDatabase.save(document, settings, transformed);
  }

  /// The contents of a database file other than the open one.
  Future<VaultDocument> readDatabase(Uint8List bytes, String passphrase,
      {Uint8List? keyFileKey}) async {
    if (KdbxDatabase.recognizes(bytes)) {
      final composite =
          KeyFile.compositeKey(password: passphrase, keyFileKey: keyFileKey);
      return (await KdbxDatabase.open(bytes, composite)).document;
    }
    final file = EncryptedVaultFile.parse(bytes);
    final keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
      passphrase: passphrase,
      parameters: file.kdf,
    );
    final Uint8List dataKey;
    try {
      dataKey = await _cryptoEngine.unwrapDataKey(
        keyEncryptionKey: keyEncryptionKey,
        wrappedKey: file.wrappedKey,
        associatedData: file.keyWrapAssociatedData,
      );
    } on AuthenticationFailedException {
      throw const InvalidPassphraseException();
    } finally {
      wipeBytes(keyEncryptionKey);
    }
    try {
      return await _decryptDocument(document: file, dataKey: dataKey);
    } finally {
      wipeBytes(dataKey);
    }
  }

  /// Verifies the current master passphrase without changing anything.
  /// Used before destructive operations and before changing the passphrase.
  Future<bool> verifyPassphrase(String passphrase,
      {Uint8List? keyFileKey}) async {
    final current = _file;
    final key = requireDataKey();
    if (_kdbx != null) {
      // After a biometric unlock it is not known whether a key file is part of
      // the key, so the key file must be chosen again before changes.
      final fileKey = keyFileKey ?? _keyFileKey?.bytes;
      if (passphrase.isEmpty && fileKey == null) {
        return false;
      }
      return constantTimeEquals(
          KeyFile.compositeKey(password: passphrase, keyFileKey: fileKey),
          key.bytes);
    }
    if (current == null) {
      throw const VaultLockedException();
    }
    final keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
      passphrase: passphrase,
      parameters: current.kdf,
    );
    try {
      final candidate = await _cryptoEngine.unwrapDataKey(
        keyEncryptionKey: keyEncryptionKey,
        wrappedKey: current.wrappedKey,
        associatedData: current.keyWrapAssociatedData,
      );
      final matches = constantTimeEquals(candidate, key.bytes);
      wipeBytes(candidate);
      return matches;
    } on InvalidPassphraseException {
      return false;
    } finally {
      wipeBytes(keyEncryptionKey);
    }
  }

  /// Re-wraps the existing data key under a new passphrase and a fresh salt.
  /// The vault contents are re-encrypted because the KDF parameters are
  /// authenticated as part of the payload associated data.
  Future<void> changeMasterPassphrase({
    required String currentPassphrase,
    required String newPassphrase,
  }) async {
    if (_kdbx != null) {
      return changeKdbxKey(
        currentPassphrase: currentPassphrase,
        newPassphrase: newPassphrase,
        keyFileKey:
            _keyFileKey == null ? null : Uint8List.fromList(_keyFileKey!.bytes),
      );
    }
    final assessment = _authService.assess(newPassphrase);
    if (!assessment.isValid) {
      throw ValidationException(assessment.blockingError!);
    }
    await _authService.enforceThrottle();
    final verified = await verifyPassphrase(currentPassphrase);
    if (!verified) {
      await _authService.recordFailure();
      throw const InvalidPassphraseException(
          'The current master passphrase is not correct.');
    }
    final document = requireDocument();
    final key = requireDataKey();
    final current = _file;
    if (current == null) {
      throw const VaultLockedException();
    }
    _setBusy(true);
    final kdf = _cryptoEngine.newVaultKdfParameters();
    Uint8List? keyEncryptionKey;
    try {
      keyEncryptionKey = await _cryptoEngine.deriveKeyEncryptionKey(
        passphrase: newPassphrase,
        parameters: kdf,
      );
      final wrapped = await _cryptoEngine.wrapDataKey(
        keyEncryptionKey: keyEncryptionKey,
        dataKey: key.bytes,
        associatedData: EncryptedVaultFile.keyWrapAssociatedDataFor(kdf),
      );
      final nextCounter = current.writeCounter + 1;
      final payload = await _encryptDocument(
        document: document,
        dataKey: key.bytes,
        kdf: kdf,
        writeCounter: nextCounter,
      );
      final next = EncryptedVaultFile(
        schemaVersion: VaultDocument.currentSchemaVersion,
        writeCounter: nextCounter,
        kdf: kdf,
        wrappedKey: wrapped,
        payload: payload,
      );
      await _storage.writeBytes(next.toBytes());
      _file = next;
      await _authService.recordSuccess();
      notifyListeners();
    } finally {
      if (keyEncryptionKey != null) {
        wipeBytes(keyEncryptionKey);
      }
      _setBusy(false);
    }
  }

  void markActivity() {
    if (!isUnlocked) {
      return;
    }
    _lastActivity = _clock();
  }

  /// Clears all sensitive in-memory state. Safe to call repeatedly.
  void lock() {
    if (_state == VaultState.unlocked) {
      SafeLogger.securityEvent('vault_locked');
    }
    _document = null;
    _dataKey?.destroy();
    _dataKey = null;
    _file = null;
    _clearKdbx();
    _lastActivity = null;
    _recoveredFromBackup = false;
    if (_state != VaultState.needsSetup && _state != VaultState.initializing) {
      _state = VaultState.locked;
    }
    notifyListeners();
  }

  /// Removes the vault from this device. Requires an unlocked vault so a
  /// bystander cannot delete the vault from the lock screen.
  Future<void> deleteVault() async {
    if (!isUnlocked) {
      throw const VaultLockedException();
    }
    await _storage.deleteVault();
    await _secureKeyStore.deleteDeviceKey();
    lock();
    _state = VaultState.needsSetup;
    notifyListeners();
  }

  void _clearKdbx() {
    _kdbx = null;
    _transformedKey?.destroy();
    _transformedKey = null;
    _keyFileKey?.destroy();
    _keyFileKey = null;
    _fileDigest = null;
  }

  void _installUnlocked({
    required EncryptedVaultFile file,
    required VaultDocument document,
    required Uint8List dataKey,
  }) {
    _clearKdbx();
    _file = file;
    _document = document;
    _dataKey?.destroy();
    _dataKey = SecretBytes(dataKey);
    _state = VaultState.unlocked;
    _lastActivity = _clock();
    notifyListeners();
  }

  bool _isInstalledDataKey(Uint8List candidate) =>
      _dataKey != null && identical(_dataKey!.bytes, candidate);

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _dataKey?.destroy();
    _dataKey = null;
    _clearKdbx();
    _document = null;
    super.dispose();
  }
}
