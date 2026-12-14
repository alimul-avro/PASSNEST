# DATA MODEL

Implemented in `lib/domain/`. All models are plain Dart (no framework dependency except
`@immutable`), serialize to canonical JSON, and are encrypted as one document.

## 1. Vault document

```json
{
  "schemaVersion": 1,
  "vaultId": "uuid-v4",
  "createdAt": "2026-01-01T10:00:00.000Z",
  "updatedAt": "2026-01-02T10:00:00.000Z",
  "preferences": { "autoLockMinutes": 5, "lockOnBackground": true, "clipboardClearSeconds": 30 },
  "categories": [ … ],
  "records": [ … ]
}
```

Rules:

- `VaultDocument.fromJson` validates every element and throws `CorruptedVaultException` with the
  offending index on failure.
- A newer `schemaVersion` throws `UnsupportedVersionException` instead of partial parsing.
- `updatedAt` advances on any mutation; the UI uses it for "last saved" and sorting.
- Statistics (`VaultStats`) are computed, never stored.

## 2. Record

```json
{
  "id": "uuid-v4",
  "type": "login",
  "title": "GitHub",
  "website": "https://github.com",
  "username": "me@example.com",
  "password": "…",
  "notes": "…",
  "categoryId": "uuid-v4 or null",
  "tags": ["work", "dev"],
  "favorite": true,
  "createdAt": "…",
  "updatedAt": "…",
  "fields": [ { "key": "…", "label": "…", "kind": "secret|text|url|multiline|date",
                "value": "…", "isSecret": true } ],
  "data": { … }
}
```

`data` holds type-specific values; `fields` holds user-defined extras. Secret detection is
centralized in `VaultRecord.isSensitiveField(key)` so no UI code decides on its own.

## 3. Record types and templates

| Type | Template fields (`data` keys) |
| --- | --- |
| `login` | username, password, website |
| `secureNote` | body (multiline) |
| `identity` | fullName, email, phone, address, documentNumber, dateOfBirth |
| `recoveryCodes` | codes (one per line), account |
| `wifi` | ssid, password, security |
| `softwareLicense` | product, licenseKey, licensee, purchasedOn, expiresOn |

`RecordType` also supplies the display name, icon, accent, and whether the type has a secret.
`RecordTemplate.forType` returns ordered `TemplateField`s with labels, kinds, and required flags,
so the form is generated, not hand-coded per type.

## 4. Categories and fields

```json
{ "id": "uuid", "name": "Work", "colorValue": 4281356021,
  "iconName": "work", "createdAt": "…", "updatedAt": "…" }
```

- Category names are unique case-insensitively, trimmed, 1–40 characters.
- Deleting a category reassigns its records to "uncategorised" (null) — records are never deleted.
- Custom fields are per record, keyed by a generated `field_<random>` key, with a user label.
  Renaming a label preserves the key and therefore the value.

## 5. Search and filter (`VaultQuery`)

A query combines free text, type, category, tag, favorite and sort. Matching covers title,
username, website, tags, category name and non-secret notes. **Secret fields are never matched**,
so search cannot be used as an oracle. Sorting: modified, created, title, type; ascending or
descending.

## 6. Duplicates

`VaultDocument.duplicatesOf(record)` groups records with an equal normalized
`(type, title, username)` key. The form shows a warning with the conflicting title; saving still
proceeds. Nothing merges automatically.

## 7. Generator models

`PasswordOptions` (length 8–128, lower/upper/digits/symbols/custom/exclusions, ambiguity filter)
and `PassphraseOptions` (3–10 words from a ~700-word built-in list, separator, capitalisation,
digit insert). Results carry a score computed by `PasswordStrength` from entropy and pattern
penalties.

## 8. Format versions

| Field | Version 1 meaning |
| --- | --- |
| `formatVersion` | envelope layout |
| `cryptoVersion` | AEAD/format of wrapped key and payload |
| `schemaVersion` | vault document model |
| `kdf.version` | Argon2id parameter semantics |

Bumping any of these requires a migration path and a new reader branch; readers refuse unknown
numbers rather than guessing.

## 9. Migration policy

1. Read `schemaVersion` from the authenticated header before decrypting.
2. Decrypt with the *current* payload reader only if `schemaVersion == 1`.
3. For future versions, present "this vault was created by a newer PASSNEST" and stop.
4. Migrations, when introduced, run in memory and are written back with a bumped version and a
   pre-migration `.bak`.
