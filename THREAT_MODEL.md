# THREAT MODEL

## 1. Assets

| Asset | Where it lives | Impact if disclosed |
| --- | --- | --- |
| Master passphrase | User's memory, transient method arguments | Full vault access |
| Data key | RAM while unlocked; OS keystore copy for biometrics | Full vault access |
| Record secrets | Encrypted payload | Account takeover for affected services |
| Vault metadata | Encrypted payload (counts, categories, tags) | Limited insight into the user's accounts |
| Encrypted vault file | App-private folder | Offline guessing target |
| Encrypted backups | User-chosen locations | Offline guessing target |

## 2. Adversaries

| # | Adversary | Capability | Mitigation | Residual risk |
| --- | --- | --- | --- | --- |
| A1 | Opportunistic thief with the device | File access, no passphrase | AEAD vault, Argon2id, auto-lock, no plaintext anywhere | Weak passphrase can be guessed offline |
| A2 | Malware as the same OS user | Read/write files, keylogging, screen capture | Nothing meaningful while unlocked | **Accepted**: an unlocked vault on a compromised OS is exposed |
| A3 | Attacker with a copy of the vault file | Offline guessing at scale | Argon2id memory-hard KDF; versioned parameters | Cost scales with passphrase entropy |
| A4 | Tampering with the file | Modify header/ciphertext/metadata | AAD binds header; GCM tag verifies; versions refused | Rollback to an older valid file is possible (no external monotonic state) |
| A5 | Shoulder surfing / screenshots | View screen | Secrets masked by default; lists never show secrets | Revealed values are visible by definition |
| A6 | Clipboard snooping | Monitor clipboard | Timed clear of values we placed | Third-party clipboard history may retain copies |
| A7 | Lost backup file | Offline guessing | Separate backup passphrase, Argon2id at higher cost | Backup passphrase strength is the user's responsibility |
| A8 | Malicious backup file | Crafted file to exploit the import path | Strict format/version validation, bounded KDF parameters, AEAD authentication, record-count cross-check | Parser bugs would be the only route (JSON only, no code execution) |
| A9 | Device borrowing with biometrics enrolled | Unlock as the device owner | Biometrics only work for enrolled biometrics on that device; lock timeouts apply | A willing device owner can unlock; that is intended |
| A10 | Changed biometric enrolment | Add a fingerprint to an unlocked device | Stored device key may still decrypt; the attacker must first control the unlocked OS | Documented limitation |

## 3. Trust boundaries

1. **User ↔ app**: passphrase entry. Never persisted, never logged.
2. **App ↔ OS storage**: only ciphertext and non-sensitive settings cross this boundary.
3. **App ↔ OS keystore**: a single 32-byte data key, protected by the platform.
4. **App ↔ file picker**: only encrypted `.pnvault` bytes, chosen by the user.

The only network boundary is the updater. It contacts GitHub, only when the person allows internet access, and installs
only files signed with the project's own key. It never reads the vault.

## 4. Explicitly out of scope

- Physical coercion of the user.
- Compromised firmware, hypervisor or hardware keylogger.
- Side-channel attacks on the CPU or on Argon2id's memory access pattern (Argon2id is the
  side-channel-resistant variant, but not a formal guarantee).
- Denial of service by deleting the vault file (recoverable from backup).
- Supply-chain compromise of the Flutter toolchain or pub packages. Mitigation available to the
  team: pin versions, review lockfile diffs, build in a controlled environment.

## 5. Abuse of legitimate features

| Feature | Abuse | Control |
| --- | --- | --- |
| Restore over a locked vault | Replace someone's vault to cause data loss | Requires the backup passphrase, an explicit destructive confirmation, keeps `.bak` |
| Delete vault | Destroy data from an unlocked session | Requires the vault to be unlocked and two confirmations |
| Clipboard copy | Exfiltrate via clipboard managers | Explicit action, timed clear where possible, honest warning |
| Duplicate warning | Social engineering ("already saved") | Advisory only; nothing is merged or deleted automatically |

## 6. Security claims we do and do not make

**We claim:** standard primitives, authenticated encryption, memory-hard KDF, no plaintext at
rest, no network use except optional updates, no recovery backdoor, tamper detection, cross-platform format parity.

**We do not claim:** formal verification, independent audit, certification, resistance to a
compromised OS, or protection from a user who shares their passphrase.
