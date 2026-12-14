# PASSNEST — Android Autofill Setup Guide

## Architecture Overview

PASSNEST implements a native Android **AutofillService** (`com.passnest.app.autofill.PassNestAutofillService`) built strictly on the official Android Autofill Framework (`android.service.autofill.AutofillService`, API 26+).

- **No Accessibility hacks**: PASSNEST never requests `BIND_ACCESSIBILITY_SERVICE` or simulates keystrokes.
- **Zero network permissions**: The release Android manifest does not request `android.permission.INTERNET`.
- **Encrypted vault integration**: Credentials are decrypted only inside PASSNEST's authenticated vault session (Argon2id + AES-256-GCM) via master passphrase or Android `BiometricPrompt`.

## Enabling PASSNEST as Your Android Autofill Service

### Option A — Directly from inside PASSNEST
1. Open **PASSNEST** on your Android device and unlock your vault.
2. Open **Autofill** (from the Dashboard quick actions or Settings → Autofill).
3. Tap **Enable PASSNEST Autofill**.
4. Android opens the system Autofill Service chooser — select **PASSNEST Autofill** and confirm.

### Option B — Via Android System Settings
Exact wording varies slightly by Android version and OEM (Pixel / Samsung / Xiaomi / OnePlus):
- **Android 14–16**: `Settings → Passwords, passkeys & accounts → Preferred service → PASSNEST Autofill`
- **Android 12–13**: `Settings → Passwords & accounts → Autofill service → PASSNEST Autofill`
- **Android 8–11**: `Settings → System → Languages & input → Advanced → Autofill service → PASSNEST Autofill`

## Using Android Autofill

1. Open a login screen in a supported Android app or mobile browser (Chrome, Edge, Brave, Firefox, Samsung Internet).
2. Tap the **Username**, **Email**, or **Password** field.
3. Select the **PASSNEST** suggestion from the autofill prompt:
   - **If PASSNEST is locked (or was restarted)**: Tap **Unlock PASSNEST to autofill**. PASSNEST opens its focused unlock prompt supporting your **master passphrase** and **fingerprint / face biometrics** (`BiometricPrompt`). After unlocking, choose the matching account to fill the form.
   - **If PASSNEST is already unlocked** (within your configured auto-lock window): Matching saved accounts appear directly with their title, username, and target domain. Tapping an account verifies domain match and auto-lock state on demand, then fills the form immediately.
   - **If no matching credential exists**: PASSNEST displays a clear **No matching credential** message rather than guessing or filling an unrelated login. You may optionally search your vault manually with an explicit domain-mismatch confirmation dialog.
4. **Multi-step login forms** (username/email screen followed by password screen): PASSNEST detects single-field username/email screens and password-only screens independently.

## Android Browser Compatibility Note (Chrome / Edge / Brave)

Modern Chromium browsers on Android (Chrome 131+, Edge, Brave) include a built-in setting that can override third-party autofill providers:
- In **Chrome for Android**, open `Chrome Settings → Autofill services` and select **Autofill using another service** (then restart Chrome) so Android delegates web form autofill directly to PASSNEST.

## Matching Android Apps to Saved Logins

PASSNEST matches Android apps in three safe ways:
1. **Explicit Android URI**: Save `android://com.example.app` in the item's Website field.
2. **Custom field**: Add a custom field named `Android Package` with the app's package ID (e.g. `com.example.app`).
3. **Curated official app-to-domain map**: Well-known apps (e.g. `com.github.android` → `github.com`, `ch.protonmail.android` → `proton.me`) match automatically without unsafe substring matching.
