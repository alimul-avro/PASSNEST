# OFFLINE VERIFICATION — STEP 3

> **Since v1.1.0, PASSNEST can go online for one purpose: its own updates.** It makes no connection until
> you allow it, and **Internet access** in Settings turns that off again on Windows and Android. When it is
> on, PASSNEST contacts only GitHub. Vault contents are never sent. The only file with network code is
> `lib/core/services/app_updater.dart`, which `test/security/offline_policy_test.dart` enforces on every run.
> The Android app requests `INTERNET`, `ACCESS_NETWORK_STATE`, `REQUEST_INSTALL_PACKAGES` and
> `UPDATE_PACKAGES_WITHOUT_USER_ACTION` for it. Android can't limit `INTERNET` to one purpose, so the
> switch is enforced by the app itself. Updates need a valid Ed25519 signature of the project's own key.
>
> **Since v1.2.0 there are two more files with network code.** `lib/core/services/breach_check.dart` asks
> `api.pwnedpasswords.com` about leaked passwords when you start that check, with Internet access on, and
> sends only the first five characters of a hash. `lib/sync/lan_transport.dart` connects your own devices
> when **Local sync** is on, and accepts only private addresses. The same test pins all three.
>
> The record below was made for the version before the updater and is kept as it was.

PASSNEST is offline-first. This document records what was actually inspected and executed.

## 1. Source inspection (executed)

Commands run against `lib/` and the dependency manifests:

```bash
grep -rnE "http|HttpClient|Socket|WebSocket|Telemetry|analytics|INTERNET" lib --include=*.dart
grep -nE "dio|http:|web_socket|firebase|sentry|analytics|amplitude" pubspec.lock
grep -rniE "TODO|FIXME|placeholder|coming soon|not implemented" lib
```

Result: the only matches are
- user-facing validation strings that mention `https://` as a URL format hint,
- the About screen's privacy text, and
- a comment in `main.dart` stating that no network stack is initialised.

No HTTP client, socket, web view, remote configuration, analytics, telemetry, advertising or
crash-reporting code exists, and no such package is a transitive dependency.

## 2. Dependency set (inspected)

Runtime dependencies are: `cryptography`, `crypto`, `local_auth`, `flutter_secure_storage`,
`path_provider`, `shared_preferences`, `file_picker`. None performs network I/O in normal use.
`shared_preferences` and `path_provider` are local only; `file_picker` shows native local dialogs.

## 3. Android manifest (verified on the built APK)

`aapt dump permissions build/app/outputs/flutter-apk/app-release.apk`:

```
uses-permission: name='android.permission.USE_BIOMETRIC'
uses-permission: name='android.permission.USE_FINGERPRINT'
uses-permission: name='com.passnest.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
```

**No `android.permission.INTERNET`.** The debug-only manifest still declares `INTERNET` (Flutter's
debug VM service) but debug manifests are not merged into a release build; this is why the check is
performed on the release APK, not on the source manifest.

`usesCleartextTraffic="false"` and `allowBackup="false"` are also in the release manifest, and the
Android 12+ data-extraction rules exclude cloud backup, device transfer, files, databases and
shared preferences.

## 4. Automated policy test (executed)

`test/security/offline_policy_test.dart` enforces, on every test run:

- no `INTERNET` permission in the release manifest,
- no forbidden dependency names in `pubspec.yaml`/lockfile,
- no `HttpClient`/`Socket`/web-view usage in `lib/`,
- logging discipline (no interpolated secrets in log calls),
- no placeholder markers,
- CSPRNG usage for random values.

Result: **PASS** (suite 150/150).

## 5. Runtime offline behaviour

**NOT TESTED in this run.** The application was launched on Windows and on the Android device, but
the network was not disabled, so "works with networking disabled" is not claimed. Given the absence
of any network API in the source, the release manifest and dependency graph, no code path exists that
could require connectivity — but that is an inference from the artefacts above, not an executed
test. Recommended confirmation: enable airplane mode on the phone and use the app for a session.

## 6. Honest limits

- Offline operation is proven for the **release APK manifest** and the **source/dependency graph**.
- Flutter's own engine performs no telemetry by default; the debug VM service is the only listener
  and it is absent in release builds.
- The project contains no update mechanism, so no background check can be introduced silently.
