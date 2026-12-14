# PROJECT STRUCTURE

## 1. Layering rule

Dependencies point **inwards**:

```
features/  →  application/  →  domain/  →  core/
     ↓             ↓             ↓
  design/       data/  crypto/  backup/
```

- `core/` depends on nothing but Dart/Flutter basics.
- `crypto/`, `data/`, `domain/` may depend on `core/`; `domain/` must not import Flutter widgets.
- `backup/` depends on `crypto/`, `domain/`, `core/`.
- `application/` orchestrates the above; it owns lifecycles and holds keys.
- `features/` and `design/` are the only UI layers; screens never touch files, keys or ciphers
  directly.

A quick enforcement check: `grep -rn "package:flutter/material" lib/domain` returns nothing.

## 2. Top level

```
PASSNEST/
├─ lib/                  application source (74 files)
├─ test/                 automated tests (15 files)
├─ android/              Android platform configuration
├─ windows/              generated Windows desktop host (not compiled here)
├─ assets/fonts/         bundled Inter and JetBrains Mono
├─ tool/                 scaffolding, cleanup, packaging, verification scripts
├─ pubspec.yaml          dependencies, fonts, SDK constraints
├─ analysis_options.yaml lint configuration
├─ README.md             overview and status
└─ <docs>.md             requirements, architecture, operations
```

`windows/` is the generated Flutter 3.50.1 desktop host. `tool/scaffold_windows.sh` reproduces it
if it is ever deleted.

## 3. `lib/` map

| Directory | Contents |
| --- | --- |
| `core/errors/` | `AppException` hierarchy and user-facing messages |
| `core/security/` | `SecureRandomSource` (CSPRNG, rejection sampling), `SafeLogger` |
| `core/utils/` | canonical JSON, validators, formatters |
| `core/constants/` | spacing, radii, breakpoints, crypto constants |
| `crypto/` | AEAD, Argon2id KDF, KDF parameter model, key wrapping engine |
| `data/` | atomic file writer, encrypted vault envelope, storage, secure key store, preferences |
| `domain/` | record types/templates, records, categories, document, query, generator, strength |
| `backup/` | backup envelope codec, service (export/plan/restore), file gateway |
| `application/` | auth/throttle, vault session, vault controller, biometrics, clipboard, auto-lock, services |
| `design/` | colours, typography, theme, brand painter, components, layout helpers |
| `features/` | onboarding, unlock, shell, dashboard, vault, generator, backup, settings |

## 4. `test/` map

| Directory | Contents |
| --- | --- |
| `helpers/` | harness (temp dir + storage + session), fast KDF wrapper, fake keystore |
| `crypto/` | AEAD engine, KDF parameter tests |
| `generator/` | password generator, passphrase generator |
| `vault/` | record/document/query, controller, session |
| `backup/` | codec, restore |
| `security/` | no-plaintext, auto-lock, clipboard, biometric, offline policy |

## 5. Naming conventions

- `Pn` prefix for design-system widgets; `_` prefix for private members.
- Screens end in `Screen`/`Page`; services end in `Service`; codecs/serializers end in `Codec`.
- File names are lower_snake_case and mirror the primary type.
- Exceptions end in `Exception` and extend `AppException` so the UI can map them consistently.

## 6. Adding a feature safely

1. Model it in `domain/` with JSON round-trip and a test.
2. Persist through `VaultController` only, never by writing files from a screen.
3. Expose UI in `features/` using `design/components/`.
4. If it touches secrets, add a case to `test/security/` and update
   `SECURITY_IMPLEMENTATION_NOTES.md`.
5. If it changes the on-disk format, bump the version and write a migration in the same change.
