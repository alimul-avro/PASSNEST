<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/alimul-avro/PASSNEST/main/docs/branding/passnest-logo.png">
    <img src="https://raw.githubusercontent.com/alimul-avro/PASSNEST/main/docs/branding/passnest-logo.png" width="112" alt="PASSNEST logo">
  </picture>
</p>

<h1 align="center">PASSNEST</h1>

<p align="center">
  <strong>Your Passwords. Your Privacy. Your Nest.</strong><br>
  An offline-first, encrypted password manager for <strong>Windows Desktop</strong> and <strong>Android</strong>, with browser-extension autofill.<br>
  No account. No cloud. No telemetry. One vault that stays on your device.
</p>

<p align="center">
  <a href="https://github.com/alimul-avro/PASSNEST/releases/latest"><img src="https://img.shields.io/github/v/release/alimul-avro/PASSNEST?style=flat-square&label=latest%20release&color=0E8A7E" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/Windows%20Desktop%20%7C%20Android-0E8A7E?style=flat-square&logo=flutter&logoColor=white" alt="Windows Desktop and Android">
  <img src="https://img.shields.io/badge/Argon2id%20%2B%20AES--256--GCM-0F1E2E?style=flat-square&logo=letsencrypt&logoColor=white" alt="Argon2id and AES-256-GCM encryption">
  <img src="https://img.shields.io/badge/Tests-175%20passing-16A34A?style=flat-square" alt="175 tests passing">
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Built with Flutter 3.50">
  <img src="https://img.shields.io/badge/Offline--first-no%20telemetry-0F1E2E?style=flat-square" alt="Offline-first, no telemetry">
</p>

<p align="center">
  <a href="https://github.com/alimul-avro/PASSNEST/releases/latest"><img src="https://img.shields.io/badge/Download%20for%20Windows-0E8A7E?style=for-the-badge&logo=windows11&logoColor=white" alt="Download PASSNEST for Windows"></a>
  <a href="BROWSER_EXTENSION_GUIDE.md"><img src="https://img.shields.io/badge/Browser%20extension-Setup%20guide-0F1E2E?style=for-the-badge&logo=googlechrome&logoColor=white" alt="Browser extension setup guide"></a>
</p>

<p align="center">
  <sub>Windows x64 portable zip on GitHub Releases &nbsp;·&nbsp; Android from the same Flutter project &nbsp;·&nbsp; Argon2id + AES-256-GCM &nbsp;·&nbsp; 175 tests passing</sub>
</p>

---

<!-- tour:start (made from the release notes and the tour on alimul-avro.github.io, so edit it there) -->
## What's new in v1.0.1

- Automatic update detection against GitHub Releases.
- One-click Windows self-update (`AutoUpdateGate`).
- Windows build repackaged as `PASSNEST-v1.0.1-win64-portable.zip`.

[Full release notes](https://github.com/alimul-avro/PASSNEST/releases/tag/v1.0.1)

## Guided tour

Your passwords stay on your device. Nowhere else. **[Take the interactive tour](https://alimul-avro.github.io/projects/passnest/)**

*Pictures: design preview.*

<table>
<tr>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src="https://alimul-avro.github.io/home/img/tour/passnest-1-s.webp" width="100%" alt="PASSNEST: Your vault at a glance" /></a>
<p><strong>Your vault at a glance.</strong> Passwords, notes, IDs, recovery codes, Wi-Fi and licences, all in one place.<br />
<strong>Vault health.</strong> A score points out weak, reused and old passwords.</p>
</td>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src="https://alimul-avro.github.io/home/img/tour/passnest-2-s.webp" width="100%" alt="PASSNEST: A strong password in one click" /></a>
<p><strong>A strong password in one click.</strong> The generator shows how strong each password is, with alternatives below it.<br />
<strong>You set the rules.</strong> Choose the length and characters, and leave out ones that are easy to confuse.</p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src="https://alimul-avro.github.io/home/img/tour/passnest-3-s.webp" width="100%" alt="PASSNEST: The same design on a phone" /></a>
<p><strong>The same design on a phone.</strong> The vault is built for Android from the same project.</p>
</td>
<td width="50%"></td>
</tr>
</table>
<!-- tour:end -->

## Preview — UI concept mockups

> These images are high-fidelity UI concept previews rendered from PASSNEST's brand system, fonts and real screen copy. They are not screenshots of the packaged app.

| Dashboard — Light | Generator — Dark |
| :---: | :---: |
| ![PASSNEST dashboard in light mode](docs/screenshots/01-dashboard-light.png) | ![PASSNEST password generator in dark mode](docs/screenshots/02-generator-dark.png) |

<p align="center">
  <img src="docs/screenshots/03-mobile-preview.png" width="760" alt="PASSNEST onboarding and vault concept preview">
</p>

---

## Download & install

Get the newest build from **[GitHub Releases](https://github.com/alimul-avro/PASSNEST/releases/latest)**.

### Windows Desktop (x64, portable)

1. Download `PASSNEST-v1.1.0-win64-portable.zip`.
2. Extract the **whole zip** to a folder you like. Keep `passnest.exe`, `passnest_nmh.exe`, the DLLs and the `data` folder together.
3. Run `passnest.exe` and create your vault.

- `passnest_nmh.exe` is the native messaging host that connects the browser extension to your local vault.
- Coming from v1.0.1 or older? Update by hand once. From v1.1.0, updates install themselves if you allow it. See [Internet access and updates](#internet-access-and-updates).
- If Windows SmartScreen shows a warning, choose **More info → Run anyway** only if you trust the download.

> **Important:** There is no passphrase reset. Your master passphrase and your encrypted backups are the only ways back into a vault. Keep both safe.

### Android

1. Download `PASSNEST-v1.1.0-android.apk` and open it on your phone. Android asks you to allow the install.
2. Did you install a copy that was built on the owner's PC? This one replaces it and keeps your data. Make a backup in PASSNEST first anyway.

To build it yourself, see [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md).

### Browser extension & autofill

The repository includes a browser extension in [`browser_extension/`](browser_extension/) together with setup guides for [the browser extension](BROWSER_EXTENSION_GUIDE.md), [Windows autofill](WINDOWS_AUTOFILL_SETUP.md) and [Android autofill](ANDROID_AUTOFILL_SETUP.md).

---

## Internet access and updates

PASSNEST is private by default. **It makes no connection until you allow it**, and you can turn that off again at any time. Settings has the same three controls on Windows and Android:

| Control | What it does |
| --- | --- |
| **Internet access** | Off: PASSNEST never contacts the internet. On: it contacts only GitHub, for updates only. Your data is never sent. |
| **Update automatically** | Looks for a new version once a day. Windows installs it when you close PASSNEST. Android downloads on Wi-Fi only and installs while you aren't using PASSNEST. |
| **Check for updates** | Looks now, downloads the new version and shows what changed. |

- Every update must be signed with the project's own key. PASSNEST refuses a file that is unsigned, changed or damaged, and keeps the old version when an install fails.
- Android has one network permission for everything. It can't be limited to updates, so the **Internet access** switch is enforced by PASSNEST itself. The code is in [`app_updater.dart`](lib/core/services/app_updater.dart).
- On Android, the first update may ask you to allow PASSNEST to install updates.

---

## Why PASSNEST?

PASSNEST keeps passwords, secure notes, identification details, recovery codes, Wi-Fi credentials and software licenses in one encrypted vault that never leaves your device. It is built for people who do not want a subscription, a cloud account or a server holding their secrets.

### Highlights

- **Encrypted vault, built for offline life.** Argon2id key derivation and AES-256-GCM authenticated encryption. The master passphrase derives a key that wraps a random data key; the passphrase itself is never stored.
- **Six record types in one place.** Passwords, secure notes, identification, recovery codes, Wi-Fi and software licenses.
- **A generator that does the hard part.** Password and passphrase modes with length, character sets, ambiguous-character filtering, excluded and additional characters, strength scoring and entropy feedback.
- **Bring your passwords with you.** Import from Chrome, Edge, Firefox, Brave or Opera exports, or any CSV. Eleven formats are auto-detected, duplicates can be skipped, kept, updated or confirmed one by one, and imports commit to the encrypted vault in one atomic batch.
- **Autofill where you type.** A browser extension live-verified in Microsoft Edge and Brave (Chrome and Firefox extension runs are not tested yet), an Android Autofill service that is built and manifest-verified (on-device execution not tested yet), and a Windows autofill setup guide — all backed by a shared matching engine.
- **Portable encrypted backups.** Move your vault between Windows and Android with an encrypted backup file and a validated restore flow.
- **Private by construction.** No account, cloud sync, server, telemetry, analytics or ads. The updater is the only code that can go online, it does so only if you allow it, and an offline-policy test enforces this on every run.
- **Made for daily use.** Light, dark and system themes, auto-lock, clipboard protection, optional biometric unlock, and signed updates that you control.

### Windows Desktop and Android at a glance

| | Windows Desktop | Android |
| --- | --- | --- |
| Package | Portable zip on GitHub Releases | Signed APK on GitHub Releases |
| Vault | Encrypted local vault file | Encrypted local vault file |
| Unlock | Master passphrase (+ optional biometrics) | Master passphrase (+ optional biometrics) |
| Autofill | Browser extension + Windows setup guide (Edge and Brave verified) | Android Autofill service (implemented; on-device run not tested) |
| Backup | Portable encrypted backup | Portable encrypted backup |
| Updates | Signed, in the background if you allow it | Signed, in the background if you allow it |

---

## Project status

Current status is tracked in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) (Step 4, v0.3.0).

| Check | Result |
| --- | --- |
| Automated tests | **175 passing, 0 failed** on Flutter 3.50.0 (150 baseline + 25 new import, autofill and IPC tests) |
| Static analysis | 0 errors, 0 warnings |
| Windows release build | Built `passnest.exe` and `passnest_nmh.exe`; multi-resolution app icon embedded |
| Browser extension & native messaging | Live-verified in Microsoft Edge and Brave, plus live Named Pipe security tests. Chrome and Firefox extension runs: **not tested** |
| Android release build | Release APK built (56.4 MB, universal); manifest audit confirmed `PassNestAutofillService`, `BIND_AUTOFILL_SERVICE`, `USE_BIOMETRIC` and, in v1.0, no `INTERNET`. v1.1.0 adds `INTERNET` for the updater. On-device Android Autofill execution: **not tested** |
| Security review | Source-level review plus executed tests; not an independent audit |

See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md), [TEST_RESULTS.md](TEST_RESULTS.md) (Step 3 baseline), [VERIFICATION_REPORT.md](VERIFICATION_REPORT.md) and [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md) for the exact scope.

---

## Documentation

| Guide | What it covers |
| --- | --- |
| [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) | Current verification matrix: what ran, what passed and what was not tested |
| [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md) | Scope, workflows and acceptance criteria |
| [SECURITY_ARCHITECTURE.md](SECURITY_ARCHITECTURE.md) | Key hierarchy, algorithms and on-disk formats |
| [THREAT_MODEL.md](THREAT_MODEL.md) | Assets, adversaries, mitigations and residual risk |
| [SECURITY_AUDIT_REPORT.md](SECURITY_AUDIT_REPORT.md) · [VULNERABILITY_REGISTER.md](VULNERABILITY_REGISTER.md) | Audit scope, findings and fixes |
| [BACKUP_RESTORE_SPECIFICATION.md](BACKUP_RESTORE_SPECIFICATION.md) | Portable encrypted backup format and flows |
| [BROWSER_EXTENSION_GUIDE.md](BROWSER_EXTENSION_GUIDE.md) · [WINDOWS_AUTOFILL_SETUP.md](WINDOWS_AUTOFILL_SETUP.md) · [ANDROID_AUTOFILL_SETUP.md](ANDROID_AUTOFILL_SETUP.md) | Autofill and browser extension setup |
| [IMPORT_FEATURE_GUIDE.md](IMPORT_FEATURE_GUIDE.md) · [CSV_FORMAT_COMPATIBILITY.md](CSV_FORMAT_COMPATIBILITY.md) | Browser and CSV import |
| [UI_UX_SPECIFICATION.md](UI_UX_SPECIFICATION.md) | Brand tokens, layouts and screen inventory |
| [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md) | Build, signing and release steps |
| [TEST_RESULTS.md](TEST_RESULTS.md) · [VERIFICATION_REPORT.md](VERIFICATION_REPORT.md) · [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md) | Step 3 baseline results, verification commands and known limits |
| [CHANGELOG.md](CHANGELOG.md) | What changed in each step |

---

## Build from source

**Requirements:** Flutter 3.27+ (Dart 3.6+; verified on Flutter 3.50.0), Visual Studio 2022 with **Desktop development with C++** for Windows, and the Android SDK for Android.

```bash
flutter pub get

# Windows runner scaffolding (once, only needed on the build PC):
bash tool/scaffold_windows.sh

flutter analyze
flutter test
flutter run -d windows          # or: flutter run -d <android-device>
```

Release signing and packaging steps are in [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md). How each test group runs is in [TEST_EXECUTION_GUIDE.md](TEST_EXECUTION_GUIDE.md).

## Security

- **Algorithms:** Argon2id, AES-256-GCM, constant-time comparison and an OS CSPRNG.
- **One network use:** the updater asks GitHub for new versions, only when **Internet access** is on. No web view, analytics or crash-reporting package is a dependency. Vault contents are never sent.
- **No recovery back door:** there is no passphrase reset by design. See [SECURITY_ARCHITECTURE.md](SECURITY_ARCHITECTURE.md) and [THREAT_MODEL.md](THREAT_MODEL.md).
- **Audit scope:** the security review is a source-level review plus executed tests, not an independent audit. Report issues privately to the repository owner.

## License & assets

No open-source license has been published yet. Please open an issue before reusing the code.

Bundled fonts are Inter and JetBrains Mono (SIL Open Font License). The brand mark is drawn in code (`lib/design/brand/passnest_logo.dart`); `docs/branding/passnest-logo.png` is a 256 px export of that mark for documentation.
