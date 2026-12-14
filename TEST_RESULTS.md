# TEST RESULTS — STEP 3

Every row is an executed command or observation. Nothing here is inferred from source reading
alone. Status vocabulary: **PASS** (executed and passed), **FAIL** (executed and failed, then fixed
and re-run where noted), **PARTIALLY VERIFIED** (only part of the behaviour was exercised),
**NOT TESTED** (not executed, with the reason).

## 1. Automated checks

| # | Check | Command | Result | Status |
| --- | --- | --- | --- | --- |
| 1 | Dependency resolution | `flutter pub get` | 18 packages have newer *major* versions outside the constraints; resolution succeeded | PASS |
| 2 | Static analysis | `flutter analyze --no-fatal-infos` | exit 0 — **0 errors, 0 warnings**, 64 info-level `material.dart` deprecation notices | PASS |
| 3 | Full test suite | `flutter test` | **150 passed, 0 failed** (≈8 s) | PASS |
| 4 | Vault session group | `flutter test test/vault/vault_session_test.dart` | 20 passed (19 before the new `.bak` regression test) | PASS |
| 5 | Windows release build | `flutter build windows --release` | `build\windows\x64\runner\Release\passnest.exe` | PASS |
| 6 | Windows launch smoke test | start `passnest.exe`, wait 10 s | process alive (PID recorded, ~110 MB resident), `%APPDATA%\com.passnest\passnest\` created | PASS |
| 7 | Android release build | `flutter build apk --release` | `build\app\outputs\flutter-apk\app-release.apk` (55.7 MB, universal: arm64-v8a, armeabi-v7a, x86_64) | PASS (after 6 fixes, see below) |
| 8 | APK manifest inspection | `aapt dump badging` / `dump permissions` | `compileSdkVersion 36`, `targetSdkVersion 36`, `sdkVersion 24`, label `PASSNEST`, versionCode 2 / 0.2.0; permissions: `USE_BIOMETRIC`, `USE_FINGERPRINT`, internal dynamic-receiver — **no INTERNET** | PASS |
| 9 | Install on device | `adb -s 192.168.10.211:43009 install -r …` | `Success` | PASS |
| 10 | Launch on device | `am start` + `pidof` + `logcat` | running process, no `FATAL EXCEPTION`, no `E/flutter` | PASS |

### Failures encountered and fixed during this step

| # | Failure | Cause | Fix | Re-verified |
| --- | --- | --- | --- | --- |
| F1 | Kotlin daemon "Could not close incremental caches … class-attributes.tab" | Kotlin 2.x incremental cache on Windows | `kotlin.incremental=false` | Build passes |
| F2 | `Java/Gradle incompatibility: Java 21 vs Gradle 8.3` | Project pinned Gradle 8.3 | Gradle 9.5.0 (Flutter 3.50 minimum 9.3.1) | Build passes |
| F3 | Kotlin plugin rejected AGP 8.1.0 (min 8.5.2) | Stale AGP | AGP 9.3.1 / Kotlin 2.4.20 | Build passes |
| F4 | Gradle daemon disappeared, `hs_err_pid*.log` "insufficient memory" | 4 GB heap + other apps; system commit exhausted | Smaller heap, workers 2, in-process Kotlin | Build passes |
| F5 | `file_picker` compiled against android-34, lifecycle requires 36 | Plugin AAR metadata | `compileSdk = 36` for all subprojects | Build passes |
| F6 | `Cannot run Project.afterEvaluate(Closure) when the project is already evaluated` | Ordering vs `evaluationDependsOn(":app")` | Override registered before the force-evaluation block | Build passes |

No test was deleted, skipped or weakened. The suite grew from 149 to 150 tests.

## 2. Cryptographic verification

| Behaviour | How | Status |
| --- | --- | --- |
| Argon2id determinism / salt sensitivity | `test/crypto/vault_crypto_engine_test.dart` | PASS |
| Key wrap / unwrap, AAD mismatch rejected | same | PASS |
| Ciphertext and tag tampering rejected | same | PASS |
| Nonce/key-length validation | same | PASS |
| KDF bounds, unknown algorithm, future version, fresh salt | `test/crypto/kdf_parameters_test.dart` | PASS |
| Passphrase change re-wraps and preserves records | `test/vault/vault_session_test.dart` | PASS |
| Constant-time comparison for passphrase verify | source review of `key_comparison.dart` + test | PASS (review) |
| Argon2id timing on target hardware | — | **NOT TESTED** (no benchmark run) |

## 3. Encrypted storage

| Behaviour | How | Status |
| --- | --- | --- |
| No plaintext in vault file or `.bak` | `test/security/no_plaintext_secrets_test.dart` | PASS |
| No secrets in preferences | same | PASS |
| Key destroyed on lock | same | PASS |
| Atomic write + `.bak` recovery | `test/vault/vault_session_test.dart` | PASS |
| Crash window leaving only `.bak` | new regression test | PASS (after fix V-01) |
| Corruption of both files reported, not silently recreated | `test/vault/vault_session_test.dart` | PASS |

## 4. Backup / restore

| Behaviour | How | Status |
| --- | --- | --- |
| Envelope shape, fresh salt/nonce per backup | `test/backup/backup_codec_test.dart` | PASS |
| Wrong backup passphrase rejected | same | PASS |
| Downgraded KDF evidence / tampered metadata rejected | same | PASS |
| Restore into a second vault re-encrypts (no ciphertext copy) | `test/backup/backup_restore_test.dart` | PASS |
| Rollback safety on failed restore | same | PASS |
| Windows-vault → Android-app restore (device to device) | — | **NOT TESTED**: required driving the OS file picker on both platforms |
| Backup format interoperability | Both platforms are built from the same pure-Dart `BackupCodec`; format is byte-identical by construction and covered by the codec tests | **PARTIALLY VERIFIED** |

## 5. Functional / UI

| Behaviour | How | Status |
| --- | --- | --- |
| Windows app launches, storage folder created | process + `%APPDATA%` inspection | PASS |
| Android app launches, no crash | `pidof`, `logcat` | PASS |
| Onboarding screen renders (dark theme, portrait and landscape) | screenshots taken via `adb screencap` | PASS (visual) |
| Master-passphrase form: strength meter, checklist, disabled action until valid | screenshot after typing 16-character passphrase (95 bits, "Excellent") | PASS (visual) |
| Vault creation end-to-end on device | — | **PARTIALLY VERIFIED**: reached the form and filled the first field; `adb` text injection did not reliably move focus to the confirm field, so the vault was not created on the phone |
| Record CRUD, search, sort, categories, tags, custom fields | `test/vault/*` | PASS (unit level) |
| Every screen's layout, dialogs, keyboard shortcuts, window resize | — | **NOT TESTED** (would need scripted UI automation on both platforms) |
| Light theme / theme switching on device | — | **NOT TESTED** (device was in dark theme) |

## 6. Clipboard and auto-lock

| Behaviour | How | Status |
| --- | --- | --- |
| Copy, timer clear, foreign-content protection, zero timeout | `test/security/clipboard_test.dart` | PASS |
| Inactivity, background, resume-elapsed, manual lock | `test/security/auto_lock_test.dart` | PASS |
| Real system clipboard cleared on a device | — | **NOT TESTED** (needs a running session and manual clipboard inspection) |
| Windows session lock | No WTS hook; covered by lifecycle + elapsed-time logic | **PARTIALLY VERIFIED** (logic tested, real session lock not) |

## 7. Biometrics

| Behaviour | How | Status |
| --- | --- | --- |
| Availability states, enrolment, failed prompt, stale key, no-prompt-without-enrolment | `test/security/biometric_test.dart` (real keystore path, faked dialog only) | PASS |
| Windows Hello prompt | — | **NOT TESTED** |
| Android BiometricPrompt (fingerprint/face) on device | — | **NOT TESTED** |
| Biometric enrolment change invalidation | Logic covered by stale-key test | **PARTIALLY VERIFIED** |

## 8. Offline policy

| Behaviour | How | Status |
| --- | --- | --- |
| No network APIs / forbidden dependencies / manifest hardening | `test/security/offline_policy_test.dart` | PASS |
| Release APK requests no `INTERNET` | `aapt dump permissions` | PASS |
| App works with networking disabled | — | **NOT TESTED**: disabling this machine's/phone's network was out of scope for an unattended run |

## 9. Totals

- Automated tests: **150 passed, 0 failed, 0 skipped**.
- Analyzer: **0 errors, 0 warnings**.
- Builds produced: **2** (Windows EXE, universal APK).
- Device: **1** Android 16 arm64 phone, installed and launched.
