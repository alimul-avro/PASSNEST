# SECURITY IMPLEMENTATION NOTES

How each security property is actually implemented, and where the limits are.

## 1. Passphrase handling

- The master passphrase is a `String` parameter from the field to `VaultSession`. It is never
  stored on a model, never written to preferences, never logged, and never placed in an exception
  message.
- **Limit:** Dart strings are immutable and the garbage collector may copy them, so a passphrase
  cannot be reliably zeroed from memory. We mitigate by holding derived keys in
  `SecretBytes`/`Uint8List` and zeroing those on lock. This is stated rather than overclaimed.
- Passphrase requirements: at least 12 characters, not entirely one character class, and it must
  match confirmation. Strength is shown as guidance, not as a gate beyond the minimum.
- Delays after repeated failures: `AuthService` counts failures in preferences and enforces an
  increasing pause (1 s, 2 s, 4 s… capped). This is anti-shoulder-surfing UX, **not** offline
  cracking resistance.

## 2. Key lifecycle

| Moment | Action |
| --- | --- |
| Unlock | Argon2id → KEK → unwrap data key → `SecretBytes`; decrypt payload |
| Persist | Re-encrypt with next counter; data key stays mounted |
| Lock / timeout / background | `SecretBytes.destroy()` zeroes the key, document dropped, state locked |
| Change passphrase | Verify current → new salt → new KEK → rewrap → re-encrypt payload |
| Restore | New random data key; old biometric key deleted |
| Biometric enrol | Copy of the data key into Keystore/DPAPI-backed storage |
| Biometric failure | No key returned; stale/undecryptable keys deleted |

`VaultSession` exposes `requireDataKey()` only internally and throws `VaultLockedException` when
locked, so screens cannot accidentally use a dead key.

## 3. Encryption details

- AES-256-GCM, 12-byte random nonce, 16-byte tag, from `package:cryptography` (pure Dart).
- AAD is canonical JSON of the header, so **any** metadata edit invalidates decryption.
- Key wrap and payload use the same primitive but different AAD contexts and independent nonces.
- Write counter: 0 on creation, incremented per save, authenticated, hard cap 1 000 000.
- Ciphertext, nonce and tag are base64 in JSON; keys are never serialized.

## 4. Storage

- Vault path: application support directory (`path_provider`), never external/shared storage.
- Writes are atomic: encrypt in memory → temp file → rotate `.bak` → rename.
- `.bak` also provides crash recovery; a recovered vault is authenticated before use.
- No database, journal or WAL exists, so there is nothing to leak plaintext.
- Android: `allowBackup=false`, data-extraction rules exclude the vault from cloud backup and
  device transfer.
- Preferences hold only theme, timeouts, generator defaults and failure counters.

## 5. Backups

- Always encrypted with a **separate** passphrase and a fresh data key at a higher KDF cost.
- Header fields (`createdAt`, `recordCount`, `restoreId`, schema) are authenticated; a mismatch
  after decryption aborts the restore.
- Restore writes to a temp file and rotates the previous vault to `.bak` before renaming, so a
  failed restore leaves the old vault usable.
- Restoring over an existing vault requires an explicit destructive confirmation.

## 6. Biometrics

- `local_auth` with `biometricOnly: true` on Android; Windows Hello (which may accept a PIN)
  because the Windows implementation ignores that flag.
- The device key is read only after a successful prompt; it is a copy of the data key, not a
  passphrase replacement.
- A key that fails to decrypt is deleted, forcing the passphrase.
- Honest in-app wording: convenience gate, not additional cryptographic strength.

## 7. Clipboard

- Copy is explicit and confirmed with a toast naming the field, never the value.
- Timed clearing compares the clipboard against the exact value we wrote before overwriting.
- Clipboard history in the OS or third-party managers is outside our control; the app says so.

## 8. Auto-lock

- Inactivity timer (1–30 minutes, default 5) with a 15-second ticker.
- Optional immediate lock when the app is suspended/backgrounded.
- On resume, elapsed wall-clock time is compared with the timeout, covering the case where timers
  were frozen (including a Windows session lock).
- Lock tears down routes to avoid a stale unlocked screenshot behind the lock screen.

## 9. Logging and errors

- `SafeLogger` accepts only whitelisted event names, and only in debug builds; it never receives
  values. There are no `print` calls in `lib/`.
- User-facing errors describe the action to take, never the secret or the key material.
- A source-level test fails the suite if `print(`, `debugPrint(` or a `TODO` appears in `lib/`.

## 10. Offline enforcement

- `INTERNET` in the release manifest is for the updater only (`lib/core/services/app_updater.dart`), which stays
  offline until the person allows it and accepts only releases signed with the project's Ed25519 key.
- No other networking code, networking package, web view or URL launcher in the dependency graph.
- `test/security/offline_policy_test.dart` scans dependencies, manifests and source.

## 11. Verification status

The crypto, storage and backup logic is covered by tests using the real implementations. Those
tests have **not been executed** on the authoring machine (no Flutter SDK). Platform behaviour —
biometric prompts, clipboard clearing, session lock, permission merge in a release APK — is
**unverified** and listed as such in `IMPLEMENTATION_STATUS.md`.

## 12. Review checklist for future changes

1. Does the change touch key material? If yes, does it zero what it can and avoid logging?
2. Does it add a field to the vault/backup header? If yes, add it to the AAD and bump versions.
3. Does it add a dependency? Check for network I/O and analytics.
4. Does it display a secret? Confirm masking, per-field reveal, and that search excludes it.
5. Does it write a file? Confirm atomic write and no plaintext temp.
6. Does it add a UI control? Confirm it is implemented, not a placeholder.
