# MagSafe LED per profile + keyboard link Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Extended installer can install a root helper that turns the MagSafe LED off; with it, each profile, the popover and "Save to <phase>" control the LED. Both builds get a "Keyboard Light Settings…" row.

**Architecture:** The decision (should the LED be off now?) is a pure function of `AppState` in `NachtlichtCore`, unit-tested. A new executable target, the helper, runs as a root launch daemon, writes the SMC key and owns re-applying after power changes. The Extended app talks to it over XPC through a small client injected like the existing Extended providers; the standard app has no client, so no MagSafe UI. The pkg installs the helper as an optional component.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing, IOKit (AppleSMC, IOPowerSources), NSXPC, pkgbuild/productbuild.

**Spec:** `docs/superpowers/specs/2026-12-07-other-lights-design.md` (read fully). Measurements: `docs/spikes/2026-12-07-magsafe-led.md`, SMC code `docs/spikes/2026-12-07-magsafe-led/smcled.c`.

## Global Constraints

- `bash scripts/ci-check.sh` exits 0 after every task; warnings are errors.
- Copy, verbatim: "Turn off MagSafe LED", "charging continues", "MagSafe LED", "Other lights", "Keyboard Light Settings…", installer choice title "MagSafe LED control".
- Keyboard: Nachtlicht never calls any keyboard API. The row only opens `x-apple.systempreferences:com.apple.Keyboard-Settings.extension` (owner-confirmed page).
- Without the helper (standard build, or Extended installed without the option, or helper not answering): no MagSafe text or control anywhere in the UI.
- Never write SMC values other than `0x01` (off) and `0x00` (system) to `ACLC`.
- The helper never leaves the LED off once no connected app wants it off.

## Already measured — do not re-derive

| Fact | Where |
|---|---|
| `ACLC`, 1 byte (`ui8`): `01` off, `00` system; macOS writes `03` green / `04` amber; off works while charging; writing needs root; a replug resets to system. | spike doc |
| SMC call shape: `IOConnectCallStructMethod(conn, 2, …)` with the `SMCParam` struct, `data8 = 9` key info, read 5, write 6. | `smcled.c` (59 lines, works) |
| Override, save and "keepable" logic: `editAdjustment`, `saveCurrent(to:)`, `keepableAdjustment(at:calendar:)`, `nowProfile`, `status(at:calendar:)`, `clearAllOverrides()`. | `Sources/NachtlichtCore/AppState.swift` |
| Save condition: `offersSaveToPhase(status:keepable:phase:)`. | `Sources/NachtlichtUI/StatusText.swift` |
| Extended providers are injected via `AppModel.makeLive(ambient:backlight:)` from `Sources/NachtlichtExtendedApp/App.swift`; Extended side effects run from `updateExtendedControllers(now:)` after every apply, `prepareForExit()` on quit. | `AppModel.swift`, `ExtendedControllers.swift` |
| pkg: `scripts/build-pkg.sh` (flavour from bundle id, one `component.pkg`, `Distribution.xml` with `customize="never"`), `scripts/pkg/{pre,post}install`, tests `scripts/tests/test-build-pkg.sh`. | |
| System Settings › Keyboard URL above opens the page with "Keyboard brightness" (owner confirmed). | |
| Baseline at the dispatch commit: `swift test` 226 + 4 + 191 = 421. | |

## Review Focus

1. **Sync displays off with a per-display override:** toggling the LED in the popover still makes the status `.override`, Resume clears the LED override too, and Save copies the LED with the selected display's look.
2. **Fade into Night / out of Night:** LED off from the **start** of the fade into a profile that turns it off; back to system only at the **end** of a fade into one that does not.
3. **Disabled / quit / crash:** Nachtlicht off → system. App quit → system (explicit call in `prepareForExit`). App killed → the helper sees the connection invalidated and returns to system.
4. **Upgrade:** a schema-3 config without the new keys reads Night = off, others = system, Manual = system, no LED override; nothing else in it changes.
5. **Replug and full charge** (helper, not unit-testable): after each power-source notification, re-apply now, +1 s, +5 s; only while some connection wants off.

---

### Task 1: Core: the LED decision

**Files:** `Sources/NachtlichtCore/{ScheduleConfig,Config,AppState}.swift`, migration if needed; tests in `Tests/NachtlichtCoreTests/MagSafeLEDTests.swift` (new).

**Produces:**
- `ProfileSettings.magSafeLEDOff: Bool`; decoding a schedule without it gives `true` for `.night`, `false` otherwise (the profile's kind is known in `ScheduleConfig`'s decoder, not in `ProfileSettings`'s).
- Manual-mode value `NachtlichtConfig.manualMagSafeLEDOff: Bool` (default `false`).
- An LED value on the override that is the status (storage is your call; Review Focus 1 must hold with sync on and off).
- `AppEvent.setMagSafeLEDOff(Bool)`: Automatic → creates/edits the override exactly as a slider move does (same expiry rule, keeps the current screen look); Manual → sets `manualMagSafeLEDOff`.
- `saveCurrentToProfile` also copies the LED value into the phase.
- `AppState.magSafeLEDOff(at: Date, calendar: Calendar) -> Bool` — the wanted state: disabled → false; Manual → manual value; override → its value; else the schedule per Review Focus 2.
- `AppState.keepableMagSafeLEDOff(at:calendar:) -> Bool?` (nil when nothing keepable), mirroring `keepableAdjustment`.

- [ ] Step 1: failing tests: defaults on decode (Review Focus 4, with a real schema-3 JSON fixture), each branch of `magSafeLEDOff(at:)`, fade start/end (Review Focus 2), override + Resume with sync on and off (Review Focus 1), Save copies it, Manual mode.
- [ ] Step 2: they fail; implement; `swift test` passes.
- [ ] Step 3: commit `feat: MagSafe LED state per profile, override and manual`.

### Task 2: The helper

**Files:** new executable target `NachtlichtLEDHelper` (Package.swift) and, for the SMC calls, a small C target ported from `smcled.c` or Swift IOKit (your call); a shared protocol file both the helper and the app compile (a tiny shared target is fine).

**Produces:**
- Mach service and bundle id `io.github.skomp.nachtlicht.led-helper`.
- `@objc protocol LEDHelperProtocol { func ping(reply: @escaping (Bool) -> Void); func setLEDOff(_ off: Bool, reply: @escaping (Bool) -> Void) }` (reply = write succeeded or not needed).
- Per connection wanted state; LED off iff any live connection wants off; a connection's invalidation removes it (→ system when none left).
- IOPowerSources notification → re-apply now, +1 s, +5 s while off is wanted.
- Pure aggregation logic (connections → wanted byte) unit-tested in a test target; SMC I/O is not unit-tested (needs root).
- Logging via `os.Logger`, subsystem `io.github.skomp.nachtlicht`, category `LEDHelper`.

- [ ] Step 1: tests for the aggregation; implement; build.
- [ ] Step 2: commit `feat: MagSafe LED helper daemon`.

### Task 3: App side

**Files:** `Sources/NachtlichtUI/` (client protocol + model wiring), `Sources/NachtlichtExtended/` (the XPC client), `Sources/NachtlichtExtendedApp/App.swift`.

**Produces:**
- `protocol MagSafeLEDControl: AnyObject { var isAvailable: Bool { get }; func refreshAvailability(); func setOff(_ off: Bool) }` in UI; the Extended app injects an `NSXPCConnection(machServiceName:options: .privileged)` implementation; the standard app passes nil.
- Availability: ping at launch and whenever the popover or Settings opens; a failed ping makes it unavailable (UI hides).
- After every apply: send `setOff(state.magSafeLEDOff(at:now))` when it changed; on `prepareForExit` send `false`.
- A fake control for tests; tests that the model sends the right values on: profile change, disable, quit.

- [ ] Step 1: tests with the fake; implement; `bash scripts/ci-check.sh`.
- [ ] Step 2: commit `feat: drive the MagSafe LED helper from the app`.

### Task 4: UI

**Files:** `Sources/NachtlichtUI/PopoverView.swift`, `Settings/ScheduleSettingsView.swift`, `StatusText.swift` (+ tests), `PopoverComponents.swift` if needed.

- Settings › Schedule: in each profile tab's card, a switch "Turn off MagSafe LED" with the caption "charging continues" — only when the control is available.
- Popover, section "Other lights" after "Screen" (both builds): a `SwitchRow` "MagSafe LED" (on = lit, i.e. `!magSafeLEDOff`; only when available; dimmed while Nachtlicht is off, like the sliders; sends `.setMagSafeLEDOff`), then a `MenuRow` "Keyboard Light Settings…" with "↗" that opens the System Settings URL.
- `offersSaveToPhase` also returns true when the keepable LED value differs from the phase's (extend its signature; tests).
- Nothing above the Screen sliders changes height (popover spec, owner rule).

- [ ] Step 1: tests for the Save condition; implement; build both apps (`bash scripts/build-app.sh` and `--flavour extended`); do not launch.
- [ ] Step 2: commit `feat: MagSafe LED switches and keyboard settings row`.

### Task 5: Installer

**Files:** `scripts/build-pkg.sh`, `scripts/pkg/` (new helper launchd plist and helper pre/postinstall), `scripts/tests/test-build-pkg.sh`, `.github/workflows/release.yml` only if the build needs it, `README.md`.

- Extended pkg only: a second component pkg installing `/Library/PrivilegedHelperTools/io.github.skomp.nachtlicht.led-helper` (root:wheel, 755) and `/Library/LaunchDaemons/io.github.skomp.nachtlicht.led-helper.plist` (root:wheel, 644, `MachServices`, `RunAtLoad` false). Its scripts: preinstall `launchctl bootout system/<label>` if loaded; postinstall `launchctl bootstrap system <plist>`. Never fail the install over launchctl.
- `Distribution.xml` for Extended: `customize="allow"`, a choice titled "MagSafe LED control" with a one-line description ("Turns the MagSafe LED off at night while charging continues. Installs a small helper that runs as root."), `start_selected="false"`; the app choice stays required. Standard pkg unchanged.
- Tests: the Extended pkg contains both components and the choice defaults off; the standard pkg has no helper.
- README: Install (the option under Customize), Uninstall (bootout, remove both files, `pkgutil --forget io.github.skomp.nachtlicht.extended.led-helper.pkg` or the id you choose).

- [ ] Step 1: implement; `bash scripts/tests/test-build-pkg.sh` and `bash scripts/ci-check.sh` pass.
- [ ] Step 2: build the Extended pkg locally (`docs/ci.md`, ad-hoc); do not install it (needs root; the owner installs).
- [ ] Step 3: commit `feat: optional MagSafe LED helper in the Extended installer`.

### Task 6: Docs

- `README.md` (popover "Other lights", Schedule switch), `docs/accessibility.md` (new controls), spec outcome note. Commit `docs: MagSafe LED and keyboard settings row`.
