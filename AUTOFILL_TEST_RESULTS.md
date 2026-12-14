# PASSNEST — Autofill Test Results

Status vocabulary: **PASS**, **FAIL**, **PARTIALLY IMPLEMENTED**, **NOT TESTED**.
Every status below reflects executed checks only. Nothing is fabricated.

## 1. Shared Domain & Credential Matching Tests (`test/autofill/autofill_matching_test.dart`)

| # | Test Case | Result | Status |
| --- | --- | --- | --- |
| 1 | Hostname normalization (uppercase, ports, paths, trailing dots) | Passed | **PASS** |
| 2 | Dangerous/non-web schemes rejected (`javascript:`, `data:`, `chrome://`, `file://`) | Passed | **PASS** |
| 3 | Exact host, `www` equivalence, subdomain, multi-part suffixes (`co.uk`) | Passed | **PASS** |
| 4 | Multi-tenant hosting isolation (`attacker.github.io` vs `victim.github.io`, `vercel.app`) | Passed | **PASS** |
| 5 | Lookalike & substring rejection (`github.com.evil.com`, `evilgithub.com`, `my-github.com`) | Passed | **PASS** |
| 6 | IDN / Punycode normalization (`münchen.de` → `xn--mnchen-3ya.de`) & Cyrillic homograph rejection (`аpple.com` vs `apple.com`) | Passed | **PASS** |
| 7 | IPv4 / IPv6 / `localhost` exact-only matching | Passed | **PASS** |
| 8 | Multiple accounts per site ranked by match quality + favorite + updatedAt | Passed | **PASS** |
| 9 | Android package matching (`android://`, `androidPackage` custom field, curated app map) | Passed | **PASS** |
| 10 | `resolveCredential` refuses cross-domain record IDs | Passed | **PASS** |

## 2. Windows Autofill IPC & Real Browser Tests

| # | Test Case | Evidence / Execution | Status |
| --- | --- | --- | --- |
| 1 | Unit IPC security tests (`test/autofill/windows_autofill_ipc_test.dart`): unauthorized origin, unauthorized browser process, locked vault, auto-lock timeout, domain mismatch, no password in `list_matches`, no bulk-dump action | All assertions passed in `flutter test` | **PASS** |
| 2 | Live `passnest_nmh.exe` when `passnest.exe` is closed | Returned `{"ok":false,"status":"app_not_running"}` | **PASS** |
| 3 | Live Win32 Named Pipe invalid token rejection | Returned `{"ok":false,"status":"unauthorized"}` | **PASS** |
| 4 | Live `passnest_nmh.exe` unauthorized extension origin & non-browser parent (`python.exe`) rejection | Rejected with `unauthorized_origin` and `unauthorized_browser` | **PASS** |
| 5 | Live **Microsoft Edge** extension + Native Messaging (`passnest_nmh.exe` → Named Pipe → `passnest.exe`) | Loaded ID `nomhjoegmfigojflhcpfmaocmngfnibh`; `ping` returned `{ok:true, status:"locked", appVersion:"0.3.0", extensionVerified:true}`; `list_matches` returned `{ok:false, status:"locked", normalizedHost:"github.com"}` | **PASS** |
| 6 | Live **Microsoft Edge** content script login form detection & fill (`http://127.0.0.1/login`) | Filled username + password inputs cleanly (`filledCount: 2`) and fired `input`/`change` events | **PASS** |
| 7 | Live **Brave Browser** extension + Native Messaging (`passnest_nmh.exe` → Named Pipe → `passnest.exe`) | Loaded ID `nomhjoegmfigojflhcpfmaocmngfnibh`; `ping` & locked `list_matches` succeeded | **PASS** |
| 8 | Live **Google Chrome** extension load | Chrome 137+ disables `--load-extension` CLI flag on branded Chrome stable; requires manual UI `chrome://extensions` → Load unpacked | **NOT TESTED** |
| 9 | Live **Mozilla Firefox** extension test | Firefox is not installed on this test machine (`firefox.exe` absent); manifest & `.xpi` packaged and HKCU manifest generated | **NOT TESTED** |
| 10 | Live unlocked-vault fill in browser against an active desktop vault session | Existing user vault was intentionally left locked/untouched; unlocked IPC flow verified via `windows_autofill_ipc_test.dart` and Edge content-script fill test | **PARTIALLY IMPLEMENTED** (unlocked IPC & DOM fill verified separately; live interactive unlock on user vault intentionally not performed) |
| 11 | Desktop app graceful shutdown token cleanup & restart token rotation | Verified `.nmh_token` deleted on `WM_CLOSE` and fresh distinct 256-bit token generated on restart | **PASS** |

### Real Defects Discovered & Fixed During Windows Browser Testing
1. **Chromium Windows `--parent-window` argv bug**: Edge/Brave pass `--parent-window=<hwnd>` as `argv[2]`, which initially masked `argv[1]` (`chrome-extension://.../`). Fixed in `windows/native_messaging/passnest_nmh.cpp` to scan `argv` for `chrome-extension://` or Firefox Gecko IDs.
2. **Chromium Windows `cmd.exe` intermediate parent process**: Chromium launches Native Messaging hosts via `cmd.exe`, causing direct parent process inspection to see `cmd.exe` instead of `msedge.exe`/`brave.exe`. Fixed in `passnest_nmh.cpp` to walk up past `cmd.exe`/`conhost.exe` to verify the actual launching browser binary.

## 3. Android Autofill Service Tests

| # | Test Case | Evidence / Execution | Status |
| --- | --- | --- | --- |
| 1 | Release APK build with Kotlin AutofillService (`PassNestAutofillService`, `AutofillStructureParser`, `AutofillDatasetFactory`, `AutofillDispatchActivity`, `AutofillAuthActivity`) | `flutter build apk --release` succeeded (`56.4 MB`) | **PASS** |
| 2 | Release APK manifest inspection (`aapt2 dump permissions` & `xmltree`) | Confirmed `PassNestAutofillService` with `BIND_AUTOFILL_SERVICE`, non-exported auth activities, `USE_BIOMETRIC`, and **ZERO `INTERNET` permission** | **PASS** |
| 3 | On-device enable PASSNEST as Android Autofill provider | No Android device currently connected to `adb` / wireless debugging (`adb devices` and `adb mdns services` returned empty) | **NOT TESTED** |
| 4 | On-device browser & Android app login form autofill, multiple accounts, locked vault, biometric prompt, auto-lock, unrelated domain, missing credentials, app restart recovery | Blocked on active wireless debugging connection to physical Android device | **NOT TESTED** |

## 4. Security Verification Summary

| Check | Evidence | Status |
| --- | --- | --- |
| Offline-only policy (`offline_policy_test.dart` + `aapt2 dump permissions`) | 0 network clients, 0 network deps, no `INTERNET` in release APK | **PASS** |
| No plaintext secrets in vault, `.bak`, logs, or preferences (`no_plaintext_secrets_test.dart` + `csv_import_test.dart`) | Passed | **PASS** |
| Restricted browser extension IPC (SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` + 256-bit token + origin + browser process check) | Verified in unit tests & live Windows IPC tests | **PASS** |
| Existing user vault preserved untouched | `%APPDATA%\com.passnest\passnest\passnest.vault` SHA-256 unchanged | **PASS** |
| Existing backup & restore compatibility preserved | All backup codec & restore tests + post-import backup test passed | **PASS** |
