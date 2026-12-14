# PLATFORM COMPATIBILITY — STEP 3

## 1. Toolchain actually used for the Step 3 builds

| Component | Version used | Notes |
| --- | --- | --- |
| Flutter | 3.50.0 stable (Dart 3.14.0) | project minimum still 3.27 / Dart 3.6 |
| Gradle | **9.5.0** (`gradle-wrapper.properties`) | Flutter 3.50 requires ≥ 9.3.1 |
| Android Gradle Plugin | **9.3.1** | Kotlin Gradle Plugin requires ≥ 8.5.2 with this toolchain |
| Kotlin Gradle Plugin | **2.4.20** | |
| JDK | Temurin 21.0.13 | Gradle 9.x supports 21 |
| Android SDK | platform 36, build-tools 36.1.0 | `compileSdk = 36`, `targetSdk = 36` |
| NDK | 27.0.12077973 (bundled by Flutter) | |
| Visual Studio | 2022 Community 17.14 + Windows 10 SDK 10.0.26100 | Windows runner |
| CMake | via Visual Studio | |

`android/gradle.properties` also carries the build-hygiene settings found during this step:

```
org.gradle.jvmargs=-Xmx2048m -XX:MaxMetaspaceSize=768m -XX:ReservedCodeCacheSize=256m -XX:+UseSerialGC
org.gradle.workers.max=2
org.gradle.parallel=false
kotlin.compiler.execution.strategy=in-process
kotlin.incremental=false
android.newDsl=false
android.builtInKotlin=false
```

## 2. Windows

| Item | State | Evidence |
| --- | --- | --- |
| Runner sources (`windows/`) | Complete, real Flutter desktop host | compiled with Visual Studio 2022 |
| Release EXE | **Built** | `build\windows\x64\runner\Release\passnest.exe` |
| Bundle | Required alongside the EXE | `flutter_windows.dll`, `local_auth_windows_plugin.dll`, `flutter_secure_storage_windows_plugin.dll`, `dartjni.dll`, `data\` (31 MB total) |
| Launch | **Executed** — process runs, no immediate exit | `%APPDATA%\com.passnest\passnest\` created |
| Window title | `PASSNEST` | `windows/runner/main.cpp` |
| Secure storage | `flutter_secure_storage_windows` → DPAPI for the current user | plugin present in bundle |
| Windows Hello | `local_auth_windows` (UserConsentVerifier; may accept a PIN) | plugin present; **prompt not exercised** |
| File picker | `file_picker` (native Win32 dialog) | **not exercised** |
| Clipboard | Flutter `Clipboard` (Win32) | **not exercised on a live session** |
| Window resize / keyboard navigation | Responsive layouts exist (`Breakpoints`) | **not exercised** |

## 3. Android

| Item | State | Evidence |
| --- | --- | --- |
| `AndroidManifest.xml` | Release manifest: only `USE_BIOMETRIC` + `local_auth`'s `USE_FINGERPRINT`; `exported=true` main activity; `allowBackup=false`; `dataExtractionRules` excludes everything; cleartext traffic disabled | `aapt dump permissions` / `dump badging` |
| `INTERNET` permission | **absent** | `aapt dump permissions` |
| `minSdk` | declared 23; **merged 24** because a plugin requires it | `aapt` → `sdkVersion:'24'` |
| `targetSdk` / `compileSdk` | 36 / 36 | `aapt` |
| Application ID | `com.passnest.app` | `aapt` |
| Version | `0.2.0` (versionCode 2) taken from `pubspec.yaml` | `aapt` |
| Launcher activity | `MainActivity : FlutterFragmentActivity` (required by `local_auth`) | builds and launches |
| ABI | universal APK: arm64-v8a, armeabi-v7a, x86_64 | `aapt` |
| Install | **Executed** on Android 16 (API 36), arm64 | `adb install` → Success |
| Launch | **Executed**, no crash | `pidof` + `logcat` clean |
| Rendering | **Executed** — onboarding, master-passphrase form, strength meter, checklist; portrait and landscape | device screenshots |
| BiometricPrompt | not exercised | — |
| Keystore / EncryptedSharedPreferences | not exercised at runtime | — |
| File picker (SAF) | not exercised | — |
| App lifecycle locking | logic tested in unit tests only | — |
| Release signing | debug keystore (by design) — **not a distributable signed build** | `build.gradle` |

## 4. Known platform differences

1. **Windows Hello may accept a PIN**; Android is restricted to strong biometrics
   (`biometricOnly: true` on non-Windows). This is stated in the app.
2. **Windows session lock** has no native `WTS` hook; locking is covered by lifecycle signals plus
   the elapsed-time check on resume.
3. **Clipboard clearing** is best effort on both platforms; OS clipboard managers may retain data.
4. **`minSdk` 24 in practice**: a plugin raises the merged minimum. A 23-only device cannot install.
5. Android 12+ cloud backup/device transfer is explicitly disabled; moving a vault requires an
   encrypted `.pnvault` backup.
