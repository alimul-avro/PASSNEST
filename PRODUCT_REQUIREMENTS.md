# PRODUCT REQUIREMENTS

> **Provenance.** The Step 1 blueprint was not present in the workspace. This document captures
> the requirements actually implemented in Step 2, derived from the Step 2 brief. Anything the
> brief left open is marked in `DECISIONS_LOG.md` and awaits approval.

## 1. Purpose

A password manager that a person can trust with credentials on a Windows PC and an Android phone
without handing custody of them to a service. Tagline: *Your Passwords. Your Privacy. Your Nest.*

## 2. Non-negotiable constraints

1. **Fully client-side and offline by default.** No network calls except optional updates from GitHub, no remote auth, no sync, no telemetry,
   no ads, no analytics, no remote assets.
2. **No plaintext credential storage** on disk, in temp files, in preferences, or in logs.
3. **No hidden recovery.** No server-side reset, no backdoor, no vendor-held key.
4. **No fake features.** Every control is either implemented or explicitly disabled with a reason.
5. **Windows and Android parity** with a shared encrypted format.

## 3. Users and jobs

| Job | Outcome |
| --- | --- |
| Store a website login | Title, username, password, URL, notes, tags, category, custom fields |
| Store a Wi-Fi credential | SSID, password, security type |
| Store identity details | Name, contact, address, document number, date of birth |
| Store recovery codes | One code per line, each individually copyable |
| Store a software license | Product, key, licensee, purchase/expiry dates |
| Store a private note | Free text, encrypted with the rest of the vault |
| Find something fast | Search across non-secret fields, tags, category names; filter and sort |
| Generate a strong secret | Password or passphrase, with strength feedback |
| Survive device loss | Encrypted backup to a location the user controls; restore on either platform |

## 4. Functional requirements (as implemented)

**FR-1 First launch.** Welcome screen explains offline operation and the absence of recovery.
Creating a vault requires a master passphrase of at least 12 characters plus confirmation and an
explicit acknowledgement that no reset exists.

**FR-2 Unlock.** Master passphrase unlock, with optional biometric shortcut. Wrong passphrase
shows a clear error and never reveals whether the file or the key was wrong. Three failures
introduce an increasing delay.

**FR-3 Vault operations.** Create, read, update, delete, favorite, category, tag, custom fields,
search, filter by type/category/favorite/tag, sort by modified/created/name. Duplicate detection
warns but never blocks or auto-merges.

**FR-4 Secret handling.** Every secret field is masked by default with explicit reveal and copy
controls. Search and list previews never include secret values or note bodies.

**FR-5 Generator.** Configurable length, character classes, exclusions, ambiguity avoidance,
custom set, multi-result generation, passphrase mode, strength meter. Every selected class is
guaranteed to appear; impossible configurations produce a specific message.

**FR-6 Locking.** Configurable inactivity timeout, background lock (optional), resume-after-timeout
lock, manual lock. Locking drops the key and document and closes pushed screens.

**FR-7 Clipboard.** Copy username/password/each code/custom field. Optional timed clearing that
only removes the exact value PASSNEST placed there. Limitations stated in the UI.

**FR-8 Backup.** Export a passphrase-protected `.pnvault`; import it on either platform; verify
before restore; require confirmation; keep the previous file as `.bak`; re-encrypt on restore.

**FR-9 Settings.** Theme (system/light/dark), auto-lock, background lock, clipboard timeout,
biometric enrolment, generator defaults, vault information, security information, about, delete
vault with double confirmation.

**FR-10 Change master passphrase.** Requires the current passphrase; re-wraps with a fresh salt.

## 5. Non-functional requirements

- **Accessibility:** minimum 40×40 touch targets, visible focus, semantic labels on icon buttons,
  no colour-only status (icons and text accompany every state).
- **Performance:** vault operations are local; the only deliberate cost is Argon2id at unlock.
- **Portability:** no absolute paths, no machine-specific configuration, no committed keys.
- **Honesty:** no certification claim; biometric, clipboard and session-lock limits are stated
  in the app, not buried in documentation.

## 6. Explicit non-goals

Cloud sync, multi-user sharing, browser autofill, TOTP generation, import from other managers,
payment, accounts, crash reporting, and any form of telemetry.

## 7. Acceptance criteria for Step 3 verification

1. `flutter analyze` reports no errors.
2. `flutter test` passes, including the source-level offline and no-placeholder policy tests.
3. A release APK uses the `INTERNET` permission only for updates that the person allowed.
4. Windows build launches, creates a vault, locks, unlocks, exports and restores.
5. A Windows backup restores on Android and the reverse.
6. Changing biometric enrolment forces the master passphrase rather than granting access.
7. Unlock time measured on a mid-range Android device and recorded.
