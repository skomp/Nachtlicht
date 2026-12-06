# Nachtlicht M4 — Hardening and distribution (design)

Date: 2026-12-06. Parent spec: `docs/superpowers/specs/2026-12-05-nachtlicht-design.md` (§2 milestone M4, §7, §7a, §8).

## 1. Intent

M0–M3 are built and merged. M4 makes the app something the owner can hand to other people and trust for daily use: measured performance, proven recovery, an accessibility pass, install docs, a licence, and a pipeline that builds, tests and publishes a signed release.

Success: a tagged release on GitHub carries a signed, notarized **Nachtlicht Extended** download that opens on another Apple Silicon Mac without a warning; the pipeline can run on the owner's own M1/M2 while the repository is private; the spec's performance targets are measured and recorded.

## 2. Owner decisions (2026-12-06)

- Plan all of M4 as one milestone; CI/CD is part of it.
- The pipeline produces **signed** binaries for a release, and **only the unsandboxed app (Nachtlicht Extended) is published** to GitHub Releases. The sandboxed standard app is built, signed and tested but not published (it stays App Store-ready for later; App Store submission is out of scope).
- Nothing runs yet: the repository is private and has no free macOS runners. Workflows start only by hand until the owner switches on automatic triggers.
- The owner follows the builder's recommendations elsewhere: self-hosted Apple Silicon runner (the owner's M1 or M2) while private.
- Licence: **MIT**, copyright **Robert von Massow**, 2026.
- Bundle identifiers become `io.github.skomp.nachtlicht` (standard) and `io.github.skomp.nachtlicht.extended` (Extended) before the first release.
- The owner has **no paid Apple Developer account yet**. The release workflow is built completely but cannot succeed until the account and secrets exist; it fails early and clearly without them.

## 3. Goals, non-goals, anti-goals

**Goals**
1. CI workflow: build both flavours, run all tests, fail on any compiler warning, verify the standard binary contains no private-API strings.
2. Release workflow: build both flavours with Developer ID signing and the hardened runtime, notarize and staple the Extended app, package it as a signed, notarized installer (`.pkg`) and publish that to a draft GitHub Release with a SHA-256 checksum; keep the signed standard app as a workflow artifact only.
3. Runner guide for registering the owner's M1/M2 as a self-hosted runner, and the secrets the release needs.
4. Performance: a measurement script and recorded numbers against the targets (≈0 % idle CPU, no periodic wake-ups while stable, memory in the tens of MB), for the standard app and for Extended with ambient and flicker on.
5. Recovery: automated tests for every recovery path the model owns; a manual checklist for the rest.
6. Accessibility review of the popover and every settings tab, with fixes.
7. Compatibility: a checklist for an M1/M2 run and a documented support statement.
8. Install docs in the README.
9. Licence: MIT, `LICENSE` file, README note.
10. Close the known follow-ups (§8).

**Non-goals**: App Store submission; Intel Macs; macOS before 26; auto-update (Sparkle or similar); a disk image; Homebrew cask; telemetry of any kind.

**Anti-goals** (the release fails even if it "works" when):
- a workflow runs or spends minutes before the owner switches it on;
- a release is published unsigned, un-notarized, or with a failing test;
- the sandboxed standard app is published to GitHub Releases;
- signing material leaks into logs, artifacts or the repository;
- a self-hosted runner stays attached once the repository is public (fork pull requests could run code on the owner's Mac).

## 4. Constraints and facts

- Build: Swift 6.2 tools, macOS 26 SDK; the owner's Mac has Xcode 27.2. A runner needs a comparable Xcode.
- `scripts/build-app.sh` already takes `--sign <identity>`, but signs without `--options runtime` and `--timestamp`; notarization requires both. The version comes from `git describe --tags`, so a CI checkout needs full history and tags. `CFBundleShortVersionString` is currently that describe string (e.g. `m3a-21-g…`), which is not a valid release version.
- Notarization needs a paid Apple Developer account. The owner has none yet (§2), so signing, notarization and the hardened-runtime/`dlopen` assumption cannot be verified in this milestone; they are verified by the owner's first signed release (checklist item).
- Bundle IDs today are `local.nachtlicht.app` / `local.nachtlicht.extended`. Changing them moves the config: the sandboxed standard app's container (`~/Library/Containers/<bundle id>/…`) and the unsandboxed Extended app's Application Support path. Installed test copies would start from defaults without a one-time copy.
- Extended resolves private frameworks with `dlopen` at run time; the hardened runtime allows this for Apple-signed system frameworks (library validation accepts platform binaries). No extra entitlement is expected; the owner's first notarized build confirms it (checklist).
- Config recovery exists already: `ConfigStore.load()` copies an unusable file to `config.json.corrupt` and returns defaults with `recovered = true`.
- GitHub: on a private repo, macOS minutes on hosted runners are billed at a multiple; on a public repo they are free. Self-hosted runners cost nothing but run untrusted code if fork pull requests are allowed.

## 5. Approaches considered

**Where builds run**
- *Self-hosted runner on the owner's M1/M2* (chosen while private): free, real hardware, the owner controls Xcode. Cost: the owner maintains it; must be removed before going public.
- *GitHub-hosted macOS runners*: zero maintenance, free only once public. The workflows take the runner label as an input so the same files switch over.
- *Local release script only, no Actions*: simplest, but no record and no repeatability. Rejected; the scripts are still runnable locally because the workflows call them.

**How releases are signed**
- *Developer ID + notarytool with an App Store Connect API key* (chosen): no Apple ID password in CI, revocable key.
- *Apple ID + app-specific password*: works, but ties CI to a personal login. Rejected.
- *Ad-hoc fallback when secrets are missing*: rejected for releases (owner wants signed binaries; an anti-goal forbids unsigned publication). The release workflow fails early and clearly instead. CI builds stay ad-hoc.

**Packaging** (owner: "the less people can get wrong, the better")
- *Installer package (`.pkg`)* (chosen): double-click, Continue, done; it always lands in `/Applications`, so the app can't be run from a download folder or a mounted image (which breaks launch at login and triggers App Translocation). A pre-install script quits a running copy first, so gamma and the backlight are restored before the files are replaced. Cost: needs a second certificate from the same account (Developer ID Installer), and uninstalling is a documented manual step.
- *Disk image with a drag-to-Applications link*: familiar, one certificate, but users can still run the app from the mounted image or skip the drag. Rejected.
- *Zip*: the most ways to get it wrong (runs from Downloads). Rejected.

## 6. Design

### 6.1 Build script changes
- `--sign <identity>` with a real identity adds `--options runtime --timestamp`; ad-hoc (`-`) stays as today.
- New `--version <x.y.z>` sets `CFBundleShortVersionString`; `CFBundleVersion` gets the commit count. Default keeps today's describe-based behaviour for local builds.
- New `scripts/check-private-api.sh <app>` (the M3b R4 `strings` check) `scripts/build-pkg.sh <app> <version>` (`pkgbuild` with install location `/Applications`, a `preinstall` script that asks a running copy to quit — by bundle ID, old and new — and waits up to 10 s, then `productbuild` with a short welcome/licence page; signed with the Developer ID Installer identity when given, unsigned otherwise for local tests), and `scripts/notarize.sh <pkg>` (`notarytool submit --wait`, `stapler staple`, `spctl --assess --type install` check). All are used by the workflows and runnable locally.

- Bundle IDs change to `io.github.skomp.nachtlicht` / `io.github.skomp.nachtlicht.extended` (build script and any code that names them). `scripts/migrate-config.sh` copies an existing config from the old location to the new one once, only if the new one does not exist, and prints what it did; the owner runs it. The standard app's entitlements stay the sandbox entitlement; signing it with Developer ID keeps the sandbox.

### 6.2 CI workflow (`.github/workflows/ci.yml`)
- Trigger: `workflow_dispatch` only, with an input `runner` (default the self-hosted labels `[self-hosted, macOS, ARM64]`; `macos-latest` once public). A comment shows the `push`/`pull_request` lines to add later.
- Steps: checkout with full history and tags; print Xcode/Swift versions; `swift build` with warnings counted as failures; `swift test`; build both flavours (ad-hoc); private-API check on the standard app; upload nothing.
- Concurrency group per ref; timeout 30 min; minimal `permissions: contents: read`.

### 6.3 Release workflow (`.github/workflows/release.yml`)
- Trigger: `workflow_dispatch` with inputs `tag` (must match `v<major>.<minor>.<patch>` and exist) and `runner`.
- Fails early if any signing secret is missing.
- Steps: checkout the tag; run the CI steps; import the Developer ID certificate into a temporary keychain (deleted in an `always()` step); build both flavours with `--sign` and `--version`; verify the Extended app with `codesign --verify --strict`; build `Nachtlicht-Extended-<version>.pkg`, sign it with the installer identity, notarize and staple it, verify with `spctl --assess --type install`; create a **draft** GitHub Release for the tag with the `.pkg` and its `.sha256`; upload the signed standard app only as a workflow artifact (short retention).
- Secrets: `DEVELOPER_ID_CERT_P12` (base64; holds both the Developer ID Application and Developer ID Installer certificates), `DEVELOPER_ID_CERT_PASSWORD`, `DEVELOPER_ID_IDENTITY`, `DEVELOPER_ID_INSTALLER_IDENTITY`, `NOTARY_KEY_P8` (base64), `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`. Never echoed; `permissions: contents: write` only for this workflow.
- The owner publishes the draft by hand.

### 6.4 Runner and release docs (`docs/ci.md`)
Registering the M1/M2 runner (labels `self-hosted`, `macOS`, `ARM64`; an Xcode with Swift 6.2 or later and the macOS 26 SDK, selected with `xcode-select`; running as a service, a dedicated macOS user recommended), creating each secret, the release procedure (tag, run, check, publish), and the warning to remove the self-hosted runner before making the repository public.

### 6.5 Performance
`scripts/measure.sh` (written by the builder, run by the owner; needs a running app): samples CPU and memory with `top -l`, wake-ups with `powermetrics` if run with sudo or `top`'s idle-wakeup column otherwise, over a fixed window with the state stable; prints a table. Results recorded in `docs/performance.md` for standard idle, Extended idle, Extended with ambient on, Extended pinned. Pass marks: mean idle CPU below 0.5 %, fewer than 1 wake-up per second while stable, resident memory below 100 MB. The numbers are recorded, not enforced by the pipeline. If a target is missed, the cause is investigated and fixed in this milestone (known candidate: the ambient timer keeps polling while displays sleep or the app is disabled — fix it here).

### 6.6 Recovery
Unit tests for: corrupt JSON, truncated file, newer schema, unreadable file, wrong types → defaults, `recovered = true`, backup written, original untouched; Shift-at-launch; leftover backlight level with flicker off/on. Manual checklist: force quit and `kill -9` leave a usable screen; relaunch after a bad config shows the recovery notice.

### 6.7 Accessibility
Audit each view (popover, all settings tabs, shortcut recorder): every control has a label and a value in K, % or lux; logical focus order; full keyboard operation; no information by colour alone. Fix what is missing; add a VoiceOver section to the manual checklist.

### 6.8 Compatibility
Checklist for an M1/M2 (standard and Extended, the core visible checks and the Extended sensor/backlight checks). README support statement: Apple Silicon, macOS 26 or later; Extended features depend on private APIs measured on the owner's M5 Air.

### 6.9 Install docs and licence
README: download the installer from Releases, optionally verify the checksum, open it and follow the steps, first launch, what Extended does and that it uses private APIs, uninstalling (app + config paths), recovering a dark screen (emergency shortcut, Shift at launch, deleting the config). `LICENSE` (MIT, "Copyright (c) 2026 Robert von Massow") and a README licence line.

## 7. Testing and verification
Automated: the new recovery tests and any fixes' tests; the workflows are validated statically (`actionlint` if available, otherwise YAML parse) — never run in this milestone. Manual: new checklist items for performance, recovery, VoiceOver, compatibility, and the first signed release (the installer opens and installs without a warning on a second Mac, an upgrade over a running copy quits it cleanly; flicker and ambient still work under the hardened runtime).

## 8. Follow-ups closed in M4
1. One unreadable display triggers a global restore on every display reload — restore only that display.
2. The tint gap under the overlay fallback — document the limitation honestly (fixing it needs per-display colour the overlay can't provide) unless a cheap fix exists.
3. M3b docs: drift is re-pinned during the stream, not only after it settles (ADR 0004, README).
4. Hide the flicker section on Macs without a built-in display, decided from the model identifier (`hw.model` starting with `MacBook`); a MacBook in clamshell mode keeps it.
5. Ambient polling pauses while displays sleep or the app is disabled (see 6.5).

## 9. Left open / to confirm
- First release version: `v1.0.0`, as a draft the owner publishes (builder's call).
- Left to the builder: exact script flags, artifact retention, measurement window length, wording of docs.
