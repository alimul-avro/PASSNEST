# CHANGELOG

All notable changes to PASSNEST. Format loosely follows Keep a Changelog; versions follow the
project's Stage numbering.

## [1.2.0] - 2027-01-02

PASSNEST now does the daily work of KeePassXC and SnapLock, and opens the same databases.

### Added
- **KeePass databases.** Open, create and edit `.kdbx` files (KDBX 3.1 and 4, AES-256 or ChaCha20, key files). KeePassXC opens what PASSNEST saves. An old PASSNEST vault can be converted, and several databases can be used side by side.
- **PASSNEST files.** A database can also be saved in PASSNEST's own encrypted format (`.passnest`). Make a new one, or save a copy of the open database as `.passnest` or `.kdbx`.
- **Import from other apps**: `.kdbx`, `.passnest`, `.pnvault`, CSV, KeePass XML, and the exports of Bitwarden, 1Password, Proton Pass and Enpass. Add the items to the open database or make a new file from them.
- **View by website**, filter by group including the groups inside it, and search within a group.
- **Local sync.** Your PC and phone exchange changes directly over your own network, encrypted from end to end. Off by default, and it works with Internet access off.
- **Always connected.** With Local sync on, PASSNEST stays in the tray of Windows and keeps a quiet notification on Android. Devices connect by themselves again. Changes travel in the background in both directions, also while PASSNEST is locked: they wait encrypted and show after the unlock. A small message says what arrived.
- **Unlock the PC with your phone.** The phone keeps a passkey for the PC. You compare a number and allow each unlock with your fingerprint. The phone shows a notification when the PC asks.
- **One-time codes** (TOTP), also from a QR code.
- **Passkeys** in the browser on Windows, and for apps and browsers on Android 14 or newer. They are stored the way KeePassXC stores them.
- **Search in autofill**: find any login from the extension and from Android Autofill, without opening the app. PASSNEST asks before it fills a login into a website that it isn't for.
- **Install the extension from the app**: PASSNEST finds your browsers, prepares them and shows the remaining steps.
- **Browser extension 1.0**: offers to save and update logins, fills one-time codes and new passwords, has keyboard shortcuts and ignores clicks that a page tries to trick you into.
- **Password health**, with an optional check against known leaks. Only the first five characters of a hash are sent, and only with Internet access on.
- History of each item, recycle bin, attachments, expiry dates, field references and auto-type on Windows.
- Android Autofill offers to save new logins.
- Export as CSV with the columns of KeePassXC.
- Screen capture protection, and locking together with Windows.

### Security
- Wrong passphrases lead to longer and longer waits: 5 seconds after the third, then 30 seconds, 1, 5 and 15 minutes, and 1 hour. A restart doesn't end the wait.

### Changed
- Opening PASSNEST while it runs shows the window that is already there.
- The app no longer says that it has no network code at all. It lists the three functions that use the network and how to turn each off.

- Automatic updates, when you allow them, also install while PASSNEST stays in the background and is locked.
- The Android app can update a copy that was built on the owner's PC, and keeps its data.

### Not included
- SSH agent, hardware keys such as YubiKey, and website icons.

## [1.1.0] - 2027-01-01

### Added
- **Internet access** switch. PASSNEST makes no connection until you allow it, and contacts only GitHub, for updates only.
- **Update automatically** switch. PASSNEST looks for a new version once a day and installs it while you aren't using it: on Windows when you close it, on Android in the background, downloading on Wi-Fi only.
- **Check for updates** button that downloads the new version and shows what changed.
- The Android app updates itself too, and is now published as a signed APK.

### Security
- Updates are installed only when they are signed with the project's own key. A failed install leaves the old version in place.
- The Android app now has the `INTERNET` permission, which only the updater uses.

## [1.0.2]

- The updater no longer offers the version that is already installed.
- Windows updates are installed only when they match the SHA-256 published by GitHub.
- The app version now matches the release tag (it was still 0.3.0 inside the app).
- Android blocks screenshots and screen recording of the main app and autofill unlock windows.

## [0.3.0] — 2026-11-22 — Step 4: Browser/CSV Import, Cross-Platform Autofill & Windows Icon Fix

### Added

- **Browser Password Import (`lib/import/`, `lib/features/import/`).** Detects installed Chrome,
  Microsoft Edge, Mozilla Firefox, Brave Browser, and Opera; surfaces Downloads export CSV hints
  without reading unchosen files; provides per-browser export guides, preview counts, duplicate
  resolution (`Skip`, `Keep both`, `Update existing`, `Ask individually`), master passphrase
  confirmation, buffer wiping, plaintext CSV deletion warnings, and non-sensitive Import History.
- **Universal CSV Import (`csv_parser.dart`, `csv_format_detector.dart`, `import_service.dart`).**
  RFC 4180 parser supporting UTF-8 & UTF-8 BOM, quoted fields, commas inside values, escaped quotes,
  multiline notes, arbitrary column order, auto-detection for 11 browser/manager formats, manual
  column mapping, off-UI-thread Isolate parsing for large CSVs, cancellation, and atomic encrypted
  vault batch commit with rollback safety.
- **Shared Autofill Domain & Matching Engine (`lib/autofill/`).** Pure-Dart hostname normalizer,
  RFC 3492 Punycode/IDN homograph protection, multi-part public suffix & multi-tenant hosting
  isolation (`github.io`, `vercel.app`, etc.), lookalike rejection, Android package ID matching, and
  deterministic multi-account ranking.
- **Android Native Autofill Service (`android/app/src/main/kotlin/com/passnest/app/autofill/`).**
  Official `AutofillService` (`PassNestAutofillService`) with `AssistStructure` parser for username,
  email, password, and multi-step login forms, volatile non-secret session bridge, fast-path
  `AutofillDispatchActivity`, and full Flutter `AutofillAuthActivity` supporting master passphrase
  and `BiometricPrompt` unlock. Preserves zero `INTERNET` permission.
- **Windows Browser Extension & Local Native Messaging IPC (`browser_extension/`,
  `windows/native_messaging/passnest_nmh.cpp`, `windows/runner/autofill_pipe_server.cpp`).**
  Modular Manifest V3 extension for Edge, Chrome, Brave, and Firefox (`package.ps1`, `package.sh`,
  `register_hosts.ps1`) communicating over stdio Native Messaging and a current-user-SID Windows
  Named Pipe (`PIPE_REJECT_REMOTE_CLIENTS` + 256-bit ephemeral token + origin/browser process
  verification). Zero HTTP servers or network ports.
- **UI/UX sections.** Integrated **Import** (Browser Import, CSV Import, History, Instructions) and
  **Autofill** (Status, Android Setup, Windows Browser Extension Setup with one-click HKCU host
  registration, Supported Browsers, Troubleshooting) into `HomeShell`, `DashboardScreen`, and
  `SettingsScreen`.
- **Automated tests & documentation.** Added 25 new tests across `test/import/csv_import_test.dart`,
  `test/autofill/autofill_matching_test.dart`, and `test/autofill/windows_autofill_ipc_test.dart`
  (total: **175 passed, 0 failed**), plus `IMPORT_FEATURE_GUIDE.md`, `CSV_FORMAT_COMPATIBILITY.md`,
  `ANDROID_AUTOFILL_SETUP.md`, `WINDOWS_AUTOFILL_SETUP.md`, `BROWSER_EXTENSION_GUIDE.md`,
  `AUTOFILL_SECURITY_ARCHITECTURE.md`, `AUTOFILL_TEST_RESULTS.md`, and `IMPORT_TEST_RESULTS.md`.

### Fixed

- **Windows application icon.** Replaced the default Flutter `app_icon.ico` with a multi-resolution
  (16–256 px) PASSNEST shield/lock/nest emblem generated reproducibly by `tool/generate_icons.py`,
  and updated `windows/runner/win32_window.cpp` to register `WNDCLASSEX` with dedicated `hIcon`,
  `hIconSm`, and `WM_SETICON` calls.
- **Windows Chromium Native Messaging host compatibility.** Fixed `passnest_nmh.cpp` to parse
  `chrome-extension://` origins cleanly when Chromium passes `--parent-window=<hwnd>`, and to walk
  up past Chromium's intermediate `cmd.exe` launcher to verify the real browser process.

### Verified (executed)

- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings.
- `flutter test`: **175 passed, 0 failed**.
- `flutter build windows --release`: built `passnest.exe` and `passnest_nmh.exe`; verified embedded
  PASSNEST icon, Named Pipe security, token rotation, and live Native Messaging roundtrips in
  Microsoft Edge and Brave Browser (plus real Edge login-form autofill).
- `flutter build apk --release`: built `app-release.apk` (56.4 MB); verified `PassNestAutofillService`
  and absence of `INTERNET` permission with `aapt2`.
- Existing Windows vault (`%APPDATA%\com.passnest\passnest\passnest.vault`) verified unchanged.

### Not verified

- On-device Android Autofill Service interaction (no Android phone connected over ADB wireless
  debugging during this run).
- Live Google Chrome (`--load-extension` disabled on branded Chrome) and Mozilla Firefox (not
  installed on test PC) browser extension execution.

## [0.2.0] — 2026-11-21 — Step 3: QA audit, security audit, stabilization

### Fixed

- **Vault recovery data loss (High).** A vault left only as the rotated `.bak` file (a crash
  between the two rename steps) was treated as "no vault", so onboarding could create a new empty
  vault over recoverable encrypted data. `VaultStorage.hasAnyVaultFile()` now backs `initialize`,
  `createVault` and `createVaultFromRestore`, with a regression test.
- **Android build was impossible on a current toolchain (High).** Gradle 9.5.0, AGP 9.3.1 and
  Kotlin 2.4.20 replace the Gradle 8.3 / AGP 8.1.0 / Kotlin 1.9.0 set that Flutter 3.50 rejects on
  JDK 21; `compileSdk`/`targetSdk` are 36 (with an override so plugins compiled against 34 still
  work).
- **Missing `android:name="${applicationName}"`** in the manifest, so Flutter's application class
  was never registered.
- **Build reliability on Windows:** the Gradle daemon heap was reduced from 4 GB to 2 GB
  (metaspace 768 MB, 2 workers, in-process Kotlin) after real out-of-memory crashes, and Kotlin
  incremental compilation is disabled because its cache failed to close.
- **Packaging:** generated Windows engine artefacts (`windows/flutter/ephemeral/`), Gradle caches,
  `.qa/`, `*.log` and `hs_err_pid*.log` are now excluded; the archive falls back to `jar` so it uses
  portable `/` separators when Info-ZIP is absent.

### Verified (executed)

- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings, 64 info-level `material.dart`
  deprecations.
- `flutter test`: **150 passed, 0 failed** (149 before the new regression test).
- `flutter build windows --release`: EXE produced and launched; app-support folder created.
- `flutter build apk --release`: universal APK produced, installed on an Android 16 arm64 phone and
  launched with no `FATAL EXCEPTION`; release manifest verified with `aapt` (no `INTERNET`).

### Added

- `SECURITY_AUDIT_REPORT.md`, `VULNERABILITY_REGISTER.md`, `TEST_RESULTS.md`,
  `PLATFORM_COMPATIBILITY.md`, `OFFLINE_VERIFICATION.md`, `KNOWN_LIMITATIONS.md`.
- Regression test for the `.bak`-only vault recovery path.

### Not verified

Full UI automation, on-device biometric prompts, device-to-device backup restore, network-disabled
runtime and Argon2id timing on the phone. See `TEST_RESULTS.md` §5–§8 and `KNOWN_LIMITATIONS.md`.

## [0.2.0] — 2026-11-21 — Step 2: source implementation

### Added

- **Brand and design system.** Exact light/dark palettes, Inter + JetBrains Mono typography,
  4 px spacing scale, 4/8/12/16 radii, 1 px borders, code-drawn shield/nest/keyhole mark with
  lockup and symbol-only variants, and a reusable component library (buttons, cards, inputs,
  segmented control, settings rows, notices, empty states, dialogs, toasts, strength meter).
- **Cryptographic engine.** Argon2id KDF with bounded, versioned parameters; AES-256-GCM AEAD with
  AAD; random 256-bit data key wrapped by a passphrase-derived KEK; constant-time comparison;
  `SecretBytes` zeroization.
- **Encrypted storage.** Single authenticated vault envelope, canonical-JSON AAD, atomic
  temp-write/rotate/rename, `.bak` recovery, write-counter cap, app-private location.
- **Vault domain.** Six record types with templates, custom fields, tags, categories, favorites,
  statistics, duplicate detection, query/search/filter/sort that never matches secret values.
- **Onboarding and unlock.** Welcome, master passphrase creation with confirmation and
  no-recovery acknowledgement, unlock with throttling, biometric unlock, restore entry point.
- **Application flows.** Dashboard, all items, favorites, categories, secure notes, record detail
  (pane and page), record form with inline generator, generator screen, backup & restore,
  restore flow, settings, change passphrase, security information, about.
- **Security services.** Auto-lock (idle, background, resume elapsed), clipboard copy with
  best-effort timed clearing, biometric enrolment in the OS keystore, lock teardown of routes.
- **Backup format.** `passnest.backup` v1 `.pnvault` envelope with separate passphrase, higher KDF
  cost, authenticated metadata, record-count check, restore with new data key and `.bak` rollback.
- **Windows runner.** Generated Flutter 3.50.1 desktop host in `windows/` with the window titled
  PASSNEST; not compiled (no Visual Studio on the authoring machine).
- **Android platform.** Gradle configuration, `FlutterFragmentActivity`, biometric permission only,
  `allowBackup=false`, data-extraction rules excluding the vault, vector launcher icon.
- **Tests (15 files).** Real-crypto AEAD/KDF, generator, record/document/query, controller,
  session, backup codec and restore, plus security tests for plaintext, auto-lock, clipboard,
  biometrics and offline policy.
- **Documentation and tooling.** Requirements, security architecture, threat model, tech stack,
  UI/UX, data model, structure, backup spec, testing strategy, roadmap, decisions log, module
  reference, dependencies, build instructions, security notes, test guide, transfer guide,
  cleanup/package/scaffold/verify scripts.

### Verified

- `dart format` parses all 89 Dart files.
- `flutter analyze`: 0 errors, 0 warnings, 32 info-level notices, all the Flutter 3.50
  `package:flutter/material.dart` rename (the project targets Flutter 3.27+).
- `flutter test`: **149 passed, 0 failed** on Flutter 3.50.1 / Windows x64.
- Real bugs found and fixed by that run: a removed Material icon, a `void` result used as a count,
  a plugin type leaking into tests (now behind a `BiometricPrompt` seam), and three test-helper
  defects.

### Notes and limitations

- **No binaries.** The authoring machine had no Android SDK or Visual Studio build tools; neither
  platform was built or run.
- The Windows runner is generated by `tool/scaffold_windows.sh` on the build machine.
- Step 1 blueprint documents were absent; security-critical choices are recorded as proposals in
  `DECISIONS_LOG.md`.

### Deliberately absent

Cloud sync, accounts, telemetry, analytics, crash reporting, browser autofill, TOTP, import from
other managers, sharing, and any network permission in release builds.

## [0.1.0] — Step 1 (not present in this workspace)

The blueprint stage (product requirements, security architecture, threat model, UI specification,
data model, backup specification, roadmap) was not delivered into this workspace. The corresponding
documents here were reconstructed alongside Step 2 and are marked as such.
