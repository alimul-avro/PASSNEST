# PASSNEST Browser Extension

Modular Manifest V3 browser extension for Windows autofill with PASSNEST.

## Supported Browsers

- **Microsoft Edge** (Manifest V3 — `manifest.json`)
- **Google Chrome** (Manifest V3 — `manifest.json`)
- **Brave Browser** (Manifest V3 — `manifest.json`)
- **Mozilla Firefox** (Manifest V3 — `manifest.firefox.json`)

## Security Model

- Communicates **strictly locally** with `passnest_nmh.exe` via browser Native Messaging (`com.passnest.autofill`).
- `passnest_nmh.exe` forwards requests over a current-user-only Windows Named Pipe (`\\.\pipe\passnest-autofill-<SID>`) authenticated with an ephemeral per-session token.
- Zero network requests, zero local HTTP servers, zero persistent password caching in extension storage.
- Never receives the entire vault — only non-secret match metadata for the active tab's verified domain, and releases a single password only when the user explicitly triggers Fill.

## Quick Installation (Chromium: Edge / Chrome / Brave)

1. Build PASSNEST for Windows (`flutter build windows --release`) so `passnest.exe` and `passnest_nmh.exe` exist in `build\windows\x64\runner\Release\`.
2. Open PASSNEST → **Autofill** → click **Register Native Messaging Host** (or run `browser_extension/register_hosts.ps1`).
3. Open your browser's Extensions page (`edge://extensions`, `chrome://extensions`, or `brave://extensions`).
4. Enable **Developer mode**.
5. Click **Load unpacked** and select this `browser_extension/` folder.
6. The extension loads with deterministic ID `nomhjoegmfigojflhcpfmaocmngfnibh`.

## Packaging

```powershell
powershell -ExecutionPolicy Bypass -File browser_extension/package.ps1
```

Outputs:
- `dist/extension/passnest-extension-chromium.zip`
- `dist/extension/passnest-extension-firefox.xpi`
