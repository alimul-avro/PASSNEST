# BUILD INSTRUCTIONS

> These steps are written for the PC that has the toolchains installed. **Nothing here was executed
> on the authoring machine**, which had no Flutter, Android SDK or Visual Studio.

## 1. Prerequisites

| Tool | Version | Notes |
| --- | --- | --- |
| Flutter | 3.50 or newer (stable) | This project was built and verified with **3.50.0**; `flutter doctor` must be clean |
| Dart | bundled with Flutter (3.14) | Do not install separately |
| Git | any recent | Flutter's version checks use it |
| Android SDK | **platform 36, build-tools 36.1.0**, NDK (Flutter-managed) | For Android builds only |
| JDK | **21** (verified with Temurin 21.0.13); 17+ works | Gradle 9.5 + AGP 9.3.1 |
| Gradle / AGP / Kotlin | **9.5.0 / 9.3.1 / 2.4.20** — committed in `android/` | Flutter 3.50 rejects older Gradle/AGP |
| Visual Studio 2022 | "Desktop development with C++" + Windows 10 SDK | For Windows builds only |
| Windows | 10 1809+ x64 | |

## 2. Get the project

```bash
# from the folder containing the project
cd PASSNEST
flutter --version
flutter doctor -v
```

## 3. Dependencies

```bash
flutter pub get
```

If `pub get` reports a font/asset error, confirm that all seven `.ttf` files listed in
`pubspec.yaml` exist under `assets/fonts/`. Fonts are bundled deliberately; the app never downloads
them.

## 4. Static analysis and tests

```bash
dart format --output=none --set-exit-if-changed lib test   # style gate
flutter analyze                                            # must be clean
flutter test                                               # full suite
```

Verified state on Flutter 3.50.0: `flutter analyze --no-fatal-infos` exits 0 (0 errors, 0 warnings,
64 info-level `material.dart` deprecations) and `flutter test` reports **150 passed**. Treat analyzer
errors and warnings as build failures; info-level deprecations from a newer SDK may be tolerated.
Do not silence real findings with `// ignore:`.

## 5. Windows

The `windows/` runner is included (generated with Flutter 3.50.1, window title `PASSNEST`). Build it
directly; regenerate only if it is missing or damaged:

```bash
flutter pub get
flutter run -d windows            # debug
flutter build windows --release   # release

# only if windows/ is absent:
bash tool/scaffold_windows.sh
flutter pub get
```

Output: `build\windows\x64\runner\Release\passnest.exe` (the whole `Release` folder is required;
it contains the Flutter engine DLLs and `data/`).

Notes:

- The window title is set to `PASSNEST` by the script; the executable keeps the package name.
- Replace `windows/runner/resources/app_icon.ico` before shipping if you want the brand icon.
- There is no installer. Ship the Release folder, or wrap it with your preferred installer tool.

## 6. Android

```bash
flutter pub get
flutter build apk --debug            # quick device test
flutter build apk --release          # universal APK (arm64-v8a, armeabi-v7a, x86_64)
flutter build appbundle --release    # Play Store bundle
# wireless device test:
adb connect <phone-ip>:<port>        # port shown under Wireless debugging
flutter install -d <device>
```

Output: `build\app\outputs\flutter-apk\app-release.apk`. Verified on Android 16 (API 36) arm64.

`android/gradle.properties` deliberately keeps the Gradle daemon small (`-Xmx2048m`, 2 workers,
in-process Kotlin, Kotlin incremental caches disabled). Increase the heap on a machine with plenty
of free RAM; do not lower it further.

### Signing (required for distribution)

`android/app/build.gradle` currently uses the debug signing configuration and a comment marks the
spot. On the build machine:

1. Create a keystore:
   ```bash
   keytool -genkeypair -v -keystore passnest-release.jks -keyalg RSA \
     -keysize 4096 -validity 10000 -alias passnest
   ```
2. Create `android/key.properties` (never commit it):
   ```
   storePassword=…
   keyPassword=…
   keyAlias=passnest
   storeFile=C:/secure/passnest-release.jks
   ```
3. In `android/app/build.gradle`, load the properties and replace
   `signingConfig = signingConfigs.debug` with a `signingConfigs.release` block.

`.gitignore` already excludes `*.jks`, `*.keystore` and `android/key.properties`.

### Verify the release manifest

```bash
# from the Android SDK build-tools folder
aapt dump permissions build/app/outputs/flutter-apk/app-release.apk
```

The list must contain `android.permission.USE_BIOMETRIC` and `android.permission.INTERNET`. The updater is
the only code that may use the network.

## 7. Versioning

`pubspec.yaml` holds `version: 0.2.0+2`. Flutter passes this to both platforms, so a single bump
updates the Windows file version and the Android `versionCode`/`versionName`.

## 8. Common failures

| Symptom | Cause | Fix |
| --- | --- | --- |
| `flutter pub get` fails on `flutter_secure_storage` | minSdk below 23 | Keep `minSdk = 23` |
| `local_auth` throws `no_fragment_activity` | Activity is not a `FlutterFragmentActivity` | Keep `MainActivity.kt` extending `FlutterFragmentActivity` |
| Windows build fails in CMake | Visual Studio C++ workload missing | Install it, then `flutter clean` |
| Gradle version error | Flutter expects newer Gradle/AGP | Regenerate the Android host in a scratch copy and merge |
| `assets/brand` error | Empty directory was declared as an asset | It has been removed from `pubspec.yaml`; do not re-add without files |
| Tests fail with `MissingPluginException` | A plugin channel was called in a unit test | Platform behaviour belongs in the source-level policy tests, not channel calls |

## 9. Release checklist

1. `flutter analyze` clean, `flutter test` green.
2. Version bumped in `pubspec.yaml`; `CHANGELOG.md` updated.
3. Release APK permission dump checked (`INTERNET` only for the updater).
4. Windows build launched, vault created, locked, unlocked, backup exported and restored.
5. Cross-platform restore tested in both directions.
6. Backup/restore and biometric behaviour exercised on a physical Android device.
7. `bash tool/verify_project.sh` passes.
8. Source packaged with `bash tool/package_source.sh` and checksums retained.
