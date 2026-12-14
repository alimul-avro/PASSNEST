# TECH STACK

## 1. Language and framework

| Item | Choice | Notes |
| --- | --- | --- |
| Language | Dart 3.6+ | Sound null safety, no `dart:mirrors`, no reflection |
| Framework | Flutter 3.27+ | Material 3 widgets, single codebase for Windows and Android |
| State | `ChangeNotifier` + `InheritedWidget` | No state-management package; the graph is small and explicit |
| Persistence | One AES-GCM file + `shared_preferences` for UI settings | No database, no plaintext sidecars |
| Crypto | `cryptography` 2.7 (pure Dart) | Argon2id + AES-256-GCM |
| Platform integration | `local_auth`, `flutter_secure_storage`, `path_provider`, `file_picker` | Local channels only |
| Testing | `flutter_test` | Real crypto/storage in tests |

## 2. Why Flutter

- One implementation of the vault, crypto and UI logic for both required platforms, which keeps the
  encrypted format byte-identical and removes an entire class of divergence bugs.
- Mature Windows desktop support (Win32 runner, DPAPI access through plugins).
- No JavaScript runtime, no web view, no bundled browser engine in the data path.
- Strong static typing and a strict analyzer configuration.

## 3. Platform requirements

### Windows

- Windows 10 1809 (build 17763) or newer, x64.
- Visual Studio 2022 with "Desktop development with C++" (build machine only).
- WebView2 is **not** required (no web content).
- App data: `%APPDATA%\com.passnest\passnest\` (path resolved through `path_provider`).

### Android

- Android 6.0 (API 23) or newer.
- `compileSdk 34`, `targetSdk 34`, `minSdk 23`.
- Kotlin 1.9, AGP 8.1, Gradle 8.3, JDK 17 for the build machine.
- `MainActivity` extends `FlutterFragmentActivity` (required by `local_auth`).
- Biometric unlock needs an enrolled strong biometric; otherwise the passphrase is used.

## 4. Build toolchain versions captured in source

| File | Value |
| --- | --- |
| `android/settings.gradle` | AGP 8.1.0, Kotlin 1.9.0 |
| `android/gradle/wrapper/gradle-wrapper.properties` | Gradle 8.3 |
| `android/app/build.gradle` | compileSdk 34, minSdk 23, targetSdk 34, Java/Kotlin 11 |
| `pubspec.yaml` | Dart `>=3.6.0 <4.0.0`, Flutter `>=3.27.0` |

If the installed Flutter expects newer Gradle/AGP, run `flutter create --platforms=android .` in a
scratch copy and merge the generated Gradle files; do not downgrade Flutter to match the project.

## 5. Deliberate exclusions

| Excluded | Reason |
| --- | --- |
| SQLite / SQLCipher | Introduces plaintext journals and native build complexity; a single AEAD file is simpler to audit |
| `flutter_secure_storage` for the whole vault | Keystore is for small secrets; large blobs are slow and opaque |
| Riverpod/Bloc/GetX | Unnecessary surface area for this graph |
| `http`, `dio`, Firebase, Sentry | Network and telemetry are prohibited |
| `url_launcher` | No external navigation is needed; links are shown as text |
| Code generation (`build_runner`) | Keeps the source inspectable without generated artefacts |

## 6. Code quality configuration

`analysis_options.yaml` enables `flutter_lints`, treats several classes of issue as errors
(argument errors, unused imports are flagged), and forbids `print` by convention plus
`test/security/offline_policy_test.dart`. Formatting is enforced by `dart format`.
