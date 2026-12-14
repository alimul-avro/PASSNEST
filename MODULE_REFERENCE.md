# MODULE REFERENCE

74 files under `lib/`, grouped by layer. Line counts are approximate.

## Entry points

| File | Responsibility |
| --- | --- |
| `lib/main.dart` | Binds the app, builds the theme, applies the lock gate, installs `AppScope` |
| `lib/app.dart` | `MaterialApp`, localisation-free copy, theme animation, navigator pop on lock, size constraints |

## `lib/core/`

| File | Responsibility |
| --- | --- |
| `errors/app_exception.dart` | `AppException` and subtypes: validation, corrupted vault, unsupported version, invalid passphrase, authentication failed, biometric, storage, internal; plus `userMessage` |
| `security/secure_random.dart` | `SecureRandomSource`: `nextInt(max)` with rejection sampling, `bytes(n)`, hex/uuid helpers |
| `security/random_source.dart` | Interface used by generators and codecs |
| `security/secret_bytes.dart` | Owner of a `Uint8List`; `destroy()` zeroes and marks destroyed |
| `security/safe_logger.dart` | Debug-only, whitelisted event names; never accepts values |
| `utils/canonical_json.dart` | Deterministic serialization: sorted keys, no whitespace, stable number formatting |
| `utils/formatters.dart` | Date/time, byte sizes, pluralisation, masked previews |
| `utils/id_generator.dart` | UUID v4 from CSPRNG |
| `utils/validators.dart` | Master passphrase, title, tags, URL, category, backup passphrase rules |
| `constants/app_metrics.dart` | Spacing, radii, breakpoints, control sizes |

## `lib/crypto/`

| File | Responsibility |
| --- | --- |
| `crypto_constants.dart` | Key/nonce/tag sizes, current format/crypto/schema versions, write cap |
| `kdf_parameters.dart` | Immutable Argon2id parameters with bounds checks and authenticated JSON |
| `key_derivation.dart` | Argon2id wrapper: `deriveKey(passphrase, salt, params)` |
| `aead_cipher.dart` | AES-256-GCM encrypt/decrypt with AAD, key length validation, `EncryptedPayload` |
| `key_comparison.dart` | Constant-time byte comparison |
| `vault_crypto_engine.dart` | Interface + `PassNestCryptoEngine`: derive KEK, wrap/unwrap data key, encrypt/decrypt document, `SecretBytes` lifecycle |

## `lib/data/`

| File | Responsibility |
| --- | --- |
| `atomic_file_writer.dart` | Temp-write → rotate `.bak` → rename, restore on failure |
| `encrypted_vault_file.dart` | Envelope parse/build, static AAD builders, version checks |
| `vault_storage.dart` | Resolves the app support directory, read primary/`.bak`, write with counter, delete |
| `secure_key_store.dart` | `flutter_secure_storage` wrapper for the device-bound data key |
| `preferences_store.dart` | Typed accessors over `shared_preferences`; no secrets |

## `lib/domain/`

| File | Responsibility |
| --- | --- |
| `models/record_type.dart` | Enum, labels, icons, accents, `RecordTemplate` and `TemplateField` |
| `models/vault_field.dart` | Custom field model with `FieldKind` |
| `models/vault_record.dart` | Record model, `fromJson`/`toJson`, secret-key awareness, searchable text, duplicate key |
| `models/vault_category.dart` | Category model with validation and colours |
| `models/vault_document.dart` | Vault root, CRUD helpers, stats, duplicates, JSON with schema checks |
| `models/app_settings.dart` | UI settings model with defaults and bounds |
| `vault/vault_query.dart` | Query object and matching/sorting |
| `generator/password_generator.dart` | `PasswordOptions`, unbiased generation, guaranteed classes, batch |
| `generator/passphrase_generator.dart` | `PassphraseOptions`, word selection, separator/capitalisation/digit |
| `generator/passphrase_wordlist.dart` | ~700 curated words plus a length filter |
| `generator/password_strength.dart` | Entropy estimate, penalties, score, label, suggestions |

## `lib/backup/`

| File | Responsibility |
| --- | --- |
| `backup_codec.dart` | Build/parse the `passnest.backup` envelope, AAD, validation, `createBackup`/`openBackup` |
| `backup_service.dart` | Export bytes, inspect a file into a `RestorePlan`, restore into a session, summaries |
| `backup_file_gateway.dart` | `file_picker` save/open adapter and its interface |

## `lib/application/`

| File | Responsibility |
| --- | --- |
| `auth_service.dart` | Passphrase assessment, failed-attempt counters, increasing delays, reset |
| `vault_session.dart` | State machine: needs setup / locked / unlocked; create, unlock, device-key unlock, persist, change passphrase, restore, lock; holds `SecretBytes` |
| `vault_controller.dart` | UI-facing mutations, query reapplication, selection, duplicate lookup, persistence, `lastSavedAt` |
| `biometric_service.dart` | Availability, enrol/remove device key, `authenticateAndReadKey` |
| `clipboard_service.dart` | Copy with pending clear, `clearIfPending`, `clearNow`, timers |
| `auto_lock_service.dart` | Lifecycle observer, inactivity ticker, elapsed check on resume, `lockNow` |
| `app_services.dart` | Composition root, `AppScope`, `PageInsets` |

## `lib/design/`

| File | Responsibility |
| --- | --- |
| `theme/app_colors.dart` | Exact light/dark palettes plus semantic accessors |
| `theme/app_typography.dart` | Inter and JetBrains Mono text styles |
| `theme/app_theme.dart` | Material 3 themes built from the tokens |
| `theme/theme_controller.dart` | `SettingsController`: persisted settings and notifications |
| `brand/passnest_logo.dart` | `CustomPainter` mark, lockups, symbol-only variant |
| `components/pn_foundation.dart` | Buttons, icon buttons, cards, badges, chips, tiles, headers, empty states, dividers |
| `components/pn_inputs.dart` | Text/search fields, segmented control, select/toggle/check rows |
| `components/pn_sensitive_value.dart` | Masked secret display with reveal/copy/regenerate |
| `components/pn_feedback.dart` | Notices, dialogs, prompts, toasts, strength meter, info rows, byte formatting |
| `layout/responsive.dart` | Breakpoint helpers, `PnPageScaffold`, responsive grid |

## `lib/features/`

| File | Responsibility |
| --- | --- |
| `onboarding/onboarding_flow.dart` | Decides welcome vs create vs unlock |
| `onboarding/welcome_screen.dart` | Brand introduction, create/restore entry points |
| `onboarding/create_passphrase_screen.dart` | Passphrase + confirmation + acknowledgement |
| `auth/auth_scaffold.dart` | Shared centred auth layout, heading, error notice |
| `unlock/unlock_screen.dart` | Passphrase, biometric, throttling, recovery help |
| `shell/shell_section.dart` | Navigation destinations |
| `shell/home_shell.dart` | Desktop sidebar/panes, mobile navigation, query and selection state |
| `dashboard/dashboard_screen.dart` | Stats, favorites, recents, categories, duplicate warning |
| `vault/vault_list_pane.dart` | Search, filters, sort, list rows, empty states |
| `vault/record_detail_pane.dart` | Detail pane and full page, copy/reveal/edit/delete/favorite |
| `vault/record_form_page.dart` | Create/edit for all types, custom fields, tags, generator dialog |
| `vault/categories_pane.dart` | Category grid with create/rename/delete |
| `vault/record_visuals.dart` | Type icons/accents and small visual helpers |
| `generator/generator_screen.dart` | Password/passphrase modes, options, results, copy |
| `backup/backup_screen.dart` | Export and import entry points, recent-file guidance |
| `backup/restore_flow_page.dart` | Backup summary, passphrase, new master passphrase, replacement confirmation |
| `settings/settings_screen.dart` | Appearance, security, biometrics, clipboard, vault, about |
| `settings/change_passphrase_page.dart` | Current + new passphrase, rewrap |
| `settings/security_info_page.dart` | Plain-language security limits and versions |
| `settings/about_page.dart` | Purpose, privacy statement, licences, disclaimer |

## Key public methods

| Type | Method | Contract |
| --- | --- | --- |
| `VaultSession` | `createVault(passphrase)` | Writes a new empty vault; state becomes unlocked |
| | `unlock(passphrase)` | Verifies and mounts key/document; records failures |
| | `unlockWithDeviceKey()` | Biometric path; removes stale keys |
| | `persist()` | Re-encrypts with the next write counter atomically |
| | `changePassphrase(current, next)` | Verifies, re-salts, re-encrypts |
| | `createVaultFromRestore(document, passphrase, {replaceExisting})` | Restores with a new key |
| | `lock()` / `dispose()` | Destroys key and document |
| `VaultController` | `addRecord`, `updateRecord`, `deleteRecord`, `toggleFavorite`, `setCategory`, `save` | Mutate, re-filter, persist, notify |
| `BackupService` | `createBackup`, `inspectBackup`, `restore` | Export bytes, plan a restore, perform it |
| `ClipboardService` | `copy(value:, sensitive:)`, `clearIfPending`, `clearNow` | Never clears foreign content |
| `AutoLockService` | `start`, `didChangeAppLifecycleState`, `lockNow`, `dispose` | Timer + lifecycle enforcement |
