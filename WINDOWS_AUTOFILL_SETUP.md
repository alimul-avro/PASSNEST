# PASSNEST — Windows Autofill Setup Guide

## Architecture Overview

Windows browser autofill connects the **PASSNEST Browser Extension** (Manifest V3) to the local **PASSNEST Windows Desktop App** using two strictly local layers:

1. **Browser Native Messaging (`passnest_nmh.exe`)**: Standard stdio JSON bridge launched by the browser and restricted by browser-enforced `allowed_origins` / `allowed_extensions`.
2. **Current-User Named Pipe (`\\.\pipe\passnest-autofill-<UserSID>`)**: Hosted inside `passnest.exe` with `PIPE_REJECT_REMOTE_CLIENTS`, a Win32 Security Descriptor DACL limited strictly to the current Windows user SID, and a per-session 256-bit random IPC token.

There is **no local HTTP server**, **no TCP port**, and **no cloud sync**.

## Prerequisites

1. Build PASSNEST for Windows:
   ```powershell
   flutter build windows --release
   ```
   This produces both `passnest.exe` and `passnest_nmh.exe` inside:
   `build\windows\x64\runner\Release\`
2. Launch `passnest.exe` and unlock your vault.

## Step 1 — Register the Native Messaging Host

### Option A — One-Click Setup Inside PASSNEST (Recommended)
1. Open **PASSNEST** on Windows.
2. Click **Autofill** in the left sidebar.
3. Click **Register Native Messaging Host**.
4. Verify the status badges turn green for **Edge**, **Chrome**, **Brave**, and **Firefox**.

### Option B — PowerShell Script
```powershell
powershell -ExecutionPolicy Bypass -File browser_extension/register_hosts.ps1
```
Registration writes only per-user `HKCU` registry keys (no administrator privileges required) and dynamically points to the local `passnest_nmh.exe` path with no hardcoded machine paths.

## Step 2 — Install the PASSNEST Browser Extension

### Microsoft Edge
1. Navigate to `edge://extensions`.
2. Toggle **Developer mode** ON (left sidebar).
3. Click **Load unpacked** and select the `browser_extension` folder inside the PASSNEST repository.
4. Pin **PASSNEST Autofill** to the toolbar.

### Google Chrome
1. Navigate to `chrome://extensions`.
2. Toggle **Developer mode** ON (top right).
3. Click **Load unpacked** and select `browser_extension`.
4. Pin **PASSNEST Autofill** to the toolbar.

### Brave Browser
1. Navigate to `brave://extensions`.
2. Toggle **Developer mode** ON (top right).
3. Click **Load unpacked** and select `browser_extension`.

### Mozilla Firefox
1. Package the Firefox build:
   ```powershell
   powershell -ExecutionPolicy Bypass -File browser_extension/package.ps1
   ```
2. Open `about:debugging#/runtime/this-firefox` → **Load Temporary Add-on…** → select `browser_extension/manifest.firefox.json` (or install `dist/extension/passnest-extension-firefox.xpi` in Firefox Developer Edition / Nightly / ESR with unsigned extension loading enabled).

## Step 3 — Autofilling Websites

- **Automatic inline suggestions**: Focus a username, email, or password field on a matching website. PASSNEST displays an isolated Shadow-DOM popover listing matching accounts for the verified hostname. Click an account to fill.
- **Toolbar popup**: Click the PASSNEST toolbar icon to see connection status, vault lock status, verified hostname, and matching accounts. Click **Fill login** or **Manual fill** (for custom or multi-step login forms).
- **Locked vault**: If PASSNEST is locked or auto-locked, the extension shows **Vault locked** and an **Open PASSNEST** button that brings the desktop window forward so you can unlock with your master passphrase or Windows Hello.
- **Desktop app restart**: PASSNEST generates a new ephemeral IPC session token on each launch; click **Refresh** in the extension popup after restarting PASSNEST.
