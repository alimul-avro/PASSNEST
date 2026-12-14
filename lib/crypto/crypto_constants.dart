/// Cryptographic algorithm identifiers and versioning.
///
/// PASSNEST does not invent cryptography. Every primitive below is a standard,
/// reviewed construction provided by the `cryptography` package:
///
///  * KDF: Argon2id (RFC 9106) — memory-hard, side-channel resistant variant.
///  * AEAD: AES-256-GCM (NIST SP 800-38D) with 96-bit random nonces and a
///    128-bit authentication tag.
///
/// The numeric values are part of the on-disk format. Changing them requires a
/// new format version and a migration path; they must never be reused with
/// different semantics.
class CryptoConstants {
  const CryptoConstants._();

  /// Current on-disk cryptographic format version.
  static const int cryptoVersion = 1;

  static const String kdfAlgorithm = 'argon2id';
  static const String aeadAlgorithm = 'aes-256-gcm';

  static const int dataKeyLengthBytes = 32; // AES-256
  static const int keyEncryptionKeyLengthBytes = 32;
  static const int saltLengthBytes = 16;
  static const int nonceLengthBytes = 12; // 96-bit GCM nonce
  static const int tagLengthBytes = 16; // 128-bit GCM tag

  /// Vault KDF defaults (OWASP Password Storage Cheat Sheet minimum for
  /// Argon2id: m=19 MiB, t=2, p=1). Pure-Dart Argon2id keeps this usable on
  /// Android mid-range hardware; see AUDIT notes in DECISIONS_LOG.md.
  static const int vaultMemoryKib = 19456;
  static const int vaultIterations = 2;
  static const int vaultParallelism = 1;

  /// Backup KDF defaults. Backups are opened rarely, so a higher memory cost
  /// is affordable and gives more resistance against offline cracking.
  static const int backupMemoryKib = 47104; // 46 MiB
  static const int backupIterations = 3;
  static const int backupParallelism = 1;

  /// Hard limits used when validating parameters read from an untrusted file.
  /// They prevent a malicious file from requesting absurd memory and causing a
  /// denial of service, while still allowing older/stronger parameters.
  static const int minMemoryKib = 8192;
  static const int maxMemoryKib = 1048576; // 1 GiB
  static const int minIterations = 1;
  static const int maxIterations = 20;
  static const int minParallelism = 1;
  static const int maxParallelism = 8;

  /// Maximum number of writes performed with one data key. AES-GCM with random
  /// 96-bit nonces is safe for far more messages, but bounding the count keeps
  /// the probability of a nonce collision negligible (birthday bound) and
  /// gives a deterministic point at which to refuse further writes.
  static const int maxWritesPerDataKey = 1000000;
}
