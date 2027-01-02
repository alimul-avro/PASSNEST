<!-- header:start (made from .github/website/card.json, so edit it there) -->
<p align="center"><a href="https://alimul-avro.github.io/projects/passnest/"><img src=".github/website/banner.png" width="100%" alt="PASSNEST: Your passwords stay on your device. Nowhere else."></a></p>

<h1 align="center"><img src="docs/branding/passnest-logo.png" height="44" align="top" alt=""> PASSNEST</h1>

<p align="center"><strong>Your passwords stay on your device. Nowhere else.</strong><br>A password manager for Windows and Android that opens KeePass databases and syncs between your own devices. No account, no cloud.</p>

<p align="center">
  <a href="https://github.com/alimul-avro/PASSNEST/releases/latest"><img src="https://img.shields.io/github/v/release/alimul-avro/PASSNEST?style=flat-square&label=version&color=0f8f84" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/Windows-0c1722?style=flat-square" alt="Windows">
  <img src="https://img.shields.io/badge/Android-0c1722?style=flat-square" alt="Android">
  <img src="https://img.shields.io/badge/Flutter-0c1722?style=flat-square" alt="Flutter">
  <img src="https://img.shields.io/badge/KDBX-0c1722?style=flat-square" alt="KDBX">
  <img src="https://img.shields.io/badge/AES--256-0c1722?style=flat-square" alt="AES-256">
</p>

<p align="center">
  <a href="https://alimul-avro.github.io/projects/passnest/"><img src="https://img.shields.io/badge/Take%20the%20tour-0f8f84?style=for-the-badge" alt="Take the tour"></a>
  <a href="https://github.com/alimul-avro/PASSNEST/releases/latest"><img src="https://img.shields.io/badge/Download%20for%20Windows-0c1722?style=for-the-badge&logo=windows11&logoColor=white" alt="Download for Windows"></a>
  <a href="https://github.com/alimul-avro/PASSNEST/releases/latest"><img src="https://img.shields.io/badge/Download%20for%20Android-0c1722?style=for-the-badge&logo=android&logoColor=white" alt="Download for Android"></a>
  <a href="https://github.com/alimul-avro/PASSNEST/blob/main/BROWSER_EXTENSION_GUIDE.md"><img src="https://img.shields.io/badge/Browser%20extension-0c1722?style=for-the-badge" alt="Browser extension"></a>
</p>

<p align="center"><sub><b>262</b> tests passing &nbsp;·&nbsp; <b>2</b> database formats &nbsp;·&nbsp; <b>0</b> accounts needed &nbsp;·&nbsp; <b>AES-256</b> encryption</sub></p>
<!-- header:end -->

<!-- tour:start (made from .github/website/tour.json and the release notes, so edit it there) -->
## Meet PASSNEST

PASSNEST keeps your passwords in encrypted files on your own devices and syncs them directly over your own network.

<table>
<tr>
<td width="33%" valign="top"><strong>Opens KeePass files</strong><br />Open and save .kdbx databases, or use its own encrypted .passnest file.</td>
<td width="33%" valign="top"><strong>Easy to move in</strong><br />Imports CSV, KeePass XML, Bitwarden, 1Password, Proton Pass and Enpass.</td>
<td width="33%" valign="top"><strong>In step without a cloud</strong><br />Encrypted sync between your PC and phone over your own network.</td>
</tr>
<tr>
<td width="33%" valign="top"><strong>Fills in logins</strong><br />A browser extension and Android Autofill, with one-time codes and passkeys.</td>
<td width="33%" valign="top"><strong>Shows weak spots</strong><br />Password health finds weak, reused and duplicate passwords.</td>
<td width="33%" valign="top"><strong>Updates on your terms</strong><br />Signed updates that you control.</td>
</tr>
</table>

## What's new in v1.2.0

- **KeePass databases.** Open, create and edit `.kdbx` files, and keep several side by side.
- **PASSNEST files.** A database can also be PASSNEST's own encrypted `.passnest` file. Save a copy of any database in either format.
- **Import from other apps:** CSV, KeePass XML, Bitwarden, 1Password, Proton Pass and Enpass exports, `.kdbx`, `.passnest` and `.pnvault`.
- **View by website,** filter by group and search within a group.
- **Local sync** between your PC and phone over your own network, encrypted, with a short message when something arrives. It keeps working while PASSNEST is in the tray or background.
- **Unlock the PC with your phone.**
- **One-time codes, passkeys,** history, recycle bin, attachments and a password health check.
- **Browser extension 1.0** with saving, codes, passkeys and search. Install it from the app.

[Full release notes](https://github.com/alimul-avro/PASSNEST/releases/tag/v1.2.0)

## Guided tour

**[Take the interactive tour](https://alimul-avro.github.io/projects/passnest/)**, or see the steps here.

*Pictures: app screens with sample data.*

<table>
<tr>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src=".github/website/tour/1.webp" width="100%" alt="PASSNEST: Your vault at a glance" /></a>
<p><strong>Your vault at a glance.</strong> Passwords, notes, IDs, recovery codes, Wi-Fi and licences, all in one place.<br />
<strong>Vault health.</strong> Weak, reused and duplicate passwords are counted, so you know what to fix first.</p>
</td>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src=".github/website/tour/2.webp" width="100%" alt="PASSNEST: A strong password in one click" /></a>
<p><strong>A strong password in one click.</strong> The generator shows how strong each password is, with alternatives below it.<br />
<strong>You set the rules.</strong> Choose the length and characters, and leave out ones that are easy to confuse.</p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<a href="https://alimul-avro.github.io/projects/passnest/"><img src=".github/website/tour/3.webp" width="100%" alt="PASSNEST: The same app on a phone" /></a>
<p><strong>The same app on a phone.</strong> The dashboard and the generator on Android.</p>
</td>
<td width="50%"></td>
</tr>
</table>
<!-- tour:end -->

## Download & install

Get the newest build from **[GitHub Releases](https://github.com/alimul-avro/PASSNEST/releases/latest)**.

### Windows Desktop (x64, portable)

1. Download `PASSNEST-v1.2.0-win64-portable.zip`.
2. Extract the **whole zip** to a folder you like. Keep `passnest.exe`, `passnest_nmh.exe`, the DLLs and the `data` folder together.
3. Run `passnest.exe` and create your vault.

- `passnest_nmh.exe` is the native messaging host that connects the browser extension to your local vault.
- Coming from v1.0.1 or older? Update by hand once. From v1.2.0, updates install themselves if you allow it. See [Internet access and updates](#internet-access-and-updates).
- If Windows SmartScreen shows a warning, choose **More info → Run anyway** only if you trust the download.

> **Important:** There is no passphrase reset. Your master passphrase and your encrypted backups are the only ways back into a vault. Keep both safe.

### Android

1. Download `PASSNEST-v1.2.0-android.apk` and open it on your phone. Android asks you to allow the install.
2. Did you install a copy that was built on the owner's PC? This one replaces it and keeps your data. Make a backup in PASSNEST first anyway.

To build it yourself, see [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md).

### Browser extension & autofill

The Windows download includes the browser extension in its `browser_extension` folder. There are setup guides for [the browser extension](BROWSER_EXTENSION_GUIDE.md), [Windows autofill](WINDOWS_AUTOFILL_SETUP.md) and [Android autofill](ANDROID_AUTOFILL_SETUP.md).

---

## Internet access and updates

PASSNEST is private by default. **It makes no connection until you allow it**, and you can turn that off again at any time. Settings has the same three controls on Windows and Android:

| Control | What it does |
| --- | --- |
| **Internet access** | Off: PASSNEST never contacts the internet. On: it contacts GitHub for updates and, only when you start a leak check, `api.pwnedpasswords.com`. That check sends five characters of a hash, never a password. |
| **Update automatically** | Looks for a new version once a day. Windows installs it when you close PASSNEST. Android downloads on Wi-Fi only and installs while you aren't using PASSNEST. |
| **Check for updates** | Looks now, downloads the new version and shows what changed. |

- Every update must be signed with the project's own key. PASSNEST refuses a file that is unsigned, changed or damaged, and keeps the old version when an install fails.
- Android has one network permission for everything. It can't be limited to updates, so the **Internet access** switch is enforced by PASSNEST itself. The code is in [`app_updater.dart`](lib/core/services/app_updater.dart).
- On Android, the first update may ask you to allow PASSNEST to install updates.

---

## Coming from KeePassXC or SnapLock

Choose **Open a database** and select your `.kdbx` file. PASSNEST keeps everything in it, also what it doesn't show, and KeePassXC can still open the file afterwards. Keep a copy of the file until you are sure that everything works for you.

| | PASSNEST |
| --- | --- |
| KDBX 3.1 and 4, AES-256, ChaCha20, key files | Yes |
| One-time codes, history, recycle bin, attachments, references | Yes |
| Password health and leak check | Yes |
| Browser extension with saving, codes and passkeys | Yes (Edge tested, Firefox not) |
| Auto-type | Windows |
| Android Autofill, also saving and searching | Yes (not yet run on a phone) |
| Passkeys for Android apps and browsers | Android 14 or newer (not yet run on a phone) |
| Sync without a cloud | Yes, see below |
| Unlock the PC with the phone | Yes, see below |
| SSH agent, YubiKey, website icons | No |

## Files and imports

- A new database is a KeePass file (`.kdbx`) or a PASSNEST file (`.passnest`, Argon2id and AES-256-GCM). **Settings → Vault** saves a copy of the open one in either format.
- **Import a password file** (Settings → Import passwords) reads `.kdbx`, `.passnest`, `.pnvault`, CSV, KeePass XML, and the unencrypted exports of Bitwarden, 1Password (`.1pux`), Proton Pass and Enpass. Items that are already there are skipped. Delete unencrypted export files afterwards.
- Key files and saving new passkeys on Android need the `.kdbx` format.
- The list can be grouped **By website**, filtered by **Group** and searched within the group.

## Local sync and unlocking by phone

**Local sync** connects your PC and phone directly over your own network. It is off until you turn it on, and it works with Internet access off.

1. Turn on **Local sync** on both devices.
2. Connect them with the code on the PC, or search and compare the number that both show.
3. Changes then travel by themselves in both directions. PASSNEST stays in the tray of Windows and runs in the background on Android, and connects again after a break. If one item changed on both, the newer change wins and the other stays in the history.

While PASSNEST is locked, it can't read what arrives. Changes wait encrypted and show after the unlock.

Everything is encrypted from end to end, with a new key for each connection. PASSNEST accepts only addresses of your own network.

**Unlock this PC with your phone** is on the same page of the PC. The phone makes a passkey that never leaves it. On the lock screen of the PC choose **Unlock with** your phone, tap the notification on the phone, compare the number and allow it with your fingerprint. The passphrase keeps working, and you can remove the phone at any time.

---

## Why PASSNEST?

PASSNEST keeps passwords, secure notes, identification details, recovery codes, Wi-Fi credentials and software licenses in encrypted databases on your own devices. It is built for people who do not want a subscription, a cloud account or a server holding their secrets.

### Highlights

- **Encrypted, built for offline life.** KDBX 4 with Argon2 and AES-256 or ChaCha20, or the PASSNEST format with AES-256-GCM. The passphrase itself is never stored.
- **Six record types in one place.** Passwords, secure notes, identification, recovery codes, Wi-Fi and software licenses.
- **A generator that does the hard part.** Password and passphrase modes with length, character sets, ambiguous-character filtering, excluded and additional characters, strength scoring and entropy feedback.
- **Bring your passwords with you.** Import from Chrome, Edge, Firefox, Brave or Opera exports, or any CSV. Eleven formats are auto-detected, duplicates can be skipped, kept, updated or confirmed one by one, and imports commit to the encrypted vault in one atomic batch.
- **Autofill where you type.** A browser extension live-verified in Microsoft Edge and Brave (Chrome and Firefox extension runs are not tested yet), an Android Autofill service that is built and manifest-verified (on-device execution not tested yet), and a Windows autofill setup guide — all backed by a shared matching engine.
- **Portable encrypted backups.** Move your vault between Windows and Android with an encrypted backup file and a validated restore flow.
- **Private by construction.** No account, cloud, server, telemetry, analytics or ads. Only three files have network code: the updater, the leak check and local sync. Each has a switch, and a test enforces this on every run.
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

Older detail is in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) (v0.3.0).

| Check | Result |
| --- | --- |
| Automated tests | **262 passing, 0 failed** on Flutter 3.50.0 |
| KeePassXC | KeePassXC 2.8.0 opened a database saved by PASSNEST and read its one-time code |
| Local sync on a real phone | Both directions, edits, deletes, a conflict and reconnecting passed (Android 16) |
| Not run on a real phone | Phone unlock, Android passkeys and Android Autofill |
| Imports from Bitwarden, 1Password, Proton Pass and Enpass | Tested with made-up sample files, not with real exports |
| Static analysis | 0 errors, 0 warnings |
| Windows release build | Built `passnest.exe` and `passnest_nmh.exe`; multi-resolution app icon embedded |
| Browser extension & native messaging | Version 1.0 passed 20 automated checks in Microsoft Edge. Chrome, Brave and Firefox: **not tested** with this version |
| Android release build | Signed release APK; `INTERNET` is used by the updater, the leak check and local sync, each with its own switch |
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

- **Algorithms:** Argon2, AES-256, ChaCha20, HMAC-SHA-256, X25519 and XChaCha20-Poly1305 for local sync, constant-time comparison and an OS CSPRNG.
- **Three network uses:** updates and the leak check, only when **Internet access** is on, and local sync, only when **Local sync** is on. No web view, analytics or crash-reporting package is a dependency. Vault contents go only to devices that you paired.
- **No recovery back door:** there is no passphrase reset by design. See [SECURITY_ARCHITECTURE.md](SECURITY_ARCHITECTURE.md) and [THREAT_MODEL.md](THREAT_MODEL.md).
- **Audit scope:** the security review is a source-level review plus executed tests, not an independent audit. Report issues privately to the repository owner.

## License & assets

No open-source license has been published yet. Please open an issue before reusing the code.

Bundled fonts are Inter and JetBrains Mono (SIL Open Font License). The brand mark is drawn in code (`lib/design/brand/passnest_logo.dart`); `docs/branding/passnest-logo.png` is a 256 px export of that mark for documentation.
