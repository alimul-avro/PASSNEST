# VERIFICATION REPORT

Evidence gathered on the authoring machine (`D:\PASSNEST`, Windows x64) before hand-off.
Nothing below is inferred: each line is the observed result of the command next to it.

## 1. Environment

| Tool | Version / availability |
| --- | --- |
| Flutter | 3.50.1 stable (temporary SDK, downloaded for verification only) |
| Dart | 3.14.0 (bundled) |
| Git | 2.56.0.windows.2 |
| Android SDK | **Not installed** |
| Visual Studio C++ | **Not installed** |

The temporary SDK lived in `.tooling/`, is git-ignored, was excluded from the source package and
has been deleted after verification. The project itself requires Flutter 3.27+ / Dart 3.6+.

## 2. Commands and results

| # | Command | Exit | Result |
| --- | --- | --- | --- |
| 1 | `dart format --output=none lib test` | 0 | 89 Dart files parse and format |
| 2 | `flutter pub get` | 0 | Dependencies resolved; `pubspec.lock` written |
| 3 | `flutter analyze` | 1 | **0 errors, 0 warnings**, 32 infos (all: `flutter/material.dart` deprecated by Flutter 3.50 in favour of `material_ui`) |
| 4 | `flutter analyze --no-fatal-infos` | **0** | Same 32 infos, zero errors/warnings |
| 5 | `flutter test` | **0** | **149 tests passed, 0 failed** (~16 s) |
| 6 | `bash tool/verify_project.sh` | 0 | **20 checks, 0 failures** |
| 7 | `bash tool/scaffold_windows.sh` | 0 | `windows/` runner generated; window title `PASSNEST` |
| 8 | `bash tool/package_source.sh` | 0 | 158 files staged, `SHA256SUMS.txt` written, archive created |

## 3. Test coverage by group (all passing)

| Group | Files | What ran |
| --- | --- | --- |
| Crypto | 2 | Real Argon2id + AES-256-GCM: determinism, salt sensitivity, wrapping, AAD, tamper detection, nonce/key validation, envelope round-trip, KDF bounds |
| Generator | 2 | Length, class guarantees, exclusions, ambiguity, impossible configs, wordlist integrity, separators, determinism with an injected source |
| Vault | 3 | Templates, JSON, secret-free search, duplicates, query sorting, CRUD, persistence, session states, passphrase change, device-key unlock, `.bak` recovery, write counters |
| Backup | 2 | Envelope, fresh salt/nonce, wrong passphrase, KDF downgrade, metadata tamper, cross-instance restore, re-encryption, rollback safety |
| Security | 5 | No plaintext at rest or in preferences, auto-lock triggers, clipboard clearing, biometric gating, offline/no-placeholder policy |

## 4. Defects found and fixed by the real run

1. `Icons.windows_rounded` was removed from Material → `Icons.desktop_windows_rounded`.
2. `List.removeWhere` returns `void`; `VaultController.deleteRecord` compared its result to `0`.
3. Biometric tests imported `AuthMessages`, which `local_auth` 2.3 does not export → introduced a
   `BiometricPrompt` seam; tests fake only the dialog, never the crypto or the keystore.
4. The test helper used one fixed KDF salt, invalidating salt/uniqueness assertions → now random.
5. Duplicate-detection test created records with identical ids → helper id includes the password.
6. Two policy assertions matched comments/substrings (`INTERNET` in a comment, "TODO" in
   `toDouble()`) → now match the actual permission declaration and whole-word markers.
7. Three unused imports were removed; `const` suggestions applied with `dart fix`.

No test was skipped, weakened or removed to obtain a passing run.

## 5. Not verified

- `flutter build windows` / `flutter build apk` — neither toolchain is installed here.
- Any runtime behaviour on Windows or Android (window, layout, biometrics, clipboard, locking,
  backup file dialog).
- Release APK merged manifest — requires the Android SDK.
- Argon2id timing on target hardware.

These are the Step 3 acceptance items in `PRODUCT_REQUIREMENTS.md` §7 and
`DEVELOPMENT_ROADMAP.md`.

## 6. Integrity

`tool/package_source.sh` prints the SHA-256 of the generated `SHA256SUMS.txt`; every packaged file
is listed there and can be checked with `sha256sum -c SHA256SUMS.txt`.
