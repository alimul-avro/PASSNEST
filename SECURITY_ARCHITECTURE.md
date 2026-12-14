# SECURITY ARCHITECTURE

> Reconstructed for Step 2 because the Step 1 blueprint was absent. Every choice below is
> implemented in code; each security-critical choice is flagged in `DECISIONS_LOG.md`.

## 1. Threat posture

PASSNEST assumes the operating system may be compromised at runtime, that files may be copied,
and that the device may be lost. It aims to make a stolen vault file useless without the master
passphrase, and to keep secrets out of every place a casual observer can see.

It does not attempt to defend an unlocked vault against malware running as the same user.

## 2. Algorithms

| Purpose | Choice | Parameters |
| --- | --- | --- |
| Key derivation | Argon2id (RFC 9106) | vault: m=19 456 KiB, t=2, p=1, 32-byte output; backup: m=47 104 KiB, t=3, p=1 |
| Authenticated encryption | AES-256-GCM | 256-bit key, 96-bit random nonce, 128-bit tag |
| Hashing (format digests) | SHA-256 | used only where a fingerprint is needed |
| Randomness | platform CSPRNG | `Random.secure()`, rejection sampling for integers |
| Comparison | constant-time | key and tag comparison helpers |

Implemented by the reviewed `cryptography` package. No primitive is hand-rolled.

## 3. Key hierarchy

```
master passphrase (never stored)
        │  Argon2id(salt, m, t, p)
        ▼
   KEK (32 bytes, wiped after use)
        │  AES-256-GCM key wrap, AAD = authenticated header
        ▼
   data key (32 random bytes, held in SecretBytes)
        │  AES-256-GCM payload encryption
        ▼
   encrypted vault payload
```

Consequences:

- Changing the master passphrase unwraps and re-wraps the data key under a new salt. Because the
  KDF parameters are part of the payload's associated data, the payload is re-encrypted too, but
  the data key itself does not change.
- Biometric unlock stores a device-bound copy of the **data key**, so a passphrase change does not
  invalidate it.
- A restore generates a **new** data key, so stale biometric copies are explicitly deleted.

## 4. On-disk vault (`passnest.vault`, format 1)

```json
{
  "format": "passnest.vault",
  "formatVersion": 1,
  "cryptoVersion": 1,
  "schemaVersion": 1,
  "writeCounter": 3,
  "kdf": { "algorithm": "argon2id", "version": 1, "memoryKib": 19456,
           "iterations": 2, "parallelism": 1, "keyLengthBytes": 32, "salt": "…" },
  "wrappedKey": { "algorithm": "aes-256-gcm", "ciphertext": "…", "nonce": "…", "tag": "…" },
  "payload":    { "algorithm": "aes-256-gcm", "ciphertext": "…", "nonce": "…", "tag": "…" }
}
```

Associated data is canonical JSON (sorted keys, no whitespace):

- **Key wrap AAD:** `format, formatVersion, cryptoVersion, kdf`. Stable for the vault lifetime, so
  the wrapped key stays valid as the vault changes.
- **Payload AAD:** the same fields plus `schemaVersion` and `writeCounter`. Any change to the
  schema, the KDF parameters or the write counter breaks authentication.

Nonce handling: a fresh 96-bit random nonce per write. With a stable data key, the birthday bound
is the only limit; the authenticated `writeCounter` is capped at 1 000 000 and the engine refuses
further writes beyond it, directing the user to export and restore.

## 5. Write path

1. Serialize the document to canonical JSON in memory.
2. Encrypt with the data key, new nonce, payload AAD for `writeCounter + 1`.
3. Write the complete envelope to `passnest.vault.tmp-<random>` and flush.
4. Rotate the current file to `passnest.vault.bak`.
5. Rename the temporary file into place. On failure, restore the `.bak`.

No plaintext is ever written, because encryption happens before any file operation. Reading tries
the primary file, then `.bak`; a recovered copy is authenticated and promoted back to primary.

## 6. What is deliberately not present

No SQLite, WAL or journal files (so none can leak plaintext), no HTTP client, no crash reporter,
no logging of values, no analytics identifiers, no plaintext export.

## 7. Biometric design

`local_auth` presents the platform prompt; on success the app reads the data key from
`flutter_secure_storage` (Android Keystore / Windows DPAPI) and decrypts the vault normally.

Security properties:

- A failed, cancelled or unavailable biometric leaves the vault locked.
- A stored key that no longer decrypts is deleted and the passphrase is required.
- Biometrics never replace encryption; they release a key that is still used with real AEAD.

Limits, stated in-app: this is a convenience gate, not extra cryptographic strength against an
attacker who already controls the OS account. Android is limited to strong biometrics; Windows
Hello may accept a PIN.

## 8. Clipboard

Copy is explicit; the UI confirms. Clearing after the configured delay only replaces the clipboard
if it still holds the exact value we wrote. Third-party clipboard managers and OS clipboard history
may retain their own copies; PASSNEST says so rather than pretending otherwise.

## 9. Locking

Locking drops the data key (zeroed), the decrypted document, the header, and the activity clock;
dismisses pushed routes; and clears a pending clipboard value. There is no lock overlay over live
content: the vault UI is replaced by the lock screen.

## 10. Failure behaviour

- Wrong passphrase → `InvalidPassphraseException`, vault stays locked, attempt recorded.
- Tampered header, ciphertext or tag → authentication failure, nothing decrypted.
- Damaged primary with intact `.bak` → recovered, flagged to the user.
- Damaged both → explicit corruption message directing to backup restore.
- Unsupported newer versions → refused rather than guessed.
