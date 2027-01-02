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

| `storage` | Remembers your two choices in the popup and the websites where you never want to save. No logins. |

No `cookies`, `webRequest`, or external host/network permissions are requested.

## Installing

In PASSNEST, open **Autofill** and choose **Install in** your browser. PASSNEST prepares everything, opens the
browser and shows the steps that browsers let only you do. To do it all by hand:

The Windows download has the extension in its `browser_extension` folder. In Chrome, Edge or Brave, open the
extensions page, turn on **Developer mode**, choose **Load unpacked** and select that folder. Then open
**PASSNEST → Autofill** and choose **Register Native Messaging Host**. If you use KeePassXC-Browser as well,
turn one of the two off, so that they don't both offer logins and passkeys.

## New in 1.0

- Offers to save new logins and to update changed passwords.
- Fills one-time codes, also into six separate fields, and new passwords.
- Creates and uses passkeys. PASSNEST asks in its own window each time.
- Searches all logins from the popup. A login of another website needs a second click, after a warning.
- Shortcuts: Alt+Shift+P opens the search, Alt+Shift+U fills the login, Alt+Shift+O the code, Alt+Shift+G a
  new password.
- Ignores clicks on suggestions that a page has hidden or covered.

Tested in Microsoft Edge with an automated run of 15 checks. Version 1.0 has not been run in Firefox.

## Form Detection & Filling Capabilities

- Standard username + password and email + password forms.
- Multi-step login flows (username/email screen followed by dynamically revealed password screen observed via `MutationObserver`).
- Framework-compatible filling (`HTMLInputElement.prototype.value` setter + synthetic `input` and `change` events for React, Angular, Vue, and vanilla HTML).
- Explicit **Manual fill** fallback in the popup when a website uses non-standard input markup.
- Visible confirmation toast showing which saved account and verified domain were filled.
