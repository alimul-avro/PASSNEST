# TESTING STRATEGY

## 1. Principles

1. Tests exercise the real implementations: real Argon2id, real AES-GCM, real file writes to a
   temporary directory, real backup round-trips. Security behaviour is never proven with mocks of
   the very operation under test.
2. Two narrow fakes are allowed because the platform cannot be driven in a unit test: a
   deterministic key-derivation wrapper (same AEAD, fixed salt cost) and an in-memory
   `SecureKeyStore`. Both are confined to `test/helpers/test_support.dart`.
3. Source-level policy tests guard rules that are easy to regress: no `INTERNET`, no networking
   packages, no direct `print`, no `TODO`, no plaintext in preferences.

## 2. Test layers

| Layer | Location | What it proves |
| --- | --- | --- |
| Crypto | `test/crypto/` | AEAD round-trip, tamper rejection, nonce/key validation, KDF parameter validation, wrong-passphrase failure |
| Generator | `test/generator/` | Length, class inclusion, uniqueness, entropy/strength classification, passphrase word list integrity |
| Vault model | `test/vault/` | JSON round-trip, schema rejection, stats, query matching, duplicate detection, controller CRUD + persistence, session state machine, passphrase change, device-key unlock |
| Backup | `test/backup/` | Envelope validation, tamper detection, wrong passphrase, cross-instance restore, rollback safety |
| Security policy | `test/security/` | No plaintext at rest, auto-lock behaviour, clipboard clearing, biometric gating, offline-only policy |
| Widget (Step 3) | — | Not written yet; planned for keyboard navigation and dialogs |

## 3. Coverage intent by module

- **Crypto engine:** every branch of key validation, including short/long keys, wrong nonce sizes,
  empty plaintext, AAD mismatch, ciphertext bit flips, tag bit flips.
- **KDF parameters:** bounds (memory, iterations, parallelism), JSON round-trip, rejection of
  hostile values that would exhaust a phone.
- **Session:** locked → needs setup / needs unlock transitions, failed-attempt counting, throttling,
  key destruction on lock, stale-key deletion, restore replacement.
- **Controller:** create/update/delete/favorite/category, query reapplication, selection fallback,
  save atomicity, `lastSavedAt` update.
- **Backup:** wrong format, wrong version, missing fields, record count mismatch, tampered header,
  tampered payload, wrong passphrase, successful restore into a second harness.

## 4. What tests cannot prove

- That Windows Hello or Android BiometricPrompt appears and behaves correctly.
- That the OS clipboard actually clears on every OEM build.
- That the app locks when the Windows session is locked without the elapsed-time path.
- That Argon2id timing is acceptable on target hardware.
- That the release APK contains no `INTERNET` permission after merging manifests — inspection and
  `aapt dump permissions` are required in Step 3.

These are stated as unverified rather than asserted.

## 5. Definition of done for Step 3

`flutter analyze` clean, `flutter test` green on Windows, the same suite green on an Android
emulator/host, then device checks for biometrics, clipboard, background lock and restore across
platforms. Only then may a build be described as verified.
