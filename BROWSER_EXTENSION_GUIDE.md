# PASSNEST — Browser Extension Guide

## Project Structure

The PASSNEST browser extension is maintained as a standalone modular project in `browser_extension/`:

```text
browser_extension/
├── manifest.json            # Chromium Manifest V3 (Edge, Chrome, Brave)
├── manifest.firefox.json    # Firefox Manifest V3 (gecko id: passnest-autofill@passnest.local)
├── background.js            # Native Messaging client (com.passnest.autofill)
├── content.js               # Login form detection, multi-step observer, Shadow-DOM popover & filler
├── popup.html               # Toolbar popup markup
├── popup.css                # PASSNEST dark UI styling
├── popup.js                 # Popup status, matching accounts list, Fill & Manual Fill actions
├── icons/                   # PASSNEST emblem PNGs (16, 32, 48, 128 px)
├── package.ps1              # Windows PowerShell packaging script
├── package.sh               # POSIX shell packaging script
├── register_hosts.ps1       # Per-user HKCU Native Messaging registration script
└── README.md
```

## Deterministic Extension Identities

- **Chromium (Edge, Chrome, Brave)**: `nomhjoegmfigojflhcpfmaocmngfnibh` (derived from the public-only SPKI `key` field in `manifest.json`; zero private keys are stored anywhere in the repository).
- **Mozilla Firefox**: `passnest-autofill@passnest.local`.

If you repackage the Chromium extension without the `key` field (e.g. for store publishing), add your new 32-character extension ID under **PASSNEST → Autofill → Additional Chromium Extension IDs** and click **Register Native Messaging Host**.

## Packaging

### Windows (PowerShell)
```powershell
powershell -ExecutionPolicy Bypass -File browser_extension/package.ps1
```

### Linux / macOS / Git Bash
```bash
bash browser_extension/package.sh
```

Generated artifacts:
- `dist/extension/passnest-extension-chromium.zip`
- `dist/extension/passnest-extension-firefox.xpi`

## Permissions Justification

| Permission | Why It Is Required |
| --- | --- |
| `nativeMessaging` | Communicates strictly locally with `passnest_nmh.exe` (`com.passnest.autofill`). |
| `activeTab` | Reads the active tab URL and sends fill commands only on user interaction. |
| `tabs` | Queries the active tab URL when opening the toolbar popup. |
| `content_scripts` (`http://*/*`, `https://*/*`) | Detects login forms and renders the inline suggestion popover on web pages. Never runs on `chrome://`, `edge://`, `file://`, or extension pages. |

No `storage`, `cookies`, `webRequest`, or external host/network permissions are requested.

## Form Detection & Filling Capabilities

- Standard username + password and email + password forms.
- Multi-step login flows (username/email screen followed by dynamically revealed password screen observed via `MutationObserver`).
- Framework-compatible filling (`HTMLInputElement.prototype.value` setter + synthetic `input` and `change` events for React, Angular, Vue, and vanilla HTML).
- Explicit **Manual fill** fallback in the popup when a website uses non-standard input markup.
- Visible confirmation toast showing which saved account and verified domain were filled.
