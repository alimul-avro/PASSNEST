# TEST EXECUTION GUIDE

## 1. Commands

```bash
flutter pub get
flutter analyze                 # static analysis
flutter test                    # full suite
flutter test test/crypto        # one group
flutter test test/security      # security-relevant group
flutter test --coverage         # coverage/lcov.info (needs lcov to render)
```

From a clean checkout, `flutter pub get` resolves the eight runtime packages listed in
`DEPENDENCIES.md`; the tests themselves need nothing else (they use a temporary directory and mock
preferences only).

## 2. What each file covers

| File | Focus |
| --- | --- |
| `test/crypto/vault_crypto_engine_test.dart` | Argon2id determinism/salt sensitivity, key wrapping, AAD mismatch, ciphertext/tag tampering, nonce and key-size validation, envelope round-trip |
| `test/crypto/kdf_parameters_test.dart` | Header parsing, unknown algorithm, future version, memory/iteration/parallelism bounds, salt length/base64, fresh salt per call |
| `test/generator/password_generator_test.dart` | Length, class guarantees, exclusions, ambiguity, impossible configs, custom sets, batch, CSPRNG double for determinism |
| `test/generator/passphrase_generator_test.dart` | Word count, wordlist integrity, separators, capitalisation, digits, entropy comparisons, repeatability with an injected source |
| `test/vault/vault_record_test.dart` | Templates, JSON round-trip, secret-free search text, duplicate keys, initials/subtitle, query filters/sorting, document stats, schema rejection |
| `test/vault/vault_controller_test.dart` | CRUD, favourites, categories, query reapplication, duplicates, persistence, lock/unlock survival |
| `test/vault/vault_session_test.dart` | Create/unlock/wrong passphrase, throttling, key destruction, passphrase change, device-key unlock, header/ciphertext tampering, `.bak` recovery, a `.bak`-only vault never being treated as missing (Step 3 regression test), deletion, write counter/nonce |
| `test/backup/backup_codec_test.dart` | Envelope shape, fresh salt/nonce per backup, wrong passphrase, downgraded KDF cost, tampered metadata, platform label |
| `test/backup/backup_restore_test.dart` | Restore into a second vault, re-encryption (not ciphertext copy), wrong passphrase, rollback safety |
| `test/security/no_plaintext_secrets_test.dart` | Vault and `.bak` bytes contain no title/username/password/notes/tag/passphrase; preferences contain no secrets; key is destroyed on lock |
| `test/security/auto_lock_test.dart` | Background lock, timeout on resume, short suspension, focus loss, manual lock, inactivity ticker |
| `test/security/clipboard_test.dart` | Copy, pending clear, foreign-content protection, zero timeout, repeated copies |
| `test/security/biometric_test.dart` | Availability states, enrolment, failed prompt, stale key, no-prompt-without-enrolment |
| `test/security/offline_policy_test.dart` | Source-level INTERNET policy, forbidden dependencies, no network APIs, logging discipline, no placeholders, manifest hardening, CSPRNG usage |

## 3. Results obtained in this workspace

The authoring machine initially had no SDK. A temporary Flutter SDK (stable 3.50.1, Dart 3.14) was
downloaded into a `.tooling/` folder that is excluded from the deliverable, purely to verify the
source.

| Check | Command | Result |
| --- | --- | --- |
| Parse/format | `dart format --output=none lib test` | 89 files, exit 0 |
| Analysis | `flutter analyze` | **0 errors, 0 warnings**, 32 info-level notices (see below) |
| Tests | `flutter test` | **150 passed, 0 failed**, ~8 s on Windows x64 (Flutter 3.50.0) |

The 32 info notices are all one Flutter 3.50 change: `package:flutter/material.dart` is deprecated
there in favour of a new `material_ui` package. Migrating would raise the minimum SDK to 3.50 and
add a package dependency, so the project keeps the standard Flutter import and declares
**Flutter 3.27+ / Dart 3.6+** (needed for `Color.withValues`). On 3.27–3.46 the same code analyzes
clean with no notices at all.

`flutter analyze --no-fatal-infos` therefore exits 0 on Flutter 3.50.1, and is the recommended CI
gate while that framework rename is pending.

## 4. Fixes made during the first real run

The first execution found and fixed real issues, recorded here so they are not reintroduced:

- `Icons.windows_rounded` no longer exists → `Icons.desktop_windows_rounded`.
- `List.removeWhere` returns `void`; the controller compared its result to `0`.
- Biometric tests referenced `AuthMessages`, which `local_auth` 2.3 does not export → added a
  `BiometricPrompt` seam so tests fake only the dialog.
- A test helper used a fixed KDF salt, so backup salt/uniqueness assertions failed → the helper now
  generates a random salt like production.
- A duplicate-detection test produced records with identical ids; the helper id now includes the
  password hash.
- Two tests asserted impossible conditions (string "TODO" inside `toDouble()`, a comment mentioning
  `INTERNET`) → both now inspect the real declaration/marker.

No test was skipped, weakened or deleted to obtain a green run; the crypto and storage assertions
are unchanged in strength. `dart fix --apply` was then used for safe style fixes (`const`
constructors, unused imports), and the suite was rerun afterwards.

## 5. Continuous integration suggestion

```yaml
# pseudo-CI
- run: flutter pub get
- run: dart format --output=none --set-exit-if-changed lib test
- run: flutter analyze --no-fatal-infos
- run: flutter test --reporter expanded
```

Treat analyzer errors and warnings as build failures. Info-level lints may be tolerated only when
they are pure deprecations from a newer SDK than the project's minimum.

## 6. Not covered

Widget-level interaction tests, platform-channel integration tests (real biometric prompt, real
clipboard clearing, real file picker), release-manifest verification via `aapt`, and Windows/Android
runtime behaviour. These belong to Step 3 and are listed in `DEVELOPMENT_ROADMAP.md`.
