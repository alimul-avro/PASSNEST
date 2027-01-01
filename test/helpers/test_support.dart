import 'dart:io';
import 'dart:typed_data';

import 'package:passnest/application/auth_service.dart';
import 'package:passnest/application/vault_session.dart';
import 'package:passnest/core/security/secure_random.dart';
import 'package:passnest/crypto/crypto_constants.dart';
import 'package:passnest/crypto/kdf_parameters.dart';
import 'package:passnest/crypto/vault_crypto_engine.dart';
import 'package:passnest/data/preferences_store.dart';
import 'package:passnest/data/secure_key_store.dart';
import 'package:passnest/data/vault_storage.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/kdbx/kdbx_ciphers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Real crypto engine with deliberately cheaper KDF parameters so tests stay
/// fast. Crucially, this does NOT mock encryption: every wrap, unwrap, encrypt
/// and decrypt runs through the production Argon2id + AES-256-GCM code.
class FastKdfCryptoEngine extends PassNestCryptoEngine {
  @override
  KdfParameters newVaultKdfParameters() => lowCostParameters();

  @override
  KdfParameters newBackupKdfParameters() => lowCostParameters();
}

KdfParameters lowCostParameters({int iterations = 1, Uint8List? salt}) {
  return KdfParameters(
    algorithm: CryptoConstants.kdfAlgorithm,
    version: CryptoConstants.cryptoVersion,
    memoryKib:
        CryptoConstants.minMemoryKib, // 8 MiB, minimum accepted by the parser
    iterations: iterations,
    parallelism: 1,
    keyLengthBytes: CryptoConstants.keyEncryptionKeyLengthBytes,
    // A random salt by default, like production. Callers that need a fixed salt
    // (determinism tests) pass one explicitly.
    salt: salt ?? SecureRandomSource.bytes(CryptoConstants.saltLengthBytes),
  );
}

/// In-memory secure key store used to exercise biometric flows without a
/// platform keystore. The ciphertext paths stay real; only the OS keystore is
/// replaced, because no keystore exists inside a Dart test process.
class FakeSecureKeyStore extends SecureKeyStore {
  Uint8List? stored;
  final Map<String, String> secrets = <String, String>{};

  @override
  Future<String?> readSecret(String name) async => secrets[name];

  @override
  Future<void> writeSecret(String name, String? value) async =>
      value == null ? secrets.remove(name) : secrets[name] = value;

  @override
  Future<bool> hasDeviceKey() async => stored != null;

  @override
  Future<void> writeDeviceKey(Uint8List keyBytes) async {
    stored = Uint8List.fromList(keyBytes);
  }

  @override
  Future<Uint8List?> readDeviceKey() async => stored;

  @override
  Future<void> deleteDeviceKey() async {
    stored = null;
  }
}

class TestHarness {
  TestHarness._(
    this.directory,
    this.preferences,
    this.storage,
    this.session,
    this.cryptoEngine,
  );

  final Directory directory;
  final PreferencesStore preferences;
  final VaultStorage storage;
  final VaultSession session;
  final VaultCryptoEngine cryptoEngine;

  static Future<TestHarness> create({DateTime Function()? clock}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final sharedPreferences = await SharedPreferences.getInstance();
    final preferences = PreferencesStore(sharedPreferences);
    final directory = await Directory.systemTemp.createTemp('passnest_test_');
    final storage = VaultStorage(directory: directory);
    final engine = FastKdfCryptoEngine();
    final session = VaultSession(
      storage: storage,
      cryptoEngine: engine,
      authService: AuthService(preferences: preferences),
      secureKeyStore: FakeSecureKeyStore(),
      clock: clock,
    );
    await session.initialize();
    return TestHarness._(directory, preferences, storage, session, engine);
  }

  Future<void> dispose() async {
    session.dispose();
    try {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {
      // Best effort in a temporary directory.
    }
  }
}

const String testPassphrase = 'correct horse battery staple 42';

VaultRecord sampleLogin({
  String title = 'GitHub',
  String username = 'octocat@example.com',
  String password = 'Tr0ub4dor&3-unique-value',
  String website = 'https://github.com',
  bool favorite = false,
  List<String> tags = const <String>['work'],
  String? categoryId,
  String notes = '',
}) {
  return VaultRecord(
    // The id must be unique per instance even when two records share a title
    // and identifier (that is exactly the duplicate case under test).
    id: idForUuid(uuidForId(
        'record-${title.toLowerCase()}-${username.hashCode}-${password.hashCode}')),
    type: RecordType.login,
    title: title,
    favorite: favorite,
    tags: List<String>.from(tags),
    categoryId: categoryId,
    notes: notes,
    createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
    updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
    fields: <VaultField>[
      VaultField(
        key: 'username',
        label: 'Username',
        value: username,
        kind: FieldKind.text,
      ),
      VaultField(
        key: 'password',
        label: 'Password',
        value: password,
        kind: FieldKind.secret,
        sensitive: true,
      ),
      VaultField(
        key: 'website',
        label: 'Website',
        value: website,
        kind: FieldKind.url,
      ),
    ],
  );
}
