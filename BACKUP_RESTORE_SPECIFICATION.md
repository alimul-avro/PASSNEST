# BACKUP & RESTORE SPECIFICATION

Implemented in `lib/backup/`. Backup is the only sanctioned way to move a vault between Windows and
Android, and the only recovery path when a passphrase is forgotten.

## 1. File

- Name suggested by the app: `passnest-<yyyyMMdd-HHmm>.pnvault`.
- Extension `.pnvault`; content is UTF-8 JSON.
- Contains ciphertext only. No device keys, no plaintext metadata beyond the authenticated header.

## 2. Envelope (format 1)

```json
{
  "format": "passnest.backup",
  "formatVersion": 1,
  "cryptoVersion": 1,
  "schemaVersion": 1,
  "restoreId": "uuid-v4",
  "createdAt": "2026-01-01T10:00:00.000Z",
  "recordCount": 42,
  "kdf": { "algorithm": "argon2id", "version": 1, "memoryKib": 47104,
           "iterations": 3, "parallelism": 1, "keyLengthBytes": 32, "salt": "…" },
  "wrappedKey": { … },
  "payload": { … }
}
```

- The backup passphrase derives a KEK that wraps a **fresh random** data key; that key encrypts the
  document. The vault's own data key is never exported.
- AAD for the key wrap covers `format, formatVersion, cryptoVersion, kdf`; payload AAD adds
  `schemaVersion, restoreId, createdAt, recordCount`. Editing `recordCount` or `createdAt` breaks
  authentication.
- KDF cost is deliberately higher than the in-vault default because export is a one-off operation.

## 3. Export flow

1. User opens Backup & restore → "Create backup".
2. Explains what a backup contains and that the passphrase cannot be recovered.
3. Passphrase + confirmation, strength feedback, minimum 12 characters.
4. Optional reminder to store the file somewhere safe.
5. Encrypt, then hand the bytes to the platform save dialog (`file_picker`).
6. Success screen with file name; no path is persisted.

Failure cases: cancelled picker (no error), write failure (message with retry), weak passphrase
(blocked before encryption).

## 4. Import and restore flow

1. Pick a `.pnvault` file.
2. Parse and validate the header **before** asking for a passphrase, so a wrong file fails fast.
3. Show a summary: backup date, record count, schema version.
4. Ask for the backup passphrase. Wrong passphrase → clear error, no partial import.
5. Decrypt and validate every record. Any structural problem aborts the whole restore.
6. Ask for a **new master passphrase** for this device; explain that the old one will not work.
7. If a vault already exists, require an explicit destructive confirmation naming the consequence.
8. Decrypt, re-encrypt under a new data key, rotate the existing vault to `.bak`, write the new one.
9. Delete any enrolled biometric key (it belonged to the old vault).
10. Unlock into the restored vault.

## 5. Invariants

| Invariant | Enforcement |
| --- | --- |
| A backup never contains device-bound keys | Only the document is serialized |
| A restore never keeps the old passphrase | New data key + new KDF salt |
| A failed restore leaves the previous vault usable | Write to temp, rotate to `.bak`, rename last |
| A tampered backup is rejected | AEAD tags over header and payload |
| Restores are cross-platform | Format is OS-independent; no paths or platform data |
| Record count matches the header | Cross-checked after decryption |

## 6. Interoperability

A backup made on Windows restores on Android and vice versa. Timestamps are ISO-8601 UTC, IDs are
UUID v4, no platform-specific fields exist. The only platform difference is the file picker.

## 7. Limits and honest warnings shown in the app

- A backup is only as safe as its passphrase and the place it is stored.
- If both the vault and every backup are lost, the data is gone.
- PASSNEST cannot verify that a backup file was not replaced by an older one (no external counter).
- Restoring does not merge: it replaces the local vault.
