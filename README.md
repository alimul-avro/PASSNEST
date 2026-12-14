# PASSNEST

**Your Passwords. Your Privacy. Your Nest.**

PASSNEST is an offline-first, privacy-focused password manager for **Windows Desktop** and
**Android**. It keeps passwords, secure notes, identification details, recovery codes, Wi-Fi
credentials and software licenses in one encrypted vault that never leaves the device.

- No account, no cloud sync, no server, no telemetry, no analytics, no ads.
- Argon2id key derivation, AES-256-GCM authenticated encryption.
- Portable encrypted backups for moving between Windows and Android.
- Light, dark and system themes following the PASSNEST brand system.

---

## Project status (STEP 3 — audit and stabilization)

Both platform binaries were **built and launched** in Step 3, and the audit found and fixed real
defects (including a vault-recovery data-loss edge case and a completely broken Android build
configuration). Runtime UI automation is still partial: see
[TEST_RESULTS.md](TEST_RESULTS.md) for exactly what was and was not executed.

| Area | State |
| --- | --- |
| Dart source (`lib/`, 74 files) | Implemented, audited |
| Automated tests (`test/`, 15 files) | **150 passing, 0 failed** on Flutter 3.50.0 |
| Static analysis | **0 errors, 0 warnings** (64 info-level Flutter 3.50 `material.dart` deprecations) |
| Windows release EXE | **Built and launched** — `build\windows\x64\runner\Release\passnest.exe` |
| Android release APK | **Built, installed and launched** on Android 16 arm64 — `build\app\outputs\flutter-apk\app-release.apk` |
| Android toolchain | Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20, compileSdk/targetSdk 36 |
| Security audit | Source-level review + executed tests; **not** an independent audit |

Step 3 documents: [SECURITY_AUDIT_REPORT.md](SECURITY_AUDIT_REPORT.md),
[VULNERABILITY_REGISTER.md](VULNERABILITY_REGISTER.md), [TEST_RESULTS.md](TEST_RESULTS.md),
[PLATFORM_COMPATIBILITY.md](PLATFORM_COMPATIBILITY.md),
[OFFLINE_VERIFICATION.md](OFFLINE_VERIFICATION.md), [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md).

> There is no passphrase reset. The master passphrase and your encrypted backups are the only
> ways back into a vault. This is a design decision, not an omission.

---

## Quick start (on a machine with Flutter)

```bash
flutter --version          # Flutter 3.27+ / Dart 3.6+
flutter pub get

# Windows runner scaffolding (once, only needed on the build PC):
bash tool/scaffold_windows.sh

flutter analyze
flutter test
flutter run -d windows     # or: flutter run -d <android-device>
```

Full details, including Android signing and release builds, are in
[BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md).

---

## Architecture at a glance

```
lib/
  core/         cross-cutting: errors, CSPRNG, metrics, validation, safe logging
  crypto/       Argon2id KDF, AES-256-GCM AEAD, key wrapping, constant-time compare
  data/         encrypted vault envelope, atomic file writes, preferences, keystore
  domain/       framework-light models, record templates, generator, strength scoring
  backup/       portable encrypted backup format, export/import, file gateway
  application/  session + key lifecycle, CRUD controller, biometrics, clipboard, auto-lock
  design/       palette, typography, theme, components, brand mark
  features/     onboarding, unlock, shell, dashboard, vault, generator, backup, settings
test/           real-crypto, real-storage tests plus source-level policy tests
```

The master passphrase is only ever a method argument. It derives a key-encryption key that wraps
a random data key; the data key encrypts the vault. See
[SECURITY_ARCHITECTURE.md](SECURITY_ARCHITECTURE.md) and
[SECURITY_IMPLEMENTATION_NOTES.md](SECURITY_IMPLEMENTATION_NOTES.md).

## Documentation

| Document | Purpose |
| --- | --- |
| [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md) | Scope, workflows, acceptance criteria |
| [SECURITY_ARCHITECTURE.md](SECURITY_ARCHITECTURE.md) | Key hierarchy, algorithms, on-disk formats |
| [THREAT_MODEL.md](THREAT_MODEL.md) | Assets, adversaries, mitigations, residual risk |
| [TECH_STACK.md](TECH_STACK.md) | Frameworks, packages, platform requirements |
| [UI_UX_SPECIFICATION.md](UI_UX_SPECIFICATION.md) | Brand tokens, layouts, screen inventory |
| [DATA_MODEL.md](DATA_MODEL.md) | Record schema, serialization, migrations |
| [PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md) | Layering rules and dependency direction |
| [BACKUP_RESTORE_SPECIFICATION.md](BACKUP_RESTORE_SPECIFICATION.md) | Portable backup format and flows |
| [TESTING_STRATEGY.md](TESTING_STRATEGY.md) | Test layers and coverage intent |
| [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) | Steps 1–5 and what remains |
| [DECISIONS_LOG.md](DECISIONS_LOG.md) | Decisions taken, and the ones needing approval |
| [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) | What exists, what was not verified |
| [MODULE_REFERENCE.md](MODULE_REFERENCE.md) | File-by-file responsibilities and APIs |
| [DEPENDENCIES.md](DEPENDENCIES.md) | Every package, why it is present, permissions |
| [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md) | Exact commands for the main PC |
| [SECURITY_IMPLEMENTATION_NOTES.md](SECURITY_IMPLEMENTATION_NOTES.md) | How security is implemented, limits |
| [TEST_EXECUTION_GUIDE.md](TEST_EXECUTION_GUIDE.md) | How to run each test group |
| [SOURCE_TRANSFER_GUIDE.md](SOURCE_TRANSFER_GUIDE.md) | Packaging and moving the source |
| [CHANGELOG.md](CHANGELOG.md) | What changed in this step |
| [VERIFICATION_REPORT.md](VERIFICATION_REPORT.md) | Exact commands and results from the verification run |

## Verified offline behaviour

`android/app/src/main/AndroidManifest.xml` requests no `INTERNET` permission (only
`debug/AndroidManifest.xml` does, for the Flutter debug VM service). No HTTP client, socket,
web view, analytics or crash-reporting package is a dependency. `test/security/offline_policy_test.dart`
enforces these rules on every test run.

## Licence and assets

Bundled fonts are Inter and JetBrains Mono (SIL Open Font License). The brand mark is drawn in
code (`lib/design/brand/passnest_logo.dart`), so there are no binary logo dependencies.
