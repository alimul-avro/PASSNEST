# PASSNEST — Import Test Results

Status vocabulary: **PASS**, **FAIL**, **PARTIALLY IMPLEMENTED**, **NOT TESTED**.
All automated tests used dummy credentials only. The existing Windows user vault (`%APPDATA%\com.passnest\passnest\passnest.vault`) was never modified (SHA-256 verified unchanged).

## 1. Automated CSV & Browser Import Tests (`test/import/csv_import_test.dart`)

| # | Test Case | Evidence / Method | Status |
| --- | --- | --- | --- |
| 1 | Chrome-exported CSV (`name,url,username,password,note`) | `csv_import_test.dart`: auto-detected `chrome`, all fields mapped | **PASS** |
| 2 | Edge-exported CSV | `csv_import_test.dart`: detected `edge`, valid preview & mapping | **PASS** |
| 3 | Firefox-exported CSV (`logins.csv`) | `csv_import_test.dart`: auto-detected `firefox`, derived title from host | **PASS** |
| 4 | Brave-exported CSV | `csv_import_test.dart`: detected `brave`, valid preview & mapping | **PASS** |
| 5 | Opera-exported CSV | `csv_import_test.dart`: detected `opera`, valid preview & mapping | **PASS** |
| 6 | Generic & third-party password-manager CSVs (Bitwarden, KeePass, LastPass, Generic) | `csv_import_test.dart`: auto-detected formats, categories, notes | **PASS** |
| 7 | Missing columns & unmapped password column | `csv_import_test.dart`: flagged `unimportable` until manually mapped | **PASS** |
| 8 | Reordered columns & manual column mapping override | `csv_import_test.dart`: arbitrary header order mapped cleanly + manual override verified | **PASS** |
| 9 | Duplicate records (Skip, Keep both, Update existing, Ask individually) | `csv_import_test.dart`: all 4 modes verified; `updateExisting` preserves original `id`, `createdAt`, `favorite`, `tags` | **PASS** |
| 10 | Invalid URLs (`not a valid url`, `javascript:alert(1)`) | `csv_import_test.dart`: flagged `invalid`, never silently imported | **PASS** |
| 11 | Empty passwords | `csv_import_test.dart`: flagged `invalid`, never silently imported | **PASS** |
| 12 | Commas inside notes, escaped quotes (`""`), multiline notes (CRLF/LF) | `csv_import_test.dart`: RFC 4180 round-trip exact match | **PASS** |
| 13 | UTF-8 & UTF-8 with BOM (`0xEF 0xBB 0xBF` + Unicode `Café`) | `csv_import_test.dart`: `hasBom == true`, Unicode preserved | **PASS** |
| 14 | Malformed CSV quoting (unterminated quote) | `csv_import_test.dart`: classified `unimportable` with line number | **PASS** |
| 15 | Large CSV file (5,000 rows via `Isolate.run`) | `csv_import_test.dart`: 5,000/5,000 parsed asynchronously without error | **PASS** |
| 16 | Cancelled import (`ImportCancellationToken`) | `csv_import_test.dart`: zero mutations applied to existing vault | **PASS** |
| 17 | Interrupted import (simulated storage write failure) | `csv_import_test.dart`: `applyImportBatch` rolled back in-memory state; on-disk vault remained intact after lock/unlock | **PASS** |
| 18 | Distinct email + username preservation | `csv_import_test.dart`: preserved as custom `FieldKind.email` field | **PASS** |
| 19 | Encrypted at rest after import | `csv_import_test.dart`: verified zero plaintext passwords/usernames in `passnest.vault` | **PASS** |
| 20 | Non-sensitive Import History in preferences | `csv_import_test.dart`: basename + counts only, zero directory paths or secrets | **PASS** |
| 21 | Backup & restore compatibility after import | `csv_import_test.dart`: `BackupCodec.create` + `BackupCodec.open` round-trip verified | **PASS** |
| 22 | Interactive OS file-picker UI flow in running app | Not automated via GUI driver | **NOT TESTED** |
