# DEVELOPMENT ROADMAP

## Step 1 — Blueprint (documents absent from this workspace)

Expected outputs: product requirements, security architecture, threat model, UI/UX specification,
data model, tech stack, project structure, backup specification, testing strategy, roadmap,
decisions log.

**Status:** files were not delivered. The corresponding documents in this repository were written
during Step 2 and flag every reconstructed security decision for approval in `DECISIONS_LOG.md`.

## Step 2 — Source implementation (this delivery)

Delivered: the Flutter source for all specified features, Android platform configuration,
15 test files, brand system, documentation and transfer tooling.

Not delivered by design or by environment limits: compiled Windows/Android binaries, a generated
`windows/` runner, an executed test report, and an independent security review.

## Step 3 — Verification and hardening (next)

**Goal:** turn unverified source into a verified product.

1. Install the toolchain on the build PC; run `flutter doctor -v`.
2. `flutter pub get`, `dart format`, `flutter analyze`; fix every finding.
3. `flutter test`; fix failures, keeping assertions intact.
4. `bash tool/scaffold_windows.sh`; build and exercise Windows.
5. Build Android debug and release; dump permissions; confirm no `INTERNET`.
6. Manual security pass on hardware:
   - create, lock, unlock, wrong-passphrase throttling;
   - biometric enrol/remove/change-enrolment behaviour;
   - clipboard clear with and without a clipboard manager;
   - background lock and Windows session lock;
   - backup export/import on both platforms and in both directions;
   - failed restore leaves the previous vault intact;
   - corrupted primary recovers from `.bak`.
7. Measure Argon2id unlock time on a low-end Android device; tune parameters only through a
   versioned format change.
8. Add widget tests for keyboard navigation, destructive dialogs and the lock transition.
9. Update `IMPLEMENTATION_STATUS.md` with real results; change no claims that were not observed.

**Exit criteria:** acceptance criteria in `PRODUCT_REQUIREMENTS.md` §7 all met, with evidence.

## Step 4 — Build and packaging

- Windows release build plus an installer (optional) and a code-signed executable.
- Android App Bundle with a release keystore held outside source control.
- Reproducible build notes and checksums; version/tag the source.
- Verify the release APK manifest and the Windows binary's absence of network imports.

## Step 5 — Release readiness

- Independent code review of `crypto/`, `data/` and `backup/`.
- Optional external penetration test focused on the file format and restore path.
- Publish the security notes with the app so users understand the threat model.
- Establish a disclosure channel and a patch process.
- Only then consider a public release; no certification claims without certification.

## Backlog (explicitly out of scope unless requested)

Autofill/browser extension, TOTP, password sharing, import from other managers, multiple vaults,
Windows Hello-bound keys (native plugin), Android Autofill Service, biometric-bound Keystore keys,
iCloud/Drive sync (contradicts the product's premise).
