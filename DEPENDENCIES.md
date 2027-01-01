# DEPENDENCIES

Every package below is required. There is no analytics, advertising, crash-reporting, networking,
web-view, cloud-storage or authentication SDK in the dependency graph.

## Runtime

| Package | Constraint | Why it exists | Network behaviour |
| --- | --- | --- | --- |
| `flutter` (SDK) | `>=3.27.0` | UI toolkit (needs `Color.withValues`) | None |
| `cryptography` | `^2.7.0` | Argon2id KDF and AES-256-GCM AEAD, pure Dart on every target | None |
| `crypto` | `^3.0.3` | SHA-256 helpers used for format digests/verification | None |
| `local_auth` | `^2.3.0` | Android `BiometricPrompt`, Windows Hello prompt | None |
| `flutter_secure_storage` | `^9.2.2` | Android Keystore / Windows DPAPI storage for the device-bound data key | None |
| `path_provider` | `^2.1.4` | App-private support directory for the vault file | None |
| `shared_preferences` | `^2.3.2` | Theme, timeouts, generator defaults, throttle counters (no secrets) | None |
| `file_picker` | `^8.0.7` | User-chosen path for encrypted backup export/import | None |

## Development

| Package | Constraint | Why it exists |
| --- | --- | --- |
| `flutter_test` (SDK) | — | Unit and widget tests |
| `flutter_lints` | `^4.0.0` | Analyzer rule set |

## Transitive notes

- `cryptography` pulls in `cryptography_flutter`? **No** — PASSNEST depends only on the pure-Dart
  `cryptography` package, so behaviour is identical on Windows and Android without native plugins.
- `flutter_secure_storage` and `local_auth` bring Android/Kotlin and Windows C++ plugin code. Both
  are local platform channels; neither opens a socket.
- `file_picker` on Android uses the Storage Access Framework; on Windows it uses the native file
  dialog. It has no network code path.

## Platform permissions

### Android release (`android/app/src/main/AndroidManifest.xml`)

```xml
<uses-permission android:name="android.permission.USE_BIOMETRIC" />
<!-- Only for the updater -->
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
<uses-permission android:name="android.permission.UPDATE_PACKAGES_WITHOUT_USER_ACTION"/>
```

That is the complete permission list. Specifically **absent**: `READ/WRITE_EXTERNAL_STORAGE`, `READ_CONTACTS`, `CAMERA`, `LOCATION`,
`QUERY_ALL_PACKAGES`, `POST_NOTIFICATIONS`.

Additional hardening in the same manifest:

- `android:allowBackup="false"`
- `android:fullBackupContent="false"`
- `android:dataExtractionRules="@xml/data_extraction_rules"` (cloud backup and device transfer both
  exclude the vault directory)

### Android debug (`android/app/src/debug/AndroidManifest.xml`)

Declares `INTERNET` **only** so the Flutter debug VM service can attach over localhost. Profile and
release builds do not merge this file.

### Windows

The generated runner requests no capabilities. Storage is the per-user application support folder
and DPAPI; there is no firewall rule, service, scheduled task or registry autostart entry.

## Dependency policy

1. A new runtime dependency requires a written justification and a check that it performs no
   network I/O.
2. `pubspec.lock` is committed so builds are reproducible.
3. Version bumps that change crypto APIs require re-reading the implementation notes and rerunning
   `test/crypto/`.
4. Packages that bundle advertising, analytics, crash reporting or remote config are rejected
   outright, regardless of convenience.

## Supply chain

Pin versions, review lockfile diffs, and build in a controlled environment. PASSNEST itself cannot
defend against a compromised toolchain; that risk is recorded in `THREAT_MODEL.md` (§4).
