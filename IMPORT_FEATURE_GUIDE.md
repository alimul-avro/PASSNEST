# PASSNEST — Import Feature Guide

## Overview

PASSNEST supports two local-only password import workflows:

1. **Browser Password Import** — detects locally installed supported browsers (Google Chrome, Microsoft Edge, Mozilla Firefox, Brave Browser, Opera), highlights candidate export CSV files in the user's Downloads folder by filename pattern without reading them until chosen, displays browser-specific export instructions, and imports the exported CSV locally.
2. **Universal CSV Import** — imports UTF-8 and UTF-8 BOM CSV files from major password managers (Bitwarden, 1Password, KeePass/KeePassXC, LastPass, Dashlane) or arbitrary custom CSV files with automatic header detection and full manual column mapping.

## Security Principles

- **100% local processing**: CSV files are never uploaded, transmitted, or synced. Only the updater can go online, and only if you allow it. It never reads the vault.
- **No browser profile scraping**: PASSNEST deliberately does **not** extract passwords directly from browser SQLite databases or bypass OS DPAPI / Keystore protections. Only supported browser CSV exports are imported.
- **Encrypted at rest**: Imported credentials are encrypted with AES-256-GCM inside `passnest.vault` in a single atomic write (with `.bak` rotation and rollback on disk error).
- **Zero plaintext logs**: Credentials, usernames, URLs, and raw CSV lines are never written to application logs or temporary files.
- **Buffer clearing**: Raw CSV byte buffers are zeroized immediately after parsing (`wipeBytes`).
- **Master passphrase verification**: Before modifying the vault, the Import Wizard verifies the user's master passphrase via Argon2id key unwrap.
- **Plaintext CSV deletion warning**: Browser CSV exports are unencrypted plaintext files. PASSNEST reminds users before and after import to permanently delete the CSV file (e.g. Shift+Delete on Windows) and empty the Recycle Bin / Trash.

## Step-by-Step Import Workflow

1. Open **Import** from the PASSNEST sidebar (Desktop) or Dashboard / Settings (Mobile).
2. Choose **Browser Import** (select your browser and follow the export steps) or **CSV Import**.
3. Click **Select CSV** / **Choose CSV file** and pick your local `.csv` file.
4. Review the **Column mapping** panel. PASSNEST automatically maps headers regardless of column order; adjust any dropdown (`Title`, `Website`, `Username`, `Email`, `Password`, `Notes`, `Category`) if needed.
5. Inspect the **Import preview**:
   - **Total detected** records
   - **Valid** records ready to import
   - **Duplicate** records matching existing vault entries (or intra-file duplicates)
   - **Invalid / incomplete** records (e.g. empty password, malformed URL)
   - **Cannot import** records (e.g. malformed CSV syntax, missing password column)
6. Choose **Duplicate handling** when duplicates are present:
   - **Skip duplicates** (default — leaves existing entries untouched)
   - **Keep both entries** (adds imported rows as new entries)
   - **Update existing entries** (explicit confirmation required; preserves existing vault `id`, `createdAt`, `favorite`, `tags`, and unrelated custom fields)
   - **Ask individually** (select Skip, Keep both, or Update per row in the preview)
7. Click **Import into encrypted vault** (or **Cancel import** to abort with zero vault changes).
8. Enter your **master passphrase** to confirm.
9. Review the **Import summary**, permanently delete the plaintext CSV file, and optionally create a fresh encrypted `.pnvault` backup.

## Import History

The **History** tab records non-sensitive audit metadata only (timestamp, source format, file basename, and counts of imported/updated/skipped/invalid records). Passwords, usernames, URLs, and full directory paths are never stored in history.
