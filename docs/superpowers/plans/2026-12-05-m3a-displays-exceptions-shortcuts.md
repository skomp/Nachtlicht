# Nachtlicht M3a — Displays, App Exceptions, Shortcuts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nachtlicht supports several displays with their own settings or one shared setting. It can use an overlay fallback for displays that ignore gamma. It returns to neutral while chosen apps are in front. It offers rebindable global shortcuts for common operations.

**Architecture:**
- Core gains per-display resolution: `AppState.effectiveAdjustment(for:)` and the exception priority, both pure and tested.
- Platform gains:
  - a display registry with stable keys;
  - per-display output routing (gamma or overlay);
  - a frontmost-app observer;
  - a multi-hotkey centre.
- AppModel applies a per-display plan and animates each display.

**Tech Stack:** As M2 (Swift 6.4, SwiftPM, Swift Testing, SwiftUI/AppKit, CoreGraphics, Carbon hotkeys).

**Spec:** `docs/superpowers/specs/2026-12-05-nachtlicht-design.md` §6.2 (priority), §6.3 (displays), §6.6 (popover, tabs, hotkeys, exceptions); brief §5–7. M2 code on `main` (tag `m2`). **M3b** (ambient light, flicker reduction; Extended only) is a separate plan. It needs an owner-attended backlight spike first.

## Global Constraints

- All M1/M2 constraints hold:
  - Core is Foundation-only, and the standard app does not link Extended.
  - The floor is enforced in Core, and brightness means perceived light.
  - No network.
  - No polling while stable. Interpolate in mired.
  - Jumps animate 0.6 s at ≈30 fps. Slider drags and the emergency reset never animate.
- **Priority (spec §6.2), highest first:**
  1. disabled or emergency;
  2. app exception (all displays neutral);
  3. per-display exclusion (that display neutral);
  4. manual override (per display when sync is off, otherwise global);
  5. schedule or manual mode.
  When a higher state ends, the next state animates in.
- **Displays:**
  - The stable key is the `CGDisplayCreateUUIDFromDisplayID` string.
  - Settings persist per key.
  - Profiles and the schedule are global (owner decision: shared schedule).
  - "Sync displays" is on by default.
- **Rendering:**
  - Gamma by default.
  - The overlay is used for a display whose gamma capacity is 0, whose base read fails, or whose user choice is "overlay".
  - The overlay only dims and tints. It never goes fully opaque: alpha ≤ 0.85.
  - The overlay window ignores the mouse, joins all Spaces and full-screen apps, and has `sharingType = .none`.
- **Hotkeys:**
  - Carbon `RegisterEventHotKey`, which is sandbox-safe and needs no Accessibility permission.
  - Rebindable. Registered at launch.
  - The emergency reset is registered before any adjustment, as in M1.
- **HARD RULE (owner runs M2 tonight):**
  - Implementers never launch the app, never use `--install`, and never touch `/Applications`.
  - They never run code that calls gamma APIs, registers hotkeys, opens overlay windows, uses SMAppService or requests location.
  - Verify with `swift build` (0 warnings), `swift test` (fakes only), and `scripts/build-app.sh` for both flavours, without `--install`.

## Already measured — do not re-derive

| Fact | Value |
|---|---|
| Built-in display (owner's M5 Air) | gamma capacity 1024, identity base, gamma works sandboxed |
| Gamma reset by macOS | on display connect/disconnect and wake (reports). M2 re-applies on these events. Base tables are cached per CGDirectDisplayID, including vanished displays (`GammaTableOutput.loadDisplays`) |
| `CGDirectDisplayID` | not stable across reboots or reconnects; the UUID from `CGDisplayCreateUUIDFromDisplayID` is |
| Current config | schemaVersion 2 (`Config.swift`); migration pattern in `ConfigMigration.swift` / `ConfigStore.load` |
| Hotkey | `EmergencyHotKey` registers ⌃⌥⌘0 via a static Carbon handler routed by id (`EmergencyHotKey.swift`) |
| Deep red | a level 0…1; `AppEvent.setDeepRed(Double)` |

## Review Focus

1. **Unplug the external display while sync is off, then re-plug it.** Its own settings come back, keyed by UUID. The built-in display is unaffected, with no tint jump. (Tasks 2, 6)
2. **An exception app is in front when the schedule changes profile.** The display stays neutral. When the app goes to the back, the current profile value fades in, not the old value. (Tasks 2, 6)
3. **A display without gamma support.** The overlay is chosen, there is no crash or error loop, and the other displays still use gamma. (Tasks 3, 4)
4. **A shortcut that another app already uses.** Registration fails gracefully. Settings show "unavailable", and other shortcuts still work. The emergency reset falls back to the M1 behaviour. (Tasks 5, 7)
5. **The owner's v2 config migrates to v3 unchanged.** Sync is on, nothing is excluded, there are no exceptions, and the shortcuts are the defaults. (Task 1)

## Note to implementers

Code in this plan is a **proposal, not a requirement**. Be sceptical. Report defects with evidence instead of silently "fixing" them. Numeric tests use non-binary values.

---

### Task 1: Config v3 — displays, exceptions, shortcuts

**Files:** create `Sources/NachtlichtCore/DisplayConfig.swift` and `Sources/NachtlichtCore/Shortcuts.swift`; modify `Config.swift`, `ConfigMigration.swift`, `ConfigStore.swift`; tests in `Tests/NachtlichtCoreTests/ConfigV3Tests.swift`.

**Interfaces (public, Codable, Equatable, Sendable):**
- `typealias DisplayKey = String`. This is the UUID string.
- `enum RendererChoice: String { case automatic, gamma, overlay }`
- `struct DisplaySettings { var name: String; var excluded: Bool = false; var renderer: RendererChoice = .automatic; var override: ManualOverride? = nil }`
  - `name` is the last seen localized name, shown for displays that are offline.
- `struct AppException { var bundleID: String; var name: String }`
- `enum ShortcutAction: String, CaseIterable { case emergencyReset, toggleDisable, warmer, cooler, brighter, dimmer, toggleDeepRed }`
- `struct KeyCombo { var keyCode: UInt32; var modifiers: UInt32 }`
  - Carbon virtual key code and Carbon modifier mask.
  - Plus `var displayString: String`, e.g. "⌃⌥⌘0", built from a fixed table for letters, digits and arrows.
- `NachtlichtConfig` v3 adds:
  - `syncDisplays: Bool = true`
  - `displays: [DisplayKey: DisplaySettings] = [:]`
  - `exceptions: [AppException] = []`
  - `shortcuts: [ShortcutAction: KeyCombo] = Shortcuts.defaults`
  - A missing action means "no shortcut".
- `Shortcuts.defaults`. All use ⌃⌥⌘:
  - 0 → emergencyReset
  - P → toggleDisable
  - ← → warmer
  - → → cooler
  - ↑ → brighter
  - ↓ → dimmer
  - D → toggleDeepRed
- `Shortcuts.warmerStepMired = 25`; `Shortcuts.brightnessStep = 0.05`.

**Migration:**
- v2 → v3 keeps every v2 field and adds the defaults above.
- v1 goes through v2 to v3.
- A newer schema stays "corrupt", as before.

- [ ] **Step 1: failing tests.**
  - `migratesV2`: a v2 JSON fixture built from the M2 defaults with automatic on, Berlin location, and an override expiring 2026-12-06T21:00:00Z. Loading it gives `recovered == false`, schema 3, every v2 value the same, `syncDisplays == true`, empty displays and exceptions, and `shortcuts == Shortcuts.defaults`.
  - `migratesOwnersM1FileThroughV2`: the M1 literal from M2's tests now loads as v3 in manual mode.
  - `v3RoundTrip`: two displays, one excluded with renderer `.overlay` and an override with brightness 0.37; one exception; one shortcut removed; one rebound to ⌃⌥⌘K.
  - `displayStrings`: ⌃⌥⌘0, ⌃⌥⌘←, ⌃⌥⌘D.
- [ ] **Step 2:** run the tests and watch them fail. **Step 3:** implement. **Step 4:** run `swift test`; all pass. **Step 5:** commit `feat: v3 config with displays, exceptions and shortcuts`.

---

### Task 2: Core — per-display resolution, exceptions, shortcut events

**Files:** modify `Sources/NachtlichtCore/AppState.swift` and `Tests/NachtlichtCoreTests/AppStateTests.swift`; add `Tests/NachtlichtCoreTests/DisplayResolutionTests.swift`.

**Interfaces:**
- **Runtime state.** This lives on `AppState`, not in the config, and is never saved:
  - `var frontmostBundleID: String?`
  - `var selectedDisplay: DisplayKey?`. This is the popover target when sync is off.
- **New `AppEvent` cases:**
  - `frontmostAppChanged(String?)`
  - `selectDisplay(DisplayKey?)`
  - `setSyncDisplays(Bool)`
  - `setDisplayExcluded(DisplayKey, Bool)`
  - `setDisplayRenderer(DisplayKey, RendererChoice)`
  - `rememberDisplay(DisplayKey, name: String)`. This creates or renames an entry and changes nothing else.
  - `addException(AppException)` (no duplicates by bundleID) and `removeException(bundleID: String)`
  - `setShortcut(ShortcutAction, KeyCombo?)`
  - `stepWarmer`, `stepCooler`, `stepBrighter`, `stepDimmer`, `toggleDeepRed`
- **Slider and step events while `syncDisplays == false` and `selectedDisplay != nil`:** they edit that display's `override`.
  - It starts from that display's current effective adjustment.
  - In automatic mode it expires like the global override.
  - In manual mode it never expires.
  - Otherwise these events behave exactly as in M2.
- **Steps:**
  - Warmer: `kelvin = 1e6 / (1e6/k + 25)`. Cooler subtracts 25 mired. Kelvin is clamped to 500…6500.
  - Brighter and dimmer: ±0.05, clamped to 0…1.
  - `toggleDeepRed`: 0 → 1; anything above 0 → 0.
- **`setSyncDisplays(true)`** clears every per-display override.
- **Resolution:**
  - `func effectiveAdjustment(for key: DisplayKey, at:, calendar:) -> DisplayAdjustment?` returns nil, meaning neutral or identity, when the app is disabled, when `frontmostBundleID` is an exception, or when the display is excluded.
  - Otherwise it returns the display's override if sync is off and the override is active, or else the global M2 result.
  - `effectiveGains(for:at:calendar:)` gives identity for nil and otherwise `gains(for:floor:)`.
  - The M2 `effectiveAdjustment(at:)` and `effectiveGains(at:)` stay. They mean "global, ignoring per-display settings and exceptions" and keep their existing callers and tests.
- **`AppStatus`** gains `.exception(appName: String)`, placed between `.disabled` and `.override`.
- **`nextEvaluationDate`** also considers the expiry of every active per-display override.

- [ ] **Step 1: failing tests.**
  - `exceptionNeutralizesAllDisplays`: Berlin, 22:30, two displays; Photoshop is in the exception list and frontmost. Both displays resolve to nil, and the status is `.exception("Photoshop")`. With Finder frontmost, both resolve to the night adjustment.
  - `disabledBeatsException`.
  - `exceptionBeatsOverride`.
  - `excludedDisplayNeutral`: the other display is unaffected.
  - `unsyncedOverrideOnlyOnSelected`: sync off, display B selected, `setKelvin(2740)`. B is 2740; A stays on the schedule.
  - `syncOnClearsPerDisplay`.
  - `perDisplayOverrideExpires`: automatic mode with `.nextProfileChange`. The override expires at `nextTransitionEnd`, and `nextEvaluationDate` includes it.
  - `steps`: from 3400 K, warmer gives `1e6 / (1e6/3400 + 25)` ≈ 3141.1. Cooler from 6400 is clamped to 6500. Dimmer from 0.03 gives 0. `toggleDeepRed` from 0.37 gives 0, and from 0 gives 1.
  - `stepInAutomaticCreatesOverride`.
  - `addExceptionNoDuplicates`.
- [ ] **Steps 2–5:** run and see them fail, implement, run `swift test` (all pass), then commit `feat: per-display resolution, app exceptions and shortcut steps`.

---

### Task 3: Platform — display registry and per-display gamma output

**Files:**
- Create `Sources/NachtlichtPlatform/DisplayRegistry.swift`.
- Modify `GammaTableOutput.swift`.
- Update `FakeOutput` in `Tests/NachtlichtUITests`.

**Interfaces (@MainActor):**
- `struct DisplayInfo: Equatable, Sendable { var key: DisplayKey; var id: CGDirectDisplayID; var name: String; var isBuiltIn: Bool; var gammaCapable: Bool }`
  - `gammaCapable` is true when capacity > 0 and the base read succeeded.
- `DisplayOutput` changes:
  - `func apply(_ plan: [DisplayKey: ChannelGains])`. A display missing from the plan gets identity.
  - `var displays: [DisplayInfo] { get }`
  - `func restoreAll()`, `func invalidate()` and `func reloadDisplays()` keep their M2 semantics.
- `GammaTableOutput` keys its displays by UUID, keeps the M2 base cache (still by display ID, including vanished displays), and writes only displays whose gains changed.
  - It reports `gammaCapable == false` for displays it skips. It does not drop them from `displays`.
  - A helper `stableKey(for:) -> DisplayKey?` uses `CGDisplayCreateUUIDFromDisplayID` and `CFUUIDCreateString`.
  - If no UUID is available, the key is `"id-<CGDirectDisplayID>"`.
  - The name comes from `NSScreen.localizedName`, matched through `NSScreenNumber`.
- No automated tests touch CoreGraphics (hard rule). `FakeOutput` gains configurable `displays`, records plans, and still counts restore, invalidate and reload calls.

- [ ] **Step 1:** implement. Run `swift build` with 0 warnings. `swift test` stays green after the existing callers are adapted mechanically: AppModel passes one plan with the same gains for every display; behaviour changes come in Task 6. Build both flavours.
- [ ] **Step 2:** commit `feat: display registry with stable keys and per-display gamma output`.

---

### Task 4: Platform — overlay renderer and routing

**Files:** create `Sources/NachtlichtPlatform/OverlayOutput.swift` and `Sources/NachtlichtPlatform/RoutedOutput.swift`.

**Interfaces:**
- `OverlayOutput` keeps one borderless `NSWindow` per screen.
  - Window settings:
    - `level = .screenSaver`
    - `ignoresMouseEvents = true`
    - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`
    - `sharingType = .none`
    - `isOpaque = false`
    - `hasShadow = false`
  - Each window's frame follows its screen.
  - `show(_ gains: ChannelGains, on key: DisplayKey)` and `hide(key)`.
  - **Colour mapping (proposal; document the final choice in ADR 0003):**
    - dimming: black at alpha `1 − luminance(gains)`;
    - tint: a second view with colour `(1, g/r, b/r)` at alpha `0.25 × (1 − min(g,b)/max(r,ε))`;
    - total alpha is clamped to ≤ 0.85.
  - Identity gains hide the window.
- `RoutedOutput: DisplayOutput` holds a `GammaTableOutput` and an `OverlayOutput`.
  - Per display, it routes to the overlay when the choice is `.overlay`, or when the choice is `.automatic` and `gammaCapable == false`. Otherwise it routes to gamma.
  - It takes `choices: [DisplayKey: RendererChoice]`, updated by the model.
  - Switching a display's route hides or restores the old renderer for that display first.
  - `restoreAll` restores gamma and hides all overlays.
  - `reloadDisplays` reloads gamma, then rebuilds the overlay windows for the current screens.
- The routing decision is a pure function, `route(for: DisplayInfo, choice: RendererChoice) -> Route { gamma, overlay }`, with unit tests (pure, no windows):
  - automatic + capable → gamma;
  - automatic + not capable → overlay;
  - forced overlay → overlay;
  - forced gamma + not capable → overlay, with a comment explaining that gamma would do nothing there.
- The colour mapping is a pure function, `overlayColors(for: ChannelGains) -> (dimAlpha: Double, tint: (r,g,b,alpha))`, with tests:
  - identity → dimAlpha 0 and tint alpha 0;
  - a 1900 K adjustment at brightness 0.6 → total alpha ≤ 0.85, tint red-dominant.

- [ ] **Steps:** write the pure tests first and see them fail, then implement. Build with 0 warnings, run the tests, build both flavours. Commit `feat: overlay fallback renderer and per-display routing`.

---

### Task 5: Platform — frontmost app observer and hotkey centre

**Files:**
- Create `Sources/NachtlichtPlatform/FrontmostApp.swift` and `Sources/NachtlichtPlatform/HotKeyCenter.swift`.
- Replace `EmergencyHotKey.swift`. Keep the M1 behaviour: emergency first, `isRegistered`, the static routing registry.

**Interfaces (@MainActor):**
- `final class FrontmostAppObserver { init(handler: @escaping @MainActor (String?, String?) -> Void) }`
  - It calls the handler with the bundle ID and localized name on `NSWorkspace.didActivateApplicationNotification`, and once at init with the current frontmost app.
  - It ignores Nachtlicht's own bundle ID, so opening the popover or Settings does not end an exception.
- `final class HotKeyCenter`:
  - `init(handler: @escaping @MainActor (ShortcutAction) -> Void)`
  - `func register(_ bindings: [ShortcutAction: KeyCombo])`. This re-registers everything, emergencyReset first.
  - `private(set) var failed: Set<ShortcutAction>`
  - `isolated deinit` unregisters all hotkeys.
- `func runningApps() -> [AppException]`: regular-activation-policy apps, sorted by name, excluding Nachtlicht. Used by the Exceptions tab.
- No automated tests (hard rule). The Carbon key-code tables live in Core (`KeyCombo`, Task 1) and are tested there.

- [ ] **Steps:** implement. Build with 0 warnings, run the tests, build both flavours. Commit `feat: frontmost app observer and rebindable hotkey centre`.

---

### Task 6: AppModel — per-display apply, exceptions, hotkeys

**Files:** modify `Sources/NachtlichtUI/AppModel.swift` and `Tests/NachtlichtUITests/AppModelTests.swift`.

**Interfaces:**
- `func plan(at:) -> [DisplayKey: ChannelGains]`. This is `effectiveGains(for:)` for each `output.displays` entry.
- The animation interpolates per key from the shown plan to the target plan. A key that appears or disappears mid-animation jumps.
- After any `reloadDisplays`, send `.rememberDisplay` for every display, then apply immediately.
- **Animated:** a `frontmostAppChanged` that changes whether an exception is active (Review Focus 2), `stepWarmer`, `stepCooler`, `stepBrighter`, `stepDimmer` and `toggleDeepRed`. Other M2 rules are unchanged.
- **Not animated:** `selectDisplay`, the display settings events and the exception list edits (applied immediately).
- `makeLive` order:
  1. Read Shift.
  2. Create `RoutedOutput`.
  3. Create the model.
  4. Create `HotKeyCenter`, register (emergency first), and keep its `failed` set on the model as `shortcutFailures`.
  5. Install the termination restore.
  6. Create `SystemEvents` and `FrontmostAppObserver`.
  7. Call `start()`.
- Rebinding in Settings sends `.setShortcut`. The model then re-registers through a closure set by `makeLive`, because tests use none.
- The model passes renderer choices to the output whenever the config's display settings change. Use an optional `rendererChoices` setter on the output, a no-op for FakeOutput.

- [ ] **Step 1: failing tests**, with `FakeOutput` holding displays A and B:
  - `exceptionFadesBackToCurrentProfile` (Review Focus 2): automatic mode, 15:00, Photoshop frontmost → both identity. The clock moves to 22:30 (night). Finder comes to the front → it animates to the night gains for both displays, not the day gains.
  - `replugRestoresOwnSettings` (Review Focus 1): sync off, B selected, B override 2740 K. B disappears and `reloadDisplays` runs → the plan has only A, and A is unchanged. B returns → B is 2740 again, and A does not jump.
  - `excludedDisplayIdentity`.
  - `stepAnimates`.
  - `perDisplayPlanApplied`.
  - The existing model tests are adapted (one plan per apply).
- [ ] **Steps 2–5:** run and see them fail, implement, run `swift test` and `swift build` with 0 warnings, then commit `feat: per-display model with exceptions and shortcuts`.

---

### Task 7: UI — display picker, Displays, Exceptions and Shortcuts tabs

**Files:**
- Modify `PopoverView.swift` and `SettingsView.swift`.
- Create `Settings/DisplaysSettingsView.swift`, `Settings/ExceptionsSettingsView.swift`, `Settings/ShortcutsSettingsView.swift` and `ShortcutRecorder.swift`.

**Behaviour:**
- **Popover:**
  - A display picker, shown only when more than one display is online and sync is off. It sends `selectDisplay`. The default selection is the display that holds the menu bar.
  - The sliders show that display's effective adjustment.
  - The status line shows `.exception`: "Paused while <App> is in front".
- **Displays tab:**
  - A "Sync displays" toggle.
  - One row per known display, online first; offline displays are greyed and marked "(not connected)".
  - Each row has its name, the renderer it currently uses (Gamma or Overlay), a renderer picker (Automatic, Gamma table, Overlay), an "Exclude from adjustments" toggle, and "Forget" for offline displays.
  - A caption: "Overlay only dims and tints; use it for displays that ignore colour tables."
- **Exceptions tab:**
  - The list of exceptions, with "−" to remove.
  - An "Add" menu listing running apps (`runningApps()`).
  - A caption: "Nachtlicht pauses while one of these apps is in front and resumes the current profile when you switch away."
- **Shortcuts tab:**
  - One row per action: the action name, a recorder field showing `displayString`, and "Clear".
  - Recording uses a local `NSEvent` key-down monitor while the field is focused, requiring at least one of ⌃⌥⌘. Esc cancels.
  - A conflict with another of our actions shows an inline error and is not saved.
  - Actions that failed to register show "Unavailable — another app uses this shortcut".
  - The emergency reset row cannot be cleared; it must always have a binding.
- **Accessibility:** every control has a label. The recorder announces the current combo.
- Pure helpers with tests: `statusLine` for `.exception`, recorder validation (`validateCombo(_:existing:) -> Result`), and the display row ordering.

- [ ] **Steps:** write the pure tests first, then implement. Build with 0 warnings, run the tests, build both flavours. Commit `feat: display picker and Displays, Exceptions, Shortcuts settings`.

---

### Task 8: Docs

**Files:** `docs/manual-verification.md` (M3a section), `README.md`, `docs/decisions/0003-displays-overlay-exceptions-shortcuts.md`.

- [ ] **ADR 0003:** stable keys, the routing rule, the overlay colour mapping and its limits (it cannot remove blue light, only tint), the exception priority and the shortcut defaults.
- [ ] **M3a checklist**, each item with its expected result:
  - connect an external display while warm → tinted within 1 s, the built-in display unchanged;
  - sync off: different settings per display, unplug and re-plug restores them;
  - rearrange displays → no change;
  - force Overlay on the built-in display → dim and tint visible, the mouse passes through, the overlay is not visible in screenshots, it covers full-screen apps;
  - exclude a display;
  - add an exception for an app → neutral while it is in front, the current profile fades back after switching away;
  - every default shortcut;
  - rebind a shortcut and relaunch → still bound;
  - bind a shortcut another app uses → "Unavailable";
  - emergency reset with an overlay active → the overlay disappears;
  - sleep and wake with two displays.
- [ ] **README:** displays, exceptions and shortcuts sections, plus a shortcut table.
- [ ] Commit `docs: M3a manual verification, README and ADR 0003`.
