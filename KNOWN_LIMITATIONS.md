# KNOWN LIMITATIONS — STEP 3

These are real, current limitations. None of them is a claim that something works.

## Security / cryptography

1. **No independent audit.** PASSNEST has not been audited, certified or penetration-tested by a
   third party. Nothing in the app or docs claims otherwise.
2. **Biometrics release the vault data key.** The OS-protected store holds the data key itself
   (DPAPI on Windows, Keystore-backed EncryptedSharedPreferences on Android). A successful OS prompt
   returns the raw key. Biometrics therefore do not add cryptographic strength against an attacker
   who controls the OS account; they replace typing the passphrase.
3. **Best-effort memory zeroization.** Dart cannot guarantee that VM/GC copies of key material are
   wiped. Buffers we own are zeroed; that is a reduction in exposure window, not a guarantee.
4. **Argon2id is pure Dart.** 19 MiB / t=2 / p=1 takes roughly 0.5–3 s on mid-range phones. This is
   intentional and was **not benchmarked on the test device** in this step.
5. **The waits after wrong passphrases protect the app, not a copied file.** They grow from 5 seconds to
   1 hour and survive a restart. Someone who can copy the vault file or edit the settings of the app gets
   around them. Against that, only Argon2 and a good passphrase help.

## Platform

6. **Android `minSdk` is effectively 24**, although 23 is declared: a plugin raises the merged
   minimum. Devices on API 23 cannot install the APK.
7. **Release APK is signed with the debug keystore.** It installs and runs, but it is not a
   distributable, updatable release build. See `BUILD_INSTRUCTIONS.md` §6 for signing.
8. **Windows Hello may accept a PIN** (the Windows plugin ignores `biometricOnly`). The UI states
   this instead of claiming fingerprint-only behaviour.
9. **No native Windows session-lock hook.** Locking relies on lifecycle signals plus elapsed time on
   resume. Covered by tests at the logic level, not by a real Windows session lock.
10. **Clipboard clearing is best effort.** Once a value reaches the OS clipboard, third-party
    clipboard managers and keyboard utilities may retain it. PASSNEST clears only values it copied
    and only if they are still present.
11. **No installer for Windows.** Ship the whole `Release` folder (EXE + DLLs + `data\`).
12. **Launcher icon.** Android uses a vector drawable; the Windows `.ico` is the default Flutter
    icon.

## Build environment

13. **Toolchain is pinned forward.** Gradle 9.5.0 / AGP 9.3.1 / Kotlin 2.4.20 / compileSdk 36 are
    required by Flutter 3.50. An older Flutter SDK will reject these versions, and a newer one may
    require higher ones. `BUILD_INSTRUCTIONS.md` states the pairing.
14. **Gradle builds need headroom.** With ~2 GB of free RAM the daemon can crash; the committed
    settings are deliberately modest (`-Xmx2048m`, 2 workers, Kotlin in process).
15. **Kotlin incremental compilation is disabled** (`kotlin.incremental=false`) because it failed on
    Windows. Builds are slower but deterministic.
16. **Flutter 3.50 deprecation notices** (64 info-level, `package:flutter/material.dart` →
    `material_ui`). Not errors; migrating raises the minimum Flutter version.

## Verification gaps (honest)

17. **No full UI automation.** Buttons, dialogs, keyboard shortcuts, window resizing, light theme and
    every screen's layout were **not** exercised. Visual checks covered onboarding and the
    master-passphrase form only.
18. **No device-to-device backup test.** Windows→Android and Android→Windows restores were not
    performed. The format is identical by construction and covered by codec tests.
19. **No biometric prompt executed** on either platform (needs a live OS prompt).
20. **No network-disabled runtime test**; the absence of network code outside the updater is proven from source,
    dependencies and the release manifest.
21. **No Argon2id timing measurement** on the target phone.

## Product

22. **No passphrase reset and no recovery key.** By design. An encrypted backup plus its passphrase
    is the only recovery path.
23. **Local sync needs both devices on one network with PASSNEST running**, in the tray or in the background.
    There is no cloud. When the same item changed on both, the newer change wins and the older one goes to the
    history of the item. Changes that arrive while PASSNEST is locked wait in an encrypted mailbox until the
    unlock. Items over 6 MB, and logins that Android Autofill saved while the app was locked, travel after the
    next unlock. Some phones end background apps to save power; the sync page has a button to allow it.
25. **Unlocking by phone is PASSNEST's own protocol**, not WebAuthn: that one needs Bluetooth and an internet
    relay between a phone and a PC. PASSNEST must run on the phone. While it is set up, the locked PC
    accepts connections from paired devices. Like a biometric key, it replaces typing the passphrase and
    gives no protection against someone who controls both devices.
26. **Missing compared with KeePassXC:** SSH agent, hardware keys (YubiKey), website icons, passkey prompts
    inside the username field, and counter-based codes (HOTP) in the browser extension. Databases that
    need a hardware key can't be opened.
27. **Not run yet:** the extension in Firefox, Android Autofill, passkeys on Android, and local sync and phone
    unlock between two real devices. Automated tests cover sync and phone unlock over a local connection.
28. **Passkeys on Android** need Android 14 or newer. Only browsers on a built-in list may ask for a website:
    Chrome, Firefox, Edge, Brave, Samsung Internet, Opera, Vivaldi and DuckDuckGo.
29. **Browsers install extensions by themselves only from their stores.** Until PASSNEST is there, the last
    steps are done by hand, and Firefox forgets the extension when it closes.
31. **Imports** read only unencrypted exports of other apps, and no KeePass 1 (`.kdb`) files. A `.passnest` file can't
    have a key file or take new passkeys on Android.
30. **In the tray, an update waits for the lock.** With a connected device PASSNEST keeps running, so it installs an update once the vault is locked.
24. **Custom fields, tags and categories are local to a vault** and travel in backups; there is no
    schema migration beyond rejecting newer schemas.
