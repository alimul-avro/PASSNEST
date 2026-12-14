# SECURITY AUDIT REPORT — STEP 3

Date: 2026-11-21
Auditor: automated coding agent (source review + executed tests + executed builds)
Scope: complete PASSNEST source at `D:\Projects\PASSNEST\PASSNEST` (Step 2 deliverable)

> **Honest claim boundary.** This is a source-level security review with executed tests and
> executed builds. It is **not** an independent professional penetration test, not a
> cryptographic certification and not a formal third-party audit. Nothing in this document
> should be read as one.

## 1. Environment actually used

| Tool | Version observed | Used for |
| --- | --- | --- |
| Flutter | 3.50.0 stable (Dart 3.14.0) | analyze, test, Windows build, APK build |
| Visual Studio | 2022 Community 17.14, Windows 10 SDK 10.0.26100 | Windows C++ runner build |
| Android SDK | platform 34/35/36, build-tools 36.1.0, NDK 27/28 | APK build |
| JDK | Temurin 21.0.13 | Gradle |
| Device | Redmi/Vivo `M2101K6I`, Android 16 (API 36), arm64-v8a | install + launch |
| Host | Windows 11 (26H2), x64, 16 GB RAM | everything |

## 2. Cryptographic audit

| # | Requirement | Result | Evidence |
| --- | --- | --- | --- |
| C1 | Master passphrase never stored | **PASS** | `VaultSession` keeps it only as a method argument; no field, preference, log or exception carries it. `test/security/no_plaintext_secrets_test.dart` asserts vault, `.bak` and preferences contain no passphrase. |
| C2 | No hardcoded encryption keys | **PASS** | Only algorithm identifiers and KDF cost constants exist (`crypto_constants.dart`). Data key is `SecureRandomSource.bytes(32)` per vault. |
| C3 | CSPRNG only | **PASS** | `Random.secure()` (BCryptGenRandom / /dev/urandom) is the single source; `random_source.dart` is the only seam and tests inject a deterministic double only in generator tests. |
| C4 | Salt generation correct | **PASS** | 16 random bytes per vault creation, per passphrase change and per backup. `test/crypto/kdf_parameters_test.dart` asserts a fresh salt per call; the Step 2 fixed-salt test helper bug is fixed. |
| C5 | Nonce uniqueness | **PASS (with bound)** | 96-bit random nonce per encryption; every vault write uses a new nonce (asserted by `vault_session_test`). Write counter is authenticated in AAD and capped at 1,000,000 writes per data key. Random 96-bit nonces with that bound keep collision probability negligible. |
| C6 | Tag verified before plaintext accepted | **PASS** | `AeadCipher.decrypt` throws `AuthenticationFailedException` on any failure; no plaintext escapes unauthenticated input. Verified by tampered-ciphertext and tampered-header tests. |
| C7 | Modified ciphertext rejected | **PASS** | `test/crypto/vault_crypto_engine_test.dart` (AAD mismatch, tag flip) and `vault_session_test` (header tamper, payload tamper). |
| C8 | Wrong passphrase exposes no partial plaintext | **PASS** | Key unwrap fails first; `unlock()` never reaches payload decryption. `documentOrNull` stays `null`. |
| C9 | Metadata validated | **PASS** | `KdfParameters.fromJson` and `EncryptedVaultFile.parse` validate algorithm, version, memory/iteration/parallelism bounds, key length, salt length, schema version and write counter. Stored parameters are authenticated as AAD, so a downgrade attempt fails decryption rather than silently lowering cost. |
| C10 | Unsupported algorithm/version rejected safely | **PASS** | Explicit `UnsupportedFormatException` / `UnsupportedVersionException`; no fallback path. |
| C11 | Keys never logged | **PASS** | `SafeLogger` emits fixed event names only (verified by the offline/logging policy test). |
| C12 | Error messages expose no secrets | **PASS** | `safeErrorMessage` maps to user-facing text; `InvalidPassphraseException` deliberately does not distinguish "wrong passphrase" from "modified header". |
| C13 | Sensitive buffers cleared (best effort) | **PASS (bounded)** | KEK, plaintext, password bytes and data key are zeroed (`wipeBytes`, `SecretBytes.destroy`). Dart cannot guarantee removal of VM/GC copies; stated in `SECURITY_IMPLEMENTATION_NOTES.md` and in the UI. |

Key hierarchy verified: passphrase → Argon2id (19 MiB, t=2, p=1) → 32-byte KEK → wraps random
32-byte data key (AES-256-GCM, AAD = format + KDF metadata) → data key encrypts the vault payload
(AAD = format + KDF + schema version + write counter). Parameter rationale (OWASP Argon2id minimum
for the vault, higher cost for rarely opened backups) is documented in `crypto_constants.dart` and
`DECISIONS_LOG.md`.

**No critical cryptographic flaw was found.** One design trade-off is recorded as a residual risk,
not a defect: see V-10 in `VULNERABILITY_REGISTER.md` (the OS-keystore-protected device key *is*
the vault data key, so biometrics release the raw data key after a successful OS prompt).

## 3. Encrypted storage audit

- Storage is a single AEAD-sealed JSON envelope (`passnest.vault`) in the per-user app support
  directory. There is **no SQLite/SQLCipher**, therefore no WAL, journal, temporary database or
  column-level-only encryption to confuse with full-database encryption.
- Writes are atomic: full encrypted payload → `*.tmp-<random>` → rotate current to `.bak` →
  rename. Only ciphertext touches temporary files.
- Verified by executed tests: vault/bak bytes contain no title, username, password, notes, tags or
  passphrase; preferences hold no secrets; key material is destroyed on lock.
- **Defect found and fixed:** if the process died between "rotate to `.bak`" and "rename tmp into
  place", only `.bak` remained, `VaultStorage.exists()` returned false, the app showed onboarding,
  and creating a new vault could replace recoverable encrypted data. Fixed by
  `VaultStorage.hasAnyVaultFile()` (used by `initialize`, `createVault`, `createVaultFromRestore`)
  with a regression test proving the `.bak`-only vault is recovered, not overwritten. See V-02.

## 4. Backup and restore security

- Backup is a separate passphrase-derived key (Argon2id 46 MiB, t=3) with a fresh salt and nonce;
  the header (format, schema, platform, app version, record count, KDF) is authenticated as AAD.
- Wrong passphrase → `InvalidBackupPassphraseException`; tampered metadata → authentication failure;
  newer format/schema → explicit unsupported-version error; record count is cross-checked against
  the decrypted document.
- No device-bound material is written into a backup, so cross-platform use is possible; restore
  re-encrypts with a fresh vault key and the user's new master passphrase.
- Restore never applies automatically; it requires an explicit confirmation and the previous file
  is retained as `.bak`.
- Tests: `test/backup/*` (envelope shape, fresh salt/nonce, wrong passphrase, KDF downgrade,
  tampered metadata, restore into a second vault, re-encryption, rollback safety).

## 5. Offline-only audit

See `OFFLINE_VERIFICATION.md`. Summary: no HTTP/socket/webview/analytics/crash SDK in source or
lockfile; release manifest requests only `USE_BIOMETRIC` (+ `USE_FINGERPRINT` added by
`local_auth`) and **no** `INTERNET`. Verified with `aapt dump permissions` on the built APK.

## 6. Automated test evidence

`flutter analyze --no-fatal-infos` → exit 0 (0 errors, 0 warnings, 64 info-level Flutter 3.50
`material.dart` deprecations). `flutter test` → **150 passed, 0 failed**.

## 7. Residual risk summary

Family/custody: if the operating-system account is already compromised, an unlocked vault or the
keystore-protected device key is reachable — inherent to any local password manager. No plaintext
data was found at rest. Backup files are only as safe as their passphrase. Android clipboard, IME
and notification surfaces are outside app control. Details in `KNOWN_LIMITATIONS.md`.
