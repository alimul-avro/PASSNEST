# PASSNEST — CSV Format Compatibility

## Supported CSV Dialects & Encodings

- **Character encodings**: UTF-8 and UTF-8 with BOM (`0xEF 0xBB 0xBF` / `\uFEFF`). Non-UTF-8 files are rejected cleanly with guidance to re-export as UTF-8.
- **RFC 4180 compliance**:
  - Quoted fields (`"..."`)
  - Commas inside quoted values and notes
  - Escaped double quotes (`""` → `"`)
  - Embedded newlines (`\n` and `\r\n`) inside quoted multiline notes
  - Empty optional fields
  - Arbitrary column ordering (column order is never assumed)
- **Large files**: Files larger than 128 KiB are parsed off the UI thread using `Isolate.run` so large imports (tested with 5,000+ records) do not freeze the interface. Safety cap: 25 MB per CSV file.
- **Malformed rows**: Unterminated quotes or unexpected quote characters are explicitly classified as **Cannot import** with their 1-based line number — never silently dropped or corrupted.

## Auto-Detected Source Formats

| Source Format | Signature Headers Detected | Notes |
| --- | --- | --- |
| **Google Chrome** | `name, url, username, password[, note]` | Chromium-family layout |
| **Microsoft Edge** | `name, url, username, password[, note]` | Chromium-family layout |
| **Brave Browser** | `name, url, username, password[, note]` | Chromium-family layout |
| **Opera** | `name, url, username, password[, note]` | Chromium-family layout |
| **Mozilla Firefox** | `url, username, password, httpRealm, formActionOrigin, guid, timeCreated, timeLastUsed, timePasswordChanged` | Auto-derives Title from website host |
| **Bitwarden** | `folder, favorite, type, name, notes, fields, reprompt, login_uri, login_username, login_password, login_totp` | Maps `folder` → Category, `login_uri` → Website |
| **1Password** | `Title, Url/Website, Username, Password, Notes, Type` | Maps standard login columns |
| **KeePass / KeePassXC** | `Group, Title, Username, Password, URL, Notes` or `Account, Login Name, Password, Web Site, Comments` | Maps `Group` → Category |
| **LastPass** | `url, username, password, totp, extra, name, grouping, fav` | Maps `extra` → Notes, `grouping` → Category |
| **Dashlane** | `username, username2, username3, title, password, note, url, category, otpSecret` | Maps `username2` → Email |
| **Generic CSV** | Any UTF-8 CSV with header row | Automatic alias matching + full manual column mapping |

## Column Mapping Reference

| PASSNEST Field | Auto-Detected Source Header Aliases (case-insensitive) |
| --- | --- |
| **Title** | `name`, `title`, `account`, `site_name`, `service`, `website_name`, `label` |
| **Website** | `url`, `login_uri`, `website`, `web_site`, `uri`, `origin`, `hostname`, `domain`, `site`, `address` |
| **Username** | `username`, `login_username`, `login_name`, `login`, `user`, `user_name`, `userid`, `account_name` |
| **Email** | `email`, `e_mail`, `email_address`, `mail`, `username2` |
| **Password** | `password`, `login_password`, `secret`, `pass`, `passwd` |
| **Notes** | `notes`, `note`, `extra`, `comments`, `comment`, `description`, `memo` |
| **Category** | `category`, `folder`, `group`, `grouping`, `collection`, `tags` |

## Field Validation & Preservation Rules

- **Website**: Valid `http://`, `https://`, bare valid domain names (normalized to `https://`), and Android app URIs (`android://com.example.app`, `androidapp://...`) are accepted. Unsafe or malformed URLs (e.g. `javascript:`, whitespace, invalid hostnames) are flagged **Invalid / incomplete**.
- **Password**: Required for login records. Rows with empty passwords are flagged **Invalid / incomplete** and are never silently imported.
- **Email & Username**: If `username` is empty and `email` is present, `email` populates the login's primary username field. If both `username` and `email` are distinct non-empty values, PASSNEST stores `email` as a typed custom `FieldKind.email` field so no data is lost while staying 100% compatible with vault schema v1.
- **Category**: Missing categories are created automatically (trimmed, max 40 chars, case-insensitive deduplication).
- **Duplicate Updates**: Updating an existing entry preserves its original vault `id`, `createdAt`, `favorite`, `tags`, and unrelated custom fields.
