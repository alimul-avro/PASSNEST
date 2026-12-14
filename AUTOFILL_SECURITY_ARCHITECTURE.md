# PASSNEST — Autofill Security Architecture

## 1. Security Goals

PASSNEST autofill preserves the application's core offline-first cryptographic guarantees:

- Vault data remains encrypted at rest with **Argon2id + AES-256-GCM** (`passnest.vault`).
- Zero cloud services, zero external APIs, zero telemetry, and zero Android `INTERNET` permission.
- Credentials are never released while the vault is locked or after the auto-lock timeout elapses.
- Credentials are never dumped in bulk to extensions or external processes.
- Plaintext passwords are never written to logs, preferences, temporary files, or extension storage.

## 2. Shared Domain & App Matching Engine (`lib/autofill/`)

Both Android and Windows share `DomainMatcher` and `AutofillMatcher`:

- **Hostname normalization**: Lowercases hostnames, strips ports/paths/queries/trailing dots, rejects non-web schemes (`javascript:`, `data:`, `file:`, `chrome:`, `edge:`, `chrome-extension:`).
- **IDN / Punycode protection**: Implements RFC 3492 Punycode encoding in pure Dart. Unicode domains match their canonical `xn--` forms, while homograph lookalikes (e.g. Cyrillic `аpple.com` → `xn--pple-43d.com`) never match ASCII `apple.com`.
- **No substring matching**: Domains are compared strictly on normalized label boundaries (`exactHost` > `equivalentWww` > `subdomain` > `sameRegistrableDomain`). Lookalikes (`github.com.evil.com`, `mygithub.com`) are rejected.
- **Public Suffix & Multi-Tenant Isolation**: Multi-part country suffixes (`co.uk`, `com.au`, `com.bd`, etc.) and multi-tenant hosting domains (`github.io`, `vercel.app`, `netlify.app`, `pages.dev`, `firebaseapp.com`, `herokuapp.com`, `amazonaws.com`, etc.) are isolated so `attacker.github.io` never matches `victim.github.io`.
- **IP & localhost safety**: IPv4, IPv6, and `localhost` require exact host equality only.
- **Android package matching**: Matches explicit `android://` URIs, `androidPackage` custom fields, and a strictly curated `wellKnownAndroidPackages` map.

## 3. Android Autofill Security Architecture

```text
Target App / Browser
   │  Android Autofill Framework (AssistStructure)
   ▼
PassNestAutofillService (BIND_AUTOFILL_SERVICE)
   │  Never puts plaintext passwords into FillResponse.
   │  Returns authenticated Dataset PendingIntents only.
   ▼
AutofillDispatchActivity (exported=false)
   ├── If unlocked + within auto-lock + specific account tapped:
   │     Queries live MainActivity Flutter VaultSession via MethodChannel
   │     → re-checks auto-lock & AutofillMatcher.resolveCredential()
   │     → returns single Dataset via EXTRA_AUTHENTICATION_RESULT
   └── If locked / expired / cold-started / picker requested:
         Forwards via FLAG_ACTIVITY_FORWARD_RESULT to
         AutofillAuthActivity (FlutterFragmentActivity, exported=false)
         → Master passphrase or Android BiometricPrompt unlock
         → Shared AutofillMatcher account picker
         → Returns single Dataset via EXTRA_AUTHENTICATION_RESULT
```

Key protections:
- `AutofillBridgeState` stores **only non-secret match summaries** while unlocked and clears immediately on `VaultSession.lock()`, auto-lock timeout, or process exit. Passwords never sit in static Kotlin caches.
- `AutofillStructureParser` inspects only view structure (`AutofillId`, hints, `inputType`, `webDomain`, `packageName`) and never logs field text values.
- `PassNestAutofillService` skips `com.passnest.app` so PASSNEST never autofills itself.
- `AutofillDispatchActivity` and `AutofillAuthActivity` are `android:exported="false"` with `excludeFromRecents="true"`.

## 4. Windows Autofill Security Architecture

```text
Browser Extension (Edge / Chrome / Brave / Firefox)
   │  browser.runtime.sendNativeMessage("com.passnest.autofill")
   │  (Enforced by browser HKCU manifest allowed_origins / allowed_extensions)
   ▼
passnest_nmh.exe (Native Messaging Host, stdio)
   │  Reads callerOrigin (argv) + parent browser process name (Toolhelp32)
   │  Reads ephemeral 256-bit token from %APPDATA%\com.passnest\passnest\.nmh_token
   │  Connects to \\.\pipe\passnest-autofill-<CurrentUserSID>
   ▼
passnest.exe — AutofillPipeServer (Win32 Named Pipe)
   │  PIPE_REJECT_REMOTE_CLIENTS + DACL D:(A;;GA;;;<UserSID>)
   │  Constant-time token verification
   │  Marshals JSON to Flutter UI thread via MethodChannel
   ▼
WindowsAutofillBridge (Dart)
   │  1. Validates callerOrigin against allowed Chromium/Firefox IDs
   │  2. Validates parent browser process (msedge/chrome/brave/firefox/opera)
   │  3. Calls AutoLockService.checkTimeout() & verifies VaultSession.isUnlocked
   │  4. list_matches → returns non-secret metadata ONLY for verified tab URL
   │  5. get_credential → re-verifies AutofillMatcher.resolveCredential(recordId, url)
   │     and returns ONLY that single credential (zero bulk-export endpoint)
```

Key protections:
- **No network surface**: Zero HTTP listeners, zero loopback TCP ports, zero firewall prompts.
- **User isolation**: Named Pipe DACL restricts connections to the exact current Windows user SID and rejects all remote SMB pipe clients (`PIPE_REJECT_REMOTE_CLIENTS`).
- **Ephemeral IPC token**: Generated with Windows CSPRNG (`BCryptGenRandom`), written on app startup, verified in constant time, and deleted on app shutdown. Contains no vault secrets.
- **Buffer wiping**: C++ request/response buffers in `AutofillPipeServer` and `passnest_nmh.exe` are wiped with `SecureZeroMemory` immediately after forwarding.
- **Two-phase release**: Focusing a login field calls `list_matches` (zero passwords transferred). A single password is requested via `get_credential` only after the user explicitly clicks a matched account.

## 5. Known Residual Threat Model Limits

Consistent with `SECURITY_ARCHITECTURE.md`:
- Malware running as the same local OS user while the vault is unlocked can interact with local user processes, windows, or browsers.
- Browser autofill relies on the browser accurately reporting `sender.tab.url` (Windows) or `ViewNode.webDomain` (Android).
- PASSNEST does not claim third-party security certification.
