# M4 Hardening and Distribution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Nachtlicht releasable: new bundle IDs and an MIT licence, release-grade build scripts, a signed and notarized `.pkg` for Nachtlicht Extended, manual-trigger CI and release workflows, the five M3 follow-ups closed, recovery and accessibility hardened, and performance measurable.

**Architecture:** Every release step is a shell script in `scripts/` that runs locally and that the workflows call. `scripts/ci-check.sh` is the single quality gate that both workflows run. App changes stay in the existing layers: pure logic in `NachtlichtCore`, platform glue in `NachtlichtPlatform`/`NachtlichtExtended`, and timers and UI in `NachtlichtUI`.

**Tech Stack:** Swift 6.2 package (macOS 26), Swift Testing, bash, `codesign`/`pkgbuild`/`productbuild`/`notarytool`/`stapler`, GitHub Actions (`workflow_dispatch` only), Ruby's YAML (Psych) for static workflow checks.

**Spec:** `docs/superpowers/specs/2026-12-06-m4-hardening-design.md` (parent: `docs/superpowers/specs/2026-12-05-nachtlicht-design.md`).

## Global Constraints

- **HARD RULES for every worker.** Never run `scripts/build-app.sh --install`. Never launch a built app. Never call the gamma, hotkey, overlay, SMAppService, location, or private display/HID APIs outside unit tests with fakes. Never run `preinstall` without `NACHTLICHT_PREINSTALL_DRY_RUN=1`. Never run `installer`, `notarytool`, `stapler`, `gh workflow run`, `gh release`, or `git push`. Never create certificates, keys or tokens. Never read or write the real `~/Library` (tests set `HOME` to a temporary directory). The owner's M2 copy is running and must not be disturbed.
- Bundle IDs: `io.github.skomp.nachtlicht` (standard) and `io.github.skomp.nachtlicht.extended` (Extended). The old IDs are `local.nachtlicht.app` and `local.nachtlicht.extended`.
- Licence: MIT, first line of the notice exactly `Copyright (c) 2026 Robert von Massow`.
- Release version format: `^[0-9]+\.[0-9]+\.[0-9]+$`; tags are `v<version>`. First release `v1.0.0`, published as a draft.
- Package name: `Nachtlicht-Extended-<version>.pkg`, plus `Nachtlicht-Extended-<version>.pkg.sha256` (output of `shasum -a 256 <file>` run in the file's directory, so it holds the bare file name).
- Install location `/Applications`. Supported: Apple Silicon (`arm64`), macOS 26 or later.
- Workflows trigger only on `workflow_dispatch`, with a `runner` input whose default is the JSON label list `["self-hosted","macOS","ARM64"]`. Timeout 30 min for CI and 60 min for release. CI `permissions: contents: read`; release `contents: write`.
- Secret names, exactly: `DEVELOPER_ID_CERT_P12`, `DEVELOPER_ID_CERT_PASSWORD`, `DEVELOPER_ID_IDENTITY`, `DEVELOPER_ID_INSTALLER_IDENTITY`, `NOTARY_KEY_P8`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`. Secrets are never echoed and never written inside the workspace.
- The sandboxed standard app is never attached to a GitHub Release.
- Performance pass marks: mean idle CPU below 0.5 %, fewer than 1 wake-up per second while stable, resident memory below 100 MB.
- `swift build` has 0 warnings; `swift test` passes; existing tests stay green.
- Scripts: `#!/usr/bin/env bash`, `set -euo pipefail`, a `-h/--help` usage, errors on stderr, exit 2 for usage errors and 1 for failures. They must run under macOS's stock bash 3.2 (no `mapfile`, associative arrays or `${var,,}`).
- Commit trailer on every commit:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  ```

### Already measured (do not re-derive)

| Fact | Value |
|---|---|
| `sysctl -n hw.model` on the owner's MacBook Air M5 | `Mac17,4`. Apple Silicon laptops from the M2 on report `MacNN,N`, so the spec's "`hw.model` starts with `MacBook`" rule would hide flicker on this very Mac. See Ruling P1. |
| IORegistry on the M5 Air (`ioreg -r -c IOMobileFramebuffer`) | The internal panel is `IONameMatched = "disp0,t8142"` and has **no** `external` key. External framebuffers are `dispext0…` with `"external" = Yes`. |
| Config paths | Both apps use `<Application Support>/Nachtlicht/config.json` (`AppModel.makeLive`). Sandboxed, that is `~/Library/Containers/<bundle id>/Data/Library/Application Support/Nachtlicht/`. Unsandboxed (Extended), it is `~/Library/Application Support/Nachtlicht/` **for any bundle ID**. See Ruling P2. |
| Tools on the owner's Mac | `actionlint`, `shellcheck`, `yamllint` and Python `yaml` are absent; `ruby -ryaml` works. |
| Ruby Psych | Parses the bare YAML key `on:` as the boolean `true`. Workflow checks must read `doc[true] \|\| doc["on"]`. |
| `pgrep -x NachtlichtExtended` | Matches the full 18-character name. |
| SIGTERM | The app handles it: `prepareForExit` (backlight back to the user's level, save), `restoreAll`, `exit(0)` (`Lifecycle.installTerminationRestore`). |

### Plan rulings (deviations from the spec, with reasons)

- **P1 (spec §8.4):** "Built-in display present" is decided from the IORegistry, not `hw.model`. The rule: some `IOMobileFramebuffer` service has no `external` property, or has it set to false. The spec's rule fails on the owner's own Mac (table above). Cost if wrong: on an unmeasured desktop the section shows or hides wrongly. A compatibility checklist item covers this.
- **P2 (spec §4/§6.1):** Only the sandboxed standard app's config moves with the bundle ID. Extended's unsandboxed path does not depend on it, so `migrate-config.sh` handles only the container.
- **P3 (spec §6.1 preinstall):** The preinstall stops running copies with SIGTERM, by executable name, using the app's own tested restore path. It does not send an AppleScript quit: the installer runs as root, outside the user's session, where `tell application id` is unreliable. It covers both old and new Extended installs (same executable name `NachtlichtExtended`), waits up to 10 s, and fails the install if a copy is still running.
- **P4 (spec §6.6):** An unreadable `config.json` cannot be copied, so no `config.json.corrupt` is written in that one case. Defaults, `recovered = true`, and the original left untouched still hold.
- **P5 (spec §6.6 checklist):** The recovery notice does not exist yet; Task 8 adds it. Without it, "relaunch shows the recovery notice" cannot be checked.
- **P6 (spec §8.1):** macOS has no per-display ColorSync restore. "Restore only that display" becomes: a display whose base read failed is not retried, and so triggers no global restore, until it has been offline and comes back.
- **P7 (spec §8.2):** The tint gap is documented, not fixed. The ADR 0003 known gap stays: a gamma→overlay switch whose identity write fails keeps the old tint under the overlay until the next apply. A guard needs a `DisplayOutput` protocol change, which is not cheap.

## Review Focus

1. **Upgrading over a running, pinned Extended app.** The user expects their own backlight level back and an untinted screen before the files are replaced. Task 3 tests that the preinstall's dry run targets `NachtlichtExtended` and stops it with SIGTERM.
2. **Another copy of the app with the same bundle ID elsewhere on disk** (e.g. `~/Applications/…`, `build/`). The installer must still install into `/Applications`, not "upgrade" the other copy. Task 3 tests that `BundleIsRelocatable` is false in the component plist.
3. **A release run that fails half-way on the owner's own Mac.** The temporary keychain is deleted, the user's keychain search list is restored, and the key files are removed. Task 4 tests that the cleanup steps run with `if: always()`.
4. **A release run without secrets, or with a bad or missing tag.** It fails before building anything, with a message naming what is missing. Task 4 tests the order of the steps and the tag pattern.
5. **A timed disable that expires while ambient polling is paused.** Polling resumes by itself when the app re-enables. Task 5 tests it.

---

### Task 1: Bundle IDs, licence and config migration

**Files:**
- Modify: `scripts/build-app.sh` (the two `bundle_id=` lines)
- Modify: the `Logger(subsystem:)` strings in `Sources/` (`local.nachtlicht` → `io.github.skomp.nachtlicht`; `local.nachtlicht.extended` → `io.github.skomp.nachtlicht.extended`)
- Create: `LICENSE`
- Create: `scripts/migrate-config.sh`
- Create: `scripts/tests/lib.sh`, `scripts/tests/test-migrate-config.sh`, `scripts/tests/test-bundle-ids.sh`, `scripts/tests/run.sh`

**Interfaces:**
- Produces: `scripts/tests/lib.sh` with `fail <msg>`, `assert_eq <expected> <actual> <msg>`, `assert_file <path>`, `assert_no_file <path>` and `make_temp_home` (prints a fresh directory; removed on EXIT). `scripts/tests/run.sh` runs every `scripts/tests/test-*.sh`, prints `PASS name`/`FAIL name`, and exits 1 if any fail. Later tasks add `test-*.sh` files that `run.sh` picks up.
- Produces: `scripts/migrate-config.sh [--dry-run]`. It reads `$HOME`, so tests use a temporary HOME.

- [ ] **Step 1: Write failing tests.**
  - `test-migrate-config.sh` uses a temporary HOME with `OLD=$HOME/Library/Containers/local.nachtlicht.app/Data/Library/Application Support/Nachtlicht` and `NEW=…/io.github.skomp.nachtlicht/…` (same tail):
    - (a) old config, no new container → exit 1, stderr contains `Launch the new Nachtlicht once`, no file created;
    - (b) old config and the new container's `Data` directory, but no new config → exit 0, the new `config.json` is byte-identical to the old one, stdout contains `Copied`;
    - (c) a new config exists → exit 0, the new file is unchanged, stdout contains `already exists`;
    - (d) no old config → exit 0, stdout contains `Nothing to migrate`;
    - (e) `--dry-run` in case (b) → no file written, stdout contains `Would copy`.
  - `test-bundle-ids.sh`: `grep -rn 'local\.nachtlicht' Sources scripts Resources` finds matches only in `scripts/migrate-config.sh`, `scripts/pkg/` and `scripts/tests/`. `LICENSE` starts with `MIT License` and contains `Copyright (c) 2026 Robert von Massow`.
- [ ] **Step 2: Run** `bash scripts/tests/run.sh`. Expected: both tests FAIL (the script does not exist; the old IDs are still in place).
- [ ] **Step 3: Implement.**
  - Change the IDs and logger subsystems.
  - `LICENSE`: standard MIT text with the exact copyright line.
  - `migrate-config.sh` copies with `cp -p` and never overwrites. It requires the new container's `Data` directory: the system creates the container on first launch, and a hand-made one would lack the container metadata. On a copy error it prints the error and a hint that Terminal may need permission to access other apps' data (System Settings > Privacy & Security), then exits 1.
- [ ] **Step 4: Run** `bash scripts/tests/run.sh && swift build 2>&1 | grep -c warning: ; swift test`. Expected: all PASS, 0 warnings, tests green.
- [ ] **Step 5: Commit** `feat: io.github.skomp bundle IDs, MIT licence, config migration script`.

### Task 2: Release-grade build script, private-API check and the CI gate

**Files:**
- Modify: `scripts/build-app.sh`, `Resources/Info.plist.template` (`@BUILD@` for `CFBundleVersion`)
- Create: `scripts/check-private-api.sh`, `scripts/ci-check.sh`, `scripts/tests/test-build-app.sh`

**Interfaces:**
- Consumes: Task 1's `scripts/tests/lib.sh` and `run.sh`.
- Produces:
  - `scripts/build-app.sh --version <x.y.z>`:
    - with it, `CFBundleShortVersionString` is `<x.y.z>`; without it, today's `git describe --tags --always`;
    - `CFBundleVersion` is always `git rev-list --count HEAD` (`1` outside git);
    - a `--sign` identity other than `-` adds `--options runtime --timestamp`;
    - an invalid `--version` exits 2.
  - `scripts/check-private-api.sh <app>`:
    - exits 0 and prints `OK: no private API strings in <exe>`, or exits 1 naming each found string;
    - checks `strings` on `Contents/MacOS/<CFBundleExecutable>` for `DisplayServices` and `IOHIDEventSystemClient`.
  - `scripts/ci-check.sh` runs, in order:
    1. `swift --version`;
    2. `swift build -Xswiftc -warnings-as-errors`;
    3. `swift test`;
    4. `bash scripts/tests/run.sh`;
    5. `build-app.sh --flavour standard`, then `--flavour extended` (ad-hoc);
    6. `check-private-api.sh "build/Nachtlicht.app"`.

    It exits non-zero at the first failure. Both workflows call it.

- [ ] **Step 1: Write failing tests** in `test-build-app.sh`. Skip it with `PASS (skipped)` unless `NACHTLICHT_SLOW_TESTS=1`; `ci-check.sh` sets that variable.
  - `build-app.sh --flavour standard --version 1.2.3` → `/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString'` = `1.2.3`, `CFBundleVersion` = `$(git rev-list --count HEAD)`, `CFBundleIdentifier` = `io.github.skomp.nachtlicht`;
  - `--version 1.2` → exit 2;
  - `codesign -d --entitlements - --xml build/Nachtlicht.app` contains `com.apple.security.app-sandbox`;
  - `check-private-api.sh build/Nachtlicht.app` → exit 0;
  - after `--flavour extended`, `check-private-api.sh "build/Nachtlicht Extended.app"` → exit 1, with output containing `DisplayServices`. This proves the check can fail.
- [ ] **Step 2: Run** `NACHTLICHT_SLOW_TESTS=1 bash scripts/tests/test-build-app.sh`. Expected: FAIL (`--version` is unknown).
- [ ] **Step 3: Implement** as specified in Interfaces. Add a comment in `build-app.sh` noting that the hardened-runtime path is first exercised by the owner's signed release (checklist, Task 11).
- [ ] **Step 4: Run** `bash scripts/ci-check.sh`. Expected: it ends with `OK: no private API strings in …/Nachtlicht`, exit 0, and no `warning:` lines.
- [ ] **Step 5: Commit** `feat: release versioning, hardened runtime signing, private-API check, ci-check gate`.

### Task 3: Installer package and notarization scripts

**Files:**
- Create: `scripts/build-pkg.sh`, `scripts/notarize.sh`, `scripts/pkg/preinstall`, `scripts/pkg/resources/welcome.html`, `scripts/pkg/resources/conclusion.html`
- Create: `scripts/tests/test-preinstall.sh`, `scripts/tests/test-build-pkg.sh`, `scripts/tests/test-notarize.sh`

**Interfaces:**
- Consumes: Task 2's `build-app.sh --version`.
- Produces:
  - `scripts/build-pkg.sh <app> <version> [--sign <installer identity>] [--out <dir>]`:
    - writes `<out>/Nachtlicht-Extended-<version>.pkg` (default `build/`) and prints its path on the last line of stdout;
    - unsigned without `--sign`.
  - `scripts/notarize.sh <pkg>`:
    - reads `NOTARY_KEY_PATH`, `NOTARY_KEY_ID` and `NOTARY_ISSUER_ID` from the environment;
    - if any is missing, exits 2 naming each missing one, before calling `xcrun`.
- Package details (decided here):
  - Component package via `pkgbuild --analyze` → set `BundleIsRelocatable` to false (PlistBuddy) → `pkgbuild --root <staging dir holding only the .app> --component-plist … --install-location /Applications --scripts scripts/pkg --identifier io.github.skomp.nachtlicht.extended.pkg --version <version>`.
  - Then `productbuild --distribution <generated Distribution.xml> --resources scripts/pkg/resources --package-path <dir>`. The distribution has:
    - `<title>Nachtlicht Extended</title>`, `<welcome file="welcome.html"/>`, `<license file="LICENSE"/>` (copy `LICENSE` into a temporary resources dir), `<conclusion file="conclusion.html"/>`;
    - `<options customize="never" require-scripts="false" hostArchitectures="arm64"/>`, `<domains enable_localSystem="true"/>`, `<allowed-os-versions><os-version min="26.0"/></allowed-os-versions>`.
  - With `--sign`, pass `--sign "<identity>" --timestamp` to `productbuild`.
- `preinstall` behaviour (Ruling P3):
  1. If `pgrep -x NachtlichtExtended` finds nothing, exit 0.
  2. Otherwise `pkill -TERM -x NachtlichtExtended`, then poll every 0.5 s for up to 10 s.
  3. Still running → print `Nachtlicht Extended is still running. Quit it and run the installer again.` to stderr and exit 1.
  4. With `NACHTLICHT_PREINSTALL_DRY_RUN=1` it only prints `would stop: NachtlichtExtended (pids …)` or `nothing running`, and exits 0. The name to match can be overridden by `NACHTLICHT_PREINSTALL_PROCESS`, for tests only.
- Welcome copy:
  - one short paragraph: what Nachtlicht Extended does;
  - that it uses private macOS interfaces for the light sensor and the backlight;
  - that it installs into Applications and quits a running copy first.
- Conclusion copy: open Nachtlicht Extended from Applications; it lives in the menu bar; the emergency reset is ⌃⌥⌘0.

- [ ] **Step 1: Write failing tests.**
  - `test-preinstall.sh`:
    - dry run with `NACHTLICHT_PREINSTALL_PROCESS=nachtlicht-test-$$` → exit 0, `nothing running`;
    - start `sleep 300` copied to a temp path named `nachtlicht-test-$$`, then run **without** dry run with that process name → exit 0 within 11 s, and the process is gone;
    - a copy that ignores TERM (`bash -c 'trap "" TERM; exec -a … sleep 300'`, or a copied bash running `trap '' TERM; while :; do sleep 1; done` under the test name) → exit 1 with the message, after about 10 s; then kill it with `-9` in cleanup;
    - `grep -q 'NachtlichtExtended' scripts/pkg/preinstall`.
  - `test-build-pkg.sh` (slow-gated as in Task 2) builds Extended with `--version 0.0.1` and then the pkg. Checks:
    - `pkgutil --expand` the result;
    - the inner `PackageInfo` has `install-location="/Applications"` and `relocatable` false (no `<relocate>` element, or `BundleIsRelocatable` false in the bom/info as `pkgutil` shows it; assert on what `pkgutil --expand` actually yields and record that in the report);
    - `Distribution` contains `hostArchitectures="arm64"` and `os-version min="26.0"`;
    - `Scripts` contains an executable `preinstall`;
    - the payload (`pkgutil --payload-files`) lists `./Nachtlicht Extended.app/Contents/MacOS/NachtlichtExtended`.
  - `test-notarize.sh`: with the three variables unset → exit 2 and stderr names all three; with a missing pkg path → exit 2.
- [ ] **Step 2: Run** `NACHTLICHT_SLOW_TESTS=1 bash scripts/tests/run.sh`. Expected: the three new tests FAIL.
- [ ] **Step 3: Implement `notarize.sh`.**
  - Run `xcrun notarytool submit "$pkg" --key "$NOTARY_KEY_PATH" --key-id … --issuer … --wait --output-format json`.
  - Parse `status` with `plutil -extract status raw -` (the JSON is plist-compatible).
  - If the status is not `Accepted`, print `notarytool log <id>` output and exit 1.
  - Then `xcrun stapler staple "$pkg"`, then `spctl --assess --type install -vv "$pkg"`, which must print `accepted`.
- [ ] **Step 4: Run** `bash scripts/ci-check.sh`. Expected: PASS. (`ci-check` runs `run.sh` with slow tests on, so the pkg test runs too.) Do not run `notarize.sh` with real credentials. Never run `installer`.
- [ ] **Step 5: Commit** `feat: Extended installer package with preinstall quit, notarization script`.

### Task 4: CI and release workflows, runner guide

**Files:**
- Create: `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `docs/ci.md`, `scripts/tests/test-workflows.sh` (it runs `ruby scripts/tests/check_workflows.rb`), `scripts/tests/check_workflows.rb`

**Interfaces:**
- Consumes: `scripts/ci-check.sh`, `build-app.sh --sign --version`, `check-private-api.sh`, `build-pkg.sh`, `notarize.sh`.
- Decisions:
  - `runs-on: ${{ fromJSON(inputs.runner) }}`; the `runner` input is a string defaulting to `["self-hosted","macOS","ARM64"]` (for hosted runners, `"macos-latest"`). Add a comment above `on:` showing the `push`/`pull_request` lines to add once the repository is public.
  - `actions/checkout` with `fetch-depth: 0`, `fetch-tags: true`. Release checks out `refs/tags/${{ inputs.tag }}`.
  - Pin third-party actions to a full commit SHA, with the version in a trailing comment. Resolve each with `gh api repos/<owner>/<repo>/commits/<tag> --jq .sha` (read-only). Use only `actions/checkout` and `actions/upload-artifact`. Publish the release with the `gh` CLI (`GH_TOKEN: ${{ github.token }}`).
  - `concurrency: { group: <workflow>-${{ github.ref }}, cancel-in-progress: false }`.
- Release job, steps in this order:
  1. **Check secrets.** Fail listing every empty one of the 7 names, before checkout. Pass the secrets as `env` and test them with `[ -n "${X:-}" ]`; never print them.
  2. **Check tag.** `inputs.tag` matches `^v[0-9]+\.[0-9]+\.[0-9]+$` and `git rev-parse -q --verify "refs/tags/$TAG"` succeeds after checkout; `VERSION=${TAG#v}` goes to `$GITHUB_ENV`.
  3. Run `bash scripts/ci-check.sh`.
  4. **Keychain.**
     - Save the current search list (`security list-keychains -d user`) to `$RUNNER_TEMP/keychains.before`.
     - Create `$RUNNER_TEMP/nachtlicht-signing.keychain-db` with a random password from `uuidgen`, then `set-keychain-settings -lut 3600` and unlock it.
     - Decode `DEVELOPER_ID_CERT_P12` (`base64 --decode`) to `$RUNNER_TEMP/cert.p12`, import it with `-P` and `-T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/productsign`, then `set-key-partition-list -S apple-tool:,apple: -s`.
     - Prepend the new keychain to the search list. Delete `cert.p12` at once.
  5. Build both flavours with `--sign "$DEVELOPER_ID_IDENTITY" --version "$VERSION"`, then `codesign --verify --strict --deep --verbose=2` on both, and `check-private-api.sh` on the standard app.
  6. **Notarize.** Decode `NOTARY_KEY_P8` to `$RUNNER_TEMP/notary.p8`, then `build-pkg.sh "build/Nachtlicht Extended.app" "$VERSION" --sign "$DEVELOPER_ID_INSTALLER_IDENTITY" --out "$RUNNER_TEMP/dist"`, then `NOTARY_KEY_PATH=… notarize.sh <pkg>`.
  7. **Checksum.** `(cd "$RUNNER_TEMP/dist" && shasum -a 256 Nachtlicht-Extended-$VERSION.pkg > Nachtlicht-Extended-$VERSION.pkg.sha256)`.
  8. **Draft release.** `gh release create "$TAG" --draft --verify-tag --title "Nachtlicht Extended $VERSION" --notes "<short notes pointing to the README install section>" <pkg> <sha256>`.
  9. **Standard app artifact.** `ditto -c -k --keepParent build/Nachtlicht.app "$RUNNER_TEMP/Nachtlicht-$VERSION-standard.zip"`, uploaded with `actions/upload-artifact` (`retention-days: 7`).
  10. **Cleanup.** `if: always()`: restore the saved search list, delete the temporary keychain, `rm -f` the `.p12` and `.p8` files.
- `docs/ci.md` covers spec §6.4 completely:
  - registering the runner (labels, Xcode with Swift 6.2+ and the macOS 26 SDK via `sudo xcode-select -s`, `gh` installed, `./svc.sh install`, a dedicated macOS user);
  - how to export the `.p12` holding both Developer ID certificates and base64 it (`base64 -i cert.p12 | pbcopy`);
  - creating the App Store Connect API key (Developer role is enough for notarization) and each secret, with `gh secret set NAME` as the way to enter them;
  - the release procedure: tag `v1.0.0`, push the tag, run *Release* with the tag, check the draft, publish;
  - **remove the self-hosted runner before the repository goes public**;
  - switching `runner` to `macos-latest` once public.

- [ ] **Step 1: Write the failing test.** `check_workflows.rb` (Psych; read `doc[true] || doc["on"]`) asserts, for every file in `.github/workflows/`:
  - the trigger keys are exactly `["workflow_dispatch"]`;
  - the `runner` input default is `["self-hosted","macOS","ARM64"]`;
  - `timeout-minutes` is set;
  - every `uses:` is pinned to a 40-hex SHA.

  For `release.yml` it also asserts:
  - the first step's `run` mentions all 7 secret names;
  - a step whose name contains `Check tag` comes before any step that runs `build-app.sh`;
  - the cleanup step has `if: always()` and runs `security delete-keychain`;
  - no step's `run` contains `echo` followed by `${{ secrets.`;
  - `permissions` is `{contents: write}`.

  For `ci.yml`, `permissions` is `{contents: read}`.
- [ ] **Step 2: Run** `bash scripts/tests/test-workflows.sh`. Expected: FAIL (no workflows).
- [ ] **Step 3: Write both workflows and `docs/ci.md`** as decided above.
- [ ] **Step 4: Run** `bash scripts/tests/test-workflows.sh` (PASS). If `actionlint` is ever installed, also run it; do not install it. Do not run any workflow.
- [ ] **Step 5: Commit** `ci: manual-trigger CI and release workflows, runner and release guide`.

### Task 5: Pause ambient polling while asleep or disabled (follow-up 5)

**Files:**
- Modify: `Sources/NachtlichtUI/ExtendedControllers.swift` (`updateAmbientTimer`), `Sources/NachtlichtUI/AppModel.swift` (`handle(_:)`, a new stored flag)
- Test: `Tests/NachtlichtUITests/ExtendedControllerTests.swift`

**Interfaces:**
- Produces: `@ObservationIgnored var displaysAsleep = false` on `AppModel`.
  - `handle(.sleep)` sets it to true; `handle(.wake)` and `handle(.sessionActive)` set it to false.
  - `updateAmbientTimer()` is called after each change.
  - The ambient timer runs exactly while `started && ambient != nil && config.ambient.enabled && !displaysAsleep && !state.isDisabled(at: clock())`.
  - Unlike `backlightAsleep`, this flag is independent of the backlight provider.

- [ ] **Step 1: Write failing tests**, using the existing `rig` and the fake scheduler's live-timer view; mirror `ambientTimerOnlyWhileEnabled`:
  - `ambientPausesWhileAsleep`: `$0.ambient.enabled = true`; `handle(.sleep)` → no ambient timer, and advancing the scheduler reads the sensor 0 more times; `handle(.wake)` → timer armed again and the next tick reads it.
  - `ambientPausesWhileDisabled`: `send(.disable(.indefinitely))` → timer cancelled; `send(.enable)` → armed.
  - `ambientResumesWhenTimedDisableExpires` (Review Focus 5): `send(.disable(.minutes(15)))`, then advance the clock past expiry and fire the evaluation timer → the ambient timer is armed again.
  - `ambientPausesWithoutBacklight`: the rig has ambient but no backlight; `.sleep` still pauses.
- [ ] **Step 2: Run** `swift test --filter ExtendedControllerTests`. Expected: the 4 new tests FAIL.
- [ ] **Step 3: Implement** as in Interfaces.
- [ ] **Step 4: Run** `swift test`. Expected: all PASS.
- [ ] **Step 5: Commit** `fix: ambient polling pauses while displays sleep or the app is disabled`.

### Task 6: An unreadable display no longer restores every display on reload (follow-up 1)

**Files:**
- Modify: `Sources/NachtlichtPlatform/GammaTableOutput.swift`
- Test: `Tests/NachtlichtUITests/GammaBaseReadTests.swift`

**Interfaces:**
- Produces, as `nonisolated static` functions on `GammaTableOutput` (pure and internal):
  - `idsNeedingBaseRead(online: [CGDirectDisplayID], cached: Set<CGDirectDisplayID>, failed: Set<CGDirectDisplayID>) -> [CGDirectDisplayID]`: online IDs in order, neither cached nor failed;
  - `nextFailed(previous: Set<CGDirectDisplayID>, online: [CGDirectDisplayID], readFailed: Set<CGDirectDisplayID>) -> Set<CGDirectDisplayID>`: `(previous ∩ online) ∪ readFailed`.
- `loadDisplays()` keeps a `failedReads` set and uses both functions. `CGDisplayRestoreColorSyncSettings()` runs only when `idsNeedingBaseRead` is non-empty (Ruling P6). Update the type's doc comment ("Unusable displays are skipped and retried next time") to say they are retried after they reconnect.

- [ ] **Step 1: Write failing tests:**
  - `failedDisplayIsNotReReadWhileOnline`: `idsNeedingBaseRead(online: [1, 2], cached: [1], failed: [2]) == []`;
  - `newDisplayIsRead`: `idsNeedingBaseRead(online: [1, 3], cached: [1], failed: [2]) == [3]`;
  - `failureForgottenWhenOffline`: `nextFailed(previous: [2], online: [1], readFailed: []) == []`;
  - `failureKeptWhileOnline`: `nextFailed(previous: [2], online: [1, 2], readFailed: []) == [2]`;
  - `newFailureAdded`: `nextFailed(previous: [], online: [1, 4], readFailed: [4]) == [4]`;
  - `reconnectedDisplayIsReadAgain`: chain both functions over the online lists `[1, 2]` → `[1]` → `[1, 2]`, with 2 failing the first time → read candidates are `[2]`, `[]`, `[2]`.
- [ ] **Step 2: Run** `swift test --filter GammaBaseReadTests`. Expected: FAIL (not defined).
- [ ] **Step 3: Implement** as in Interfaces. Change no other behaviour of `GammaTableOutput`.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** `fix: a display whose gamma cannot be read no longer resets every display on reload`.

### Task 7: Flicker reduction only on Macs with a built-in panel (follow-up 4)

**Files:**
- Create: `Sources/NachtlichtExtended/BuiltInPanel.swift`
- Modify: `Sources/NachtlichtExtendedApp/App.swift`
- Test: create `Tests/NachtlichtExtendedTests/BuiltInPanelTests.swift` and add the test target `NachtlichtExtendedTests` (dependency `NachtlichtExtended`) to `Package.swift`

**Interfaces:**
- Produces:
  - `public func builtInPanelPresent(framebuffers: [[String: Any]]) -> Bool`: true if some dictionary lacks the key `external` or has it as `false` (`Bool` or `NSNumber`). An empty list gives false.
  - `public func hasBuiltInPanel() -> Bool`: enumerates `IOServiceMatching("IOMobileFramebuffer")` with `IOServiceGetMatchingServices`, reads the `external` property of each with `IORegistryEntryCreateCFProperty`, then calls `builtInPanelPresent`. It works with the lid closed, because the framebuffer service stays registered.
  - `App.swift` passes `backlight: hasBuiltInPanel() ? DisplayServicesBacklight() : nil`. With no backlight, `hasBacklight` is false, so the flicker section and the pin disappear.
- Ruling P1 applies (not `hw.model`).

- [ ] **Step 1: Write failing tests:**
  - `[["IONameMatched": "disp0,t8142"], ["external": true]]` → true;
  - `[["external": true], ["external": NSNumber(value: true)]]` → false;
  - `[]` → false;
  - `[["external": false]]` → true.
- [ ] **Step 2: Run** `swift test --filter BuiltInPanelTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Do not call `hasBuiltInPanel()` from tests; the reviewer reads the IOKit code instead.
- [ ] **Step 4: Run** `swift test && bash scripts/ci-check.sh`. Expected: PASS. The private-API check still passes, because the standard target does not link `NachtlichtExtended`.
- [ ] **Step 5: Commit** `feat: hide flicker reduction on Macs without a built-in panel`.

### Task 8: Recovery tests and the recovery notice

**Files:**
- Modify: `Tests/NachtlichtCoreTests/ConfigStoreTests.swift`, `Sources/NachtlichtUI/AppModel.swift`, `Sources/NachtlichtUI/PopoverView.swift`
- Test: `Tests/NachtlichtUITests/AppModelTests.swift`, `Tests/NachtlichtUITests/ExtendedControllerTests.swift`

**Interfaces:**
- Produces:
  - `public private(set) var configRecovered: Bool` on `AppModel`: set from `loaded.recovered` in `init`;
  - `public func dismissRecoveryNotice()`, which sets it to false.
- The popover shows the notice at the top while the flag is true:
  - text: `Your settings could not be read, so Nachtlicht started with defaults. The old file was kept as config.json.corrupt.` (in caption style);
  - a `Dismiss` button labelled `Dismiss settings notice` for VoiceOver.

- [ ] **Step 1: Write failing or new tests:**
  - ConfigStore. For each case, expect `.defaults`, `recovered == true`, and the original bytes untouched:
    - `truncatedFileRecovered`: write the first half of a saved default config; also expect `config.json.corrupt` to equal the truncated bytes;
    - `wrongTypesRecovered`: `{"schemaVersion":3,"manual":{"kelvin":"warm","deepRed":0,"brightness":1}}`; also expect `config.json.corrupt` to be written;
    - `unreadableFileRecovered`: chmod `000`, skipped when `getuid() == 0`; restore the mode in a `defer`; also check the permissions are unchanged and that **no** `config.json.corrupt` was written (Ruling P4).
  - AppModel:
    - `recoveredConfigRaisesNotice`: a corrupt file gives `configRecovered == true`; after `dismissRecoveryNotice()` it is false;
    - `cleanConfigHasNoNotice`.
  - Audit the existing tests for Shift at launch (`AppModelTests` around the `startDisabled: true` cases, `ExtendedControllerTests` near line 891) and for a leftover backlight level. Add whichever of these is missing:
    - `leftoverLevelRestoredAtLaunchWithFlickerOff`: `restoreLevel = 0.62`, flicker off, backlight present → one `setLevel(0.62)` at start, then `restoreLevel == nil` saved;
    - `leftoverLevelWithFlickerOnPinsFromUserLevel`: flicker on → the saved user level stays 0.62 and the pin fades to `backlightLevel`.

    List in the report which of these already existed (by test name).
- [ ] **Step 2: Run** `swift test`. Expected: the new AppModel tests FAIL; the ConfigStore tests may pass at once (they cover behaviour that already exists, so record that).
- [ ] **Step 3: Implement** the flag, the dismiss call and the popover notice.
- [ ] **Step 4: Run** `swift test`. Expected: PASS, 0 warnings.
- [ ] **Step 5: Commit** `feat: recovery notice after an unreadable config; recovery tests`.

### Task 9: Accessibility audit and fixes

**Files:**
- Modify, as the audit finds: `Sources/NachtlichtUI/PopoverView.swift`, `Sources/NachtlichtUI/Settings/*.swift`, `Sources/NachtlichtUI/ShortcutRecorder.swift`, `Sources/NachtlichtUI/NachtlichtScene.swift`
- Create: `docs/accessibility.md`
- Test: `Tests/NachtlichtUITests/AccessibilityTextTests.swift` for any value-formatting helpers you extract

**Interfaces:**
- Produces: `docs/accessibility.md`, with one table per view: control, label, value spoken, keyboard reachable (yes/no), fix commit. Rules checked (spec §6.7):
  - every control has a label;
  - sliders speak a value with a unit: `<n> kelvin`, `<n> percent` or `<n> lux`;
  - the focus order follows the visual order;
  - every action works from the keyboard (Tab, Space, arrow keys on sliders; the shortcut recorder can be started and cancelled with the keyboard);
  - nothing is shown by colour alone (status, conflicts and failed shortcuts carry text).
- Value strings for VoiceOver come from small pure helpers in `NachtlichtUI` (e.g. `func spokenKelvin(_ k: Double) -> String` returns `"3400 kelvin"`), so they can be tested. Reuse existing helpers where they exist.

- [ ] **Step 1: Audit.** Read every view and fill in the table. Do not launch the app.
- [ ] **Step 2: Write failing tests** for each new helper, with exact strings (e.g. `spokenKelvin(3399.6) == "3400 kelvin"`, `spokenPercent(0.374) == "37 percent"`).
- [ ] **Step 3: Implement** the fixes: labels, values, `.accessibilityElement(children:)` grouping where text and control belong together, and a text cue wherever only colour carries meaning.
- [ ] **Step 4: Run** `swift test` and `swift build`. Expected: PASS, 0 warnings.
- [ ] **Step 5: Commit** `fix: accessibility labels and values across popover and settings; audit notes`.

### Task 10: Performance measurement script

**Files:**
- Create: `scripts/measure.sh`, `docs/performance.md`, `scripts/tests/test-measure.sh`

**Interfaces:**
- Produces: `scripts/measure.sh [--seconds N] [--process NAME] [--label TEXT]`. Defaults: 120 s; process `Nachtlicht`, or `NachtlichtExtended` with `--extended`.
  - It finds the pid with `pgrep -x`; with no such process it exits 1 with `Start the app first`.
  - It samples with `top -l <N+1> -s 1 -pid <pid> -stats pid,cpu,mem,idlew` and drops the first sample, because `top`'s first CPU value is meaningless.
  - It prints a Markdown table row: `| <label> | <mean CPU %> | <max CPU %> | <wake-ups/s> | <max RSS MB> | PASS/FAIL |`, where PASS means CPU < 0.5, wake-ups < 1 and RSS < 100.
  - When run as root (`id -u` = 0), wake-ups come from `powermetrics --samplers tasks --show-process-energy -i 1000 -n N` for the pid, and the row is marked `(powermetrics)`. Otherwise they come from `top`'s `idlew` divided by the interval.
  - The parsing lives in a function `summarise_samples` that reads `cpu mem idlew` lines on stdin, so it can be tested.
- `docs/performance.md` holds:
  - the pass marks;
  - how to run it, with a stable state for each row: standard idle; Extended idle; Extended with ambient on; Extended pinned, with auto-brightness off;
  - an empty results table for the owner to fill in;
  - a note that the numbers are recorded, not enforced.

- [ ] **Step 1: Write the failing test.** `test-measure.sh` sources `measure.sh` with `MEASURE_LIB_ONLY=1` (the script then defines its functions and returns), feeds canned samples and asserts exact rows:
  - `0.0 12M 0` ×3 → mean 0.00, max 0.00, wake-ups 0.0, RSS 12, `PASS`;
  - `0.4 98M 0` / `0.8 101M 3` → mean 0.60, `FAIL`.

  The `mem` units `K`, `M` and `G` are all converted. A missing process gives exit 1.
- [ ] **Step 2: Run** `bash scripts/tests/test-measure.sh`. Expected: FAIL.
- [ ] **Step 3: Implement.** Do not run the script against a live app.
- [ ] **Step 4: Run** `bash scripts/tests/run.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `feat: performance measurement script and results page`.

### Task 11: Documentation and the M4 manual checklist

**Files:**
- Modify: `README.md`, `docs/decisions/0004-ambient-and-flicker.md`, `docs/decisions/0003-displays-overlay-exceptions-shortcuts.md`, `docs/manual-verification.md`

**Interfaces:**
- Consumes: the names, paths and behaviours from Tasks 1–10.
- README:
  - **Install** comes first, before "Build and install": download `Nachtlicht-Extended-<version>.pkg` from GitHub Releases; optionally `shasum -a 256 -c Nachtlicht-Extended-<version>.pkg.sha256`; open it and follow the steps; first launch from Applications; what Extended does and that it uses private macOS interfaces measured on a MacBook Air M5; support is Apple Silicon, macOS 26 or later. The standard build is source-only for now.
  - **Uninstall**: quit; delete `/Applications/Nachtlicht Extended.app`; delete `~/Library/Application Support/Nachtlicht/` (standard: `~/Library/Containers/io.github.skomp.nachtlicht/`); `pkgutil --forget io.github.skomp.nachtlicht.extended.pkg`.
  - **Recovering a dark screen**: ⌃⌥⌘0; hold Shift while launching; delete or rename `config.json`; force quit restores the display.
  - Update the config paths to the new bundle ID. Mention `scripts/migrate-config.sh` for owners of earlier test builds.
  - **Licence**: `MIT — see LICENSE`.
  - **Known limitations**: replace the ad-hoc line, add the overlay tint gap (Ruling P7), and fix the drift wording (next item).
- Drift wording (follow-up 3), in the README flicker section and ADR 0004 (§"Key or drift" consequences and limitations):
  - During a slow auto-brightness drift the settle window closes about every 0.5 s, because each notification moves the level by less than the 0.002 tolerance. So the level is put back repeatedly *while* the drift goes on, not only once it settles.
  - What stays visible is the up-to-0.5 s step between re-pins.
  - Remove "only once it settles" / "only after it settles" wherever it appears.
- ADR 0003 known gap (Ruling P7): say it stays, why, and that the emergency reset clears it.
- `docs/manual-verification.md`: a new `## M4: hardening and distribution` section, items from 64 on, each in the existing **N. Title.** / Expected / Result format:
  - `migrate-config.sh` on the owner's Mac (back up first);
  - a performance run per row of `docs/performance.md`;
  - force quit and `kill -9` leave a usable screen;
  - relaunch after a corrupted config shows the notice, and Dismiss hides it;
  - VoiceOver walks through the popover and each settings tab, reads every control with a value, and everything works from the keyboard;
  - M1/M2 compatibility for standard and Extended: tint, schedule, emergency reset, sensor and backlight on a laptop; the flicker section hidden on a desktop; the flicker section present in clamshell mode;
  - the first signed release: the CI workflow on the self-hosted runner passes; the release workflow produces a draft with the `.pkg` and `.sha256`; on a second Mac the `.pkg` opens without a warning and installs into `/Applications`; installing over a running, pinned copy restores the backlight and replaces the app; flicker and ambient still work under the hardened runtime (confirms the `dlopen` assumption); `spctl --assess --type execute -vv "/Applications/Nachtlicht Extended.app"` says `accepted` and `Notarized Developer ID`;
  - the runner is removed before the repository goes public.

- [ ] **Step 1: Write the docs.**
- [ ] **Step 2: Verify.**
  - `grep -n "only once it settles\|only after it settles\|local\.nachtlicht\|temporary" README.md docs/decisions/0004-ambient-and-flicker.md` finds nothing stale. A remaining `local.nachtlicht` is allowed only where it names the old path for migration.
  - Every script and path the docs name exists (`ls` each).
- [ ] **Step 3: Commit** `docs: install, uninstall, recovery, licence, M4 checklist; drift and overlay notes`.
