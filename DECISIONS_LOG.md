# DECISIONS LOG

This log records every decision that materially shapes security or the on-disk format.

## Context: Step 1 documents were not present

The workspace contained no `README.md`, `PRODUCT_REQUIREMENTS.md`, `SECURITY_ARCHITECTURE.md` or
any of the other eleven Step 1 documents named in the Step 2 brief. The brief's own rule applies:
missing blueprint material must be identified before implementing affected modules, and no
approval may be invented for security-critical choices.

**Therefore the decisions below are proposals backed by the safest defensible default, each
flagged for approval.** Where the brief already fixed a detail (brand palette, typography,
workflows), it was followed exactly.

| # | Decision | Rationale | Needs approval |
| --- | --- | --- | --- |
| D1 | **Cipher: AES-256-GCM** (96-bit random nonce, 128-bit tag) | NIST standard, AEAD, hardware-accelerated on both targets, available in a reviewed pure-Dart package. XChaCha20-Poly1305 would remove the write-count bound but the 12-byte nonce is handled by a hard write cap. | Yes — if Step 1 specified XChaCha20 or ChaCha20-Poly1305, the file format version must change. |
| D2 | **KDF: Argon2id**, vault defaults m=19 MiB, t=2, p=1; backup defaults m=46 MiB, t=3, p=1 | OWASP password-storage minimum for Argon2id; pure-Dart implementation makes very high memory costs impractical on mid-range phones. Parameters are versioned and authenticated. | Yes — Step 1 may have required m=64 MiB / t=3. |
| D3 | **Encrypted single-file document store, not SQLCipher** | The brief made SQLCipher conditional ("if selected"). A single AEAD file removes the entire class of plaintext WAL/journal/temp leakage, needs no native build on Windows, and gives Windows/Android byte-identical formats. Cost: whole-vault rewrite per save (bounded by a 1,000,000-write cap per data key). | Yes — if Step 1 mandated SQLCipher, storage must be reworked. |
| D4 | **Key hierarchy: passphrase → Argon2id KEK → wraps random 256-bit data key → encrypts vault** | Enables passphrase change without re-deriving from data, keeps biometric convenience keys possible, and ensures the passphrase is never an encryption key directly. | Recommended, no conflict expected. |
| D5 | **Write counter + `.bak` rotation** | Counter is authenticated and caps nonce-collision risk; `.bak` gives crash recovery. `.bak` also permits rollback by an attacker with file access — already inside the threat model (they can replace the file). | Informational. |
| D6 | **Biometrics are a gate, not extra cryptography** | The device key is stored in Android Keystore / Windows DPAPI via `flutter_secure_storage`; `local_auth` gates access. Honest wording in UI. Stronger binding (biometric-bound Keystore key) requires a custom platform plugin, which cannot be built or tested here. | Yes — Step 1 may have required biometric-bound keys. |
| D7 | **Android limits to strong biometrics; Windows allows Hello including PIN** | `local_auth` on Windows does not implement `biometricOnly`; claiming fingerprint-only would be false. Documented in-app. | Informational. |
| D8 | **No `INTERNET` permission in release; debug manifest only** (replaced in v1.1.0: release has it for the updater only) | Required for the Flutter debug VM service during development; absent from profile/release. Enforced by a test. | Informational. |
| D9 | **Restore always re-encrypts under a new master passphrase and fresh data key** | Makes the backup format free of device-bound material and guarantees cross-platform portability; also invalidates stale biometric keys (removed explicitly). | Recommended. |
| D10 | **Locked-vault restore is allowed, with double confirmation, replacing the vault** | Without it, a forgotten passphrase would make a backup useless. Confidentiality is unchanged (backup passphrase still required). Previous file rotates to `.bak`. | Yes — this is a deliberate recovery affordance. |
| D11 | **Windows session-lock via lifecycle + elapsed time, no WTS hook** | Avoids untestable native code. A session lock that outlasts the timeout locks the vault on resume; background lock can be enabled to lock immediately. Residual gap documented. | Yes — Step 1 may require WTS notification. |
| D12 | **Settings persisted as plain-text preferences; no secrets** | Only theme/timeouts/generator defaults/throttle counters. Enforced by a test that scans preferences for secret values. | Informational. |
| D13 | **Windows runner generated, not hand-written** | `windows/` comes from `flutter create --platforms=windows` (Flutter 3.50.1) and is committed; `tool/scaffold_windows.sh` reproduces it. No C++ was compiled here, so the runner itself is unverified. | Informational. |
| D14 | **Fonts bundled as TTFs** | Offline requirement; Inter and JetBrains Mono are OFL-licensed and shipped in `assets/fonts`. | Informational. |
| D15 | **Unlock throttling is UX-only** | After three failures a short increasing delay is enforced. It does not add offline-cracking resistance; Argon2id does. Stated plainly. | Informational. |
| D16 | **Minimum Flutter 3.27 / Dart 3.6** | The UI uses `Color.withValues` (introduced in 3.27) instead of the deprecated `withOpacity`, and the source was verified on Flutter 3.50.1. Flutter 3.50 deprecates `package:flutter/material.dart` in favour of a new `material_ui` package; the project deliberately keeps the standard import so it builds on 3.27 through current stable without an extra dependency. | Informational. |

## Format versioning

`formatVersion = 1`, `cryptoVersion = 1`, `schemaVersion = 1`. Any change to canonical JSON,
header fields, nonce/tag sizes or KDF defaults requires new version numbers and an explicit
migration. Version 1 readers reject newer versions instead of guessing.

## Deliberate non-goals

Cloud sync, accounts, browser extensions, autofill services, TOTP generation, password sharing,
import from other managers, and telemetry. Each was considered and excluded by the brief.
