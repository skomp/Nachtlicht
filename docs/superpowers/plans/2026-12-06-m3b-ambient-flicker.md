# M3b Ambient Light and Flicker Reduction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** In the Extended build only, add two features:
- **Ambient light adaptation:** brightness follows room light, within limits the user sets.
- **Flicker-reduction mode:** the built-in backlight is held at a fixed level, and the app dims through the colour tables.

**Architecture:**
- **Core (pure, Foundation-only):**
  - settings, events and the ambient factor;
  - `AmbientFilter` (log-lux EMA, hysteresis, minimum interval);
  - `BacklightPinner` (decides between re-pin and adopt);
  - two provider protocols.
- **Extended module:** implements the providers with private APIs through `dlopen`/`dlsym`.
- **UI:** a controller owned by `AppModel` polls each provider, and only while its feature is on. The standard build passes `nil` providers, so it shows no tab and runs no polling.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI. Private `IOKit` HID functions and the private `DisplayServices` framework, used in the Extended module only.

**Spec:** `docs/superpowers/specs/2026-12-05-nachtlicht-design.md`:
- §5: flavours and the provider protocols;
- §6.2: ambient factor;
- §6.4: Extended features.

Measurements: `docs/spikes/2026-12-06-backlight.md`.

## Already measured — do not re-derive

| Fact | Value |
|---|---|
| Backlight functions | `DisplayServicesGetBrightness(CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32` (0 = ok), `DisplayServicesSetBrightness(CGDirectDisplayID, Float) -> Int32`, `DisplayServicesCanChangeBrightness(CGDirectDisplayID) -> Bool`, all from `/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices` |
| Backlight set | Visibly changes the light. There is no fade of its own, and an immediate read returns the new value. |
| Brightness keys | Each press is a step of 1/16 (0.0625), with a system glide of about 0.4 s. A set issued during the glide is overridden. |
| Auto-brightness drift | About 0.4 %, arriving 2–4 s after the light changes. A re-pin within 0.2 s was invisible to the owner. |
| Sensor functions | `IOHIDEventSystemClientCreate(CFAllocator?)`, `IOHIDEventSystemClientSetMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 4])`, `IOHIDEventSystemClientCopyServices` (returns 1 service), `IOHIDServiceClientCopyEvent(service, 12, 0, 0)`, `IOHIDEventGetFloatValue(event, 12 << 16)` = lux; all from `/System/Library/Frameworks/IOKit.framework/IOKit` |
| Sensor values and cost | 2–150 lux indoors and 8–9 lux in a dark room. A read takes about 0.27 ms. It works unsandboxed, and the Extended build is unsandboxed by design. |

## Global Constraints

- **Code layout:**
  - `NachtlichtCore` imports only Foundation.
  - The standard executable must not depend on `NachtlichtExtended`.
  - Private APIs appear only in `NachtlichtExtended`.
- **Polling:**
  - No polling while the state is stable.
  - The ambient sensor is polled every 1.5 s, and only while ambient adaptation is on.
  - The backlight is polled every 0.25 s, and only while the pin is active.
- **Safety floor:**
  - The floor is enforced in Core, and the ambient factor never pushes brightness below it.
  - Brightness is perceived light.
- **Priority** (highest first): disabled > app exception > excluded display > override > schedule or manual. The ambient factor scales the brightness of whatever adjustment wins. It has no effect when the result is identity.
- **The pin is active only when all of these hold:**
  - flicker reduction is on;
  - a backlight provider exists;
  - the built-in display is online;
  - the built-in display's effective adjustment is non-nil (not disabled, not an exception, not excluded).
- **Leaving the pin:**
  - In every other case, the backlight goes back to the level the user had before the pin started.
  - The emergency reset and quit restore it immediately.
  - Every other change fades over 1.0 s.
- **Flicker-mode claims:** the mode makes no claim that the panel flickers. The UI and the docs say this has not been measured.
- **Config:** stays at `schemaVersion` 3. The new keys are optional, and decoding defaults them when absent. Ruling M3b-1: the Extended app has its own config path (unsandboxed, bundle `local.nachtlicht.extended`), and older readers ignore unknown keys.
- **Process:**
  - Numeric tests use non-binary values. Tests inject clocks and never call `Date()`.
  - HARD RULE: tests never call private APIs, gamma, hotkeys or windows. The owner runs the app.

## Review Focus

1. **The app quits, crashes or is killed while the backlight is pinned.** The next launch restores the user's earlier level, because `flicker.restoreLevel` is persisted while the pin is active. Tested in Task 5: `launchWithLeftoverRestoreLevelRestoresIt`.
2. **Emergency reset while the backlight is pinned.** The backlight returns to the user's level immediately, with no fade, together with the gamma restore. Tested in Task 5: `emergencyResetRestoresBacklightImmediately`.
3. **The sensor returns nil, NaN, negative, 0 or 100 000 lux.** The factor stays within the user's limits, a nil or non-finite reading is skipped, and nothing crashes. Tested in Task 2: `badReadingsAreIgnoredOrClamped`.
4. **Brightness keys while the backlight is pinned.** The key press is adopted after the glide and saved as the new level. It is never fought. Tested in Task 3: `keyStepIsAdoptedAfterGlide`.
5. **Standard build.** With nil providers there is no ambient or flicker UI and no polling timer, and a config that holds the new keys loads unchanged. Tested in Task 5: `nilProvidersRunNoPolling`, and in Task 1: `newKeysRoundTripAndDefault`.

---

### Task 1: Core settings, events, factor and provider protocols

**Files:**
- Create: `Sources/NachtlichtCore/ExtendedSettings.swift`
- Modify: `Sources/NachtlichtCore/Config.swift`, `Sources/NachtlichtCore/AppState.swift`
- Test: `Tests/NachtlichtCoreTests/ExtendedSettingsTests.swift`

**Interfaces (produces):**
```swift
public struct AmbientSettings: Codable, Equatable, Sendable {
    public var enabled: Bool            // default false
    public var darkFactor: Double       // factor at or below darkLux; default 0.55, clamp 0.2...1
    public var brightFactor: Double     // factor at or above brightLux; default 1.0, clamp darkFactor...1
    public static let darkLux = 5.0, brightLux = 200.0
}
public struct FlickerSettings: Codable, Equatable, Sendable {
    public var enabled: Bool            // default false
    public var backlightLevel: Double   // default 0.8, clamp 0.1...1
    public var restoreLevel: Double?    // the user's level before the pin; non-nil only while pinned
}
@MainActor public protocol AmbientLightSource: AnyObject { func readLux() -> Double? }
@MainActor public protocol BacklightControl: AnyObject {
    func level() -> Double?             // built-in display, 0...1
    @discardableResult func setLevel(_ value: Double) -> Bool
}
```
- `NachtlichtConfig` gains `ambient: AmbientSettings` and `flicker: FlickerSettings`, decoded with `decodeIfPresent` and defaults. `normalized()` clamps both. A non-finite value becomes its default.
- `AppState` gains a runtime field `ambientFactor: Double = 1` (not persisted). New `AppEvent` cases:
  - `setAmbientEnabled(Bool)`: turning it off sets `ambientFactor` to 1.
  - `setAmbientLimits(dark: Double, bright: Double)`: clamped.
  - `ambientFactorChanged(Double)`: clamped to `darkFactor...brightFactor`; NaN is ignored.
  - `setFlickerEnabled(Bool)`.
  - `setFlickerLevel(Double)`: clamped; NaN is ignored.
  - `backlightRestoreLevel(Double?)`.
- `effectiveGains(for:at:calendar:)`: when `config.ambient.enabled`, it multiplies the winning adjustment's brightness by `ambientFactor` before `gains(for:floor:)`, on every display (room light affects every screen). `effectiveAdjustment` and `displayedAdjustment` stay unchanged, because the sliders show the user's own values.

- [ ] **Step 1: Write the failing tests**
  - `newKeysRoundTripAndDefault`:
    - A v3 JSON without the keys decodes to the defaults.
    - A config with `ambient.darkFactor = 0.43` and `flicker.backlightLevel = 0.71` round-trips equal.
  - `normalizedClampsExtendedValues`:
    - `darkFactor` −0.3 → 0.2.
    - `brightFactor` 0.1 with `darkFactor` 0.43 → 0.43.
    - `backlightLevel` 1.7 → 1.0.
    - NaN → default.
  - `ambientFactorScalesBrightness`:
    - Manual mode at 2810 K, brightness 0.81, ambient on, factor 0.62.
    - `effectiveGains(for:)` equals `gains(for: adj with brightness 0.81*0.62, floor:)`.
    - With ambient off, the factor is ignored.
  - `ambientFactorCannotBreakFloor`:
    - Brightness 0.07, factor 0.2, floor 0.03.
    - `luminance(gains) >= 0.03 - 1e-9`.
  - `ambientFactorIrrelevantWhenDisabledOrException`: identity in both cases.
  - `factorEventClampedToLimits`:
    - Limits 0.43...0.91.
    - Sending 0.1 → 0.43, and 1.3 → 0.91.
    - NaN leaves the value unchanged.
  - `disablingAmbientResetsFactor`.
- [ ] **Step 2:** Run `swift test --filter ExtendedSettingsTests`. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `swift test`; all tests pass. `swift build` shows 0 warnings.
- [ ] **Step 5:** Commit `feat: ambient and flicker settings, ambient factor in Core`.

### Task 2: AmbientFilter (pure)

**Files:**
- Create: `Sources/NachtlichtCore/AmbientFilter.swift`
- Test: `Tests/NachtlichtCoreTests/AmbientFilterTests.swift`

**Interfaces (produces):**
```swift
public func ambientFactor(lux: Double, limits: AmbientSettings) -> Double
public struct AmbientFilter: Sendable {
    public static let timeConstant: TimeInterval = 8      // EMA on ln(lux + 1)
    public static let minimumStep = 0.04                  // hysteresis on the published factor
    public static let minimumInterval: TimeInterval = 10  // between published changes
    public init()
    /// Feeds one reading; returns a new factor to publish, or nil to keep the last one.
    public mutating func add(lux: Double?, at date: Date, limits: AmbientSettings) -> Double?
}
```
- **Mapping:** let `t = (ln(lux+1) − ln(darkLux+1)) / (ln(brightLux+1) − ln(darkLux+1))`, clamped to 0...1. The factor is `darkFactor + (brightFactor − darkFactor) · t`.
- **Readings:** a nil, non-finite or negative reading is skipped. Lux values above 100 000 are clamped.
- **Smoothing:** the EMA coefficient is `1 − exp(−dt / timeConstant)`. If `dt` is ≤ 0 or above 60 s, the EMA is reset to the new sample.
- **First publish:** the first valid sample publishes at once.
- **Later publishes:** publish only when `|new − last| ≥ minimumStep` and at least `minimumInterval` has passed since the last publish.
- **Limit change:** if the limits change so that the last published factor lies outside them, publish the clamped factor at once.

- [ ] **Step 1: Write the failing tests**
  - `mappingEndpointsAndMiddle`: limits 0.55/1.0. The mapping gives 0.55 at 2.7 lux and 1.0 at 230 lux. At 31.6 lux it gives a value strictly between, equal to the formula within 1e-9.
  - `firstSamplePublishesAtOnce`.
  - `smallChangesAreHeld`: the factor moves by less than 0.04, so nothing is published.
  - `stepAfterIntervalPublishes`:
    - 9 lux at t = 0.
    - Then 150 lux every 1.5 s.
    - Nothing is published before 10 s.
    - A publish arrives after that.
    - Each published value is ≥ 0.04 above the previous one.
  - `badReadingsAreIgnoredOrClamped`:
    - nil, NaN and −3 are skipped.
    - 0 lux maps to `darkFactor`.
    - 100 000 lux maps to ≤ `brightFactor`.
  - `gapResetsSmoothing`: a 90 s gap means the next sample is used without smoothing.
  - `limitChangeRepublishes`.
- [ ] **Steps 2–5:** Run and see the tests fail, implement, then run them and see them pass. Commit `feat: ambient light filter`.

### Task 3: BacklightPinner and fade values (pure)

**Files:**
- Create: `Sources/NachtlichtCore/BacklightPinner.swift`
- Test: `Tests/NachtlichtCoreTests/BacklightPinnerTests.swift`

**Interfaces (produces):**
```swift
public enum PinAction: Equatable, Sendable { case none, set(Double), adopt(Double) }
public struct BacklightPinner: Sendable {
    public static let tolerance = 0.002, keyThreshold = 0.05
    public static let settleTime: TimeInterval = 0.5
    public private(set) var target: Double
    public init(target: Double)
    public mutating func retarget(_ level: Double)   // after a set made by the app itself
    public mutating func observe(level: Double?, at date: Date) -> PinAction
}
/// Levels for an app-driven fade at ~30 fps; last element == to exactly.
public func backlightFade(from: Double, to: Double, duration: TimeInterval = 1.0) -> [Double]
```
- A reading within `tolerance` of `target` gives `.none`.
- Any other reading starts or continues a settle window. The window restarts whenever the level moves by more than `tolerance`.
- Once the level has held still for `settleTime`:
  - If it differs from `target` by `keyThreshold` or more, the result is `.adopt(level)`, and the target becomes that level. This is the user's brightness key.
  - Otherwise the result is `.set(target)`, which undoes auto-brightness drift.
- A nil or non-finite reading gives `.none`.

- [ ] **Step 1: Write the failing tests**
  - `onTargetDoesNothing`.
  - `driftIsRepinnedAfterSettle`:
    - Target 0.85.
    - Readings of 0.846 at 0, 0.2 and 0.4 s give `.none`.
    - A reading at 0.55 s gives `.set(0.85)`.
  - `keyStepIsAdoptedAfterGlide`:
    - Target 0.85.
    - Readings: 0.79 at 0 s, 0.75 at 0.2 s, 0.6875 at 0.45 s, then 0.6875 at 0.7 s and 1.0 s.
    - Result: `.adopt(0.6875)` at 1.0 s and not earlier, and the target is now 0.6875.
  - `secondKeyPressDuringSettleRestartsWindow`.
  - `nilReadingIgnored`.
  - `fadeEndsExactlyOnTarget`:
    - 0.577 → 0.85 over 1 s gives 30 values.
    - The values rise monotonically.
    - The last value is 0.85.
    - A fade with duration 0 gives `[to]`.
- [ ] **Steps 2–5:** As before. Commit `feat: backlight pinner`.

### Task 4: Extended providers (private APIs)

**Files:**
- Create: `Sources/NachtlichtExtended/HIDAmbientLightSource.swift`, `Sources/NachtlichtExtended/DisplayServicesBacklight.swift`
- Delete: `Sources/NachtlichtExtended/Placeholder.swift`
- Modify: `Package.swift`. `NachtlichtExtended` depends on `NachtlichtCore` only, as it does today.

**Interfaces (produces):**
- `public final class HIDAmbientLightSource: AmbientLightSource`
  - `public init?()`: returns nil if the library, a symbol or the service is missing.
  - `readLux()`: returns nil when no event is available.
- `public final class DisplayServicesBacklight: BacklightControl`
  - `public init?()`: returns nil if a symbol is missing, there is no built-in display, or `CanChangeBrightness` is false.
  - It acts only on the display with `CGDisplayIsBuiltin`, re-resolved on each call because display IDs can change.
- Implementation notes:
  - Use the symbols and values in the measured table exactly. They come from the spike; treat them as measured.
  - Clamp every set to 0...1.

- [ ] **Step 1:** Implement both providers.
  - The tests do not call them, under the HARD RULE.
  - Add a doc comment on each type that names the spike document.
- [ ] **Step 2:** Check that the standard build does not link the module. Run `swift build`, then build both flavours with `scripts/build-app.sh` and `--flavour extended`, without `--install`. Confirm with `nm build/Nachtlicht.app/Contents/MacOS/Nachtlicht | grep -c DisplayServices`, which must print 0.
- [ ] **Step 3:** Commit `feat: Extended light sensor and backlight providers`.

### Task 5: Model wiring: controllers, restore paths and Extended app

**Files:**
- Create: `Sources/NachtlichtUI/ExtendedControllers.swift`
- Modify: `Sources/NachtlichtUI/AppModel.swift`, `Sources/NachtlichtExtendedApp/App.swift`
- Test: `Tests/NachtlichtUITests/ExtendedControllerTests.swift`

**Interfaces:**
- `AppModel.init(..., ambient: AmbientLightSource? = nil, backlight: BacklightControl? = nil)`
- `makeLive(ambient: AmbientLightSource? = nil, backlight: BacklightControl? = nil)`
- `public var hasAmbient: Bool`, `public var hasBacklight: Bool`
- `public private(set) var lastLux: Double?`, observable, for the readout.
- `func ambientTick(now: Date)` and `func backlightTick(now: Date)`: internal and testable. The live timers call them.
- `var pinActive: Bool`: read-only, for tests and the UI.

**Behaviour:**
- **Ambient timer** (1.5 s): runs exactly while `hasAmbient && config.ambient.enabled && started`.
  - Each tick feeds `AmbientFilter`.
  - A published factor is sent as `.ambientFactorChanged` and applied `.animated`.
- **Pin rule** (Global Constraints): evaluated after every reduce and every apply.
- **Pin start:**
  1. Read the current level and persist it with `.backlightRestoreLevel(level)` (saved).
  2. Fade to `flicker.backlightLevel`.
  3. Start the 0.25 s backlight timer. During the fade the pinner is paused.
- **Each tick:** `.set` calls `setLevel`. `.adopt` sends `.setFlickerLevel` (saved).
- **Pin end:**
  1. Stop the timer.
  2. Fade back to `restoreLevel`.
  3. Send `.backlightRestoreLevel(nil)`.
- **Immediate pin end:** the emergency reset, quit (the `beforeExit` hook of `installTerminationRestore`) and Shift-at-launch set `restoreLevel` immediately, without a fade.
- **Launch:** if `flicker.restoreLevel` is non-nil and the pin rule is false, restore that level immediately and clear it. If the pin rule is true, pin again without overwriting `restoreLevel`.
- **Extended app:** `NachtlichtExtendedApp` keeps a `static let model = AppModel.makeLive(ambient: HIDAmbientLightSource(), backlight: DisplayServicesBacklight())` and uses it. The standard app is unchanged.

- [ ] **Step 1: Write the failing tests**
  - Use `FakeAmbient`, which returns scripted lux values, and `FakeBacklight`, which records sets and returns a scripted level.
  - `nilProvidersRunNoPolling`: no timers armed, `hasAmbient == false`.
  - `ambientTimerOnlyWhileEnabled`.
  - `ambientChangeAnimates`.
  - `pinStartsSavesRestoreLevelAndFades`:
    - The level is 0.577 and the target is 0.85.
    - The sets are a fade that ends at 0.85.
    - `restoreLevel` is 0.577 in the saved file.
  - `disableEndsPinWithFade`.
  - `emergencyResetRestoresBacklightImmediately`: a single set to 0.577, no fade, and `restoreLevel` is nil.
  - `exceptionSuspendsPin`.
  - `keyAdoptionSavesLevel`.
  - `launchWithLeftoverRestoreLevelRestoresIt`: flicker is off and `restoreLevel` is 0.62, so there is one set of 0.62, and the level is then cleared.
  - `launchWhilePinnedKeepsRestoreLevel`.
- [ ] **Steps 2–4:** Run and see the tests fail, implement, then run `swift test` and `swift build` with 0 warnings. Build both flavours without `--install`.
- [ ] **Step 5:** Commit `feat: wire ambient and flicker controllers`.

### Task 6: UI — "Light & Backlight" settings tab

**Files:**
- Create: `Sources/NachtlichtUI/Settings/LightSettingsView.swift`
- Modify: `Sources/NachtlichtUI/SettingsView.swift`
- Test: `Tests/NachtlichtUITests/LightSettingsTests.swift`

**Behaviour:**
- **Tab visibility:** the tab appears only when `hasAmbient || hasBacklight`. Its title is "Light & Backlight", with system image `sun.max`. Each section is shown only when its provider exists.
- **Room light section:**
  - Toggle "Adapt brightness to room light".
  - Two sliders, labelled "Dark room" and "Bright room", showing percentages (`darkFactor` and `brightFactor`). Use `.labelsHidden()` with the visible text beside each slider, plus accessibility labels.
  - While on, show the readout "Now: 9 lux → 62 %".
  - Caption: "Nachtlicht scales the brightness of the current profile by this amount. The ambient light sensor is read every 1.5 seconds while this is on."
- **Flicker reduction section:**
  - Toggle "Keep the backlight at a fixed level".
  - Slider "Backlight level", showing a percentage.
  - Caption: "Nachtlicht holds the built-in display's backlight at this level and dims through the colour tables instead. The brightness keys move the fixed level. Whether this display flickers at low brightness has not been measured, so this mode makes no promise."
- **Slider writes:** a slider writes only on change, so there is no save storm.
- **Pure helper:** `lightReadout(lux: Double?, factor: Double) -> String`. It returns "Now: — → 62 %" when lux is nil. Lux is rounded to an integer and the percentage is rounded.

- [ ] **Step 1: Write the failing tests:**
  - `readoutFormats`: 9.0 lux and factor 0.617 give "Now: 9 lux → 62 %"; nil lux gives the dash form.
  - `tabHiddenWithoutProviders`: tested through a pure helper `lightTabVisible(hasAmbient:hasBacklight:)`.
- [ ] **Steps 2–5:** Run and see the tests fail, implement, run them and see them pass, build both flavours. Commit `feat: Light & Backlight settings`.

### Task 7: Docs

**Files:** `docs/manual-verification.md`, `README.md`, `docs/decisions/0004-ambient-and-flicker.md`, `docs/spikes/2026-12-06-backlight.md`

- [ ] **ADR 0004:** record:
  - the provider design;
  - the constants and why they were chosen: 1.5 s, τ 8 s, step 0.04, 10 s, a step of at least 0.05 counts as a key press, 0.5 s settle, 1 s fade;
  - the pin rule and the restore paths;
  - the choice that brightness keys are adopted, not fought;
  - that gamma is not rebalanced against the backlight, because the backlight-to-light curve has not been measured, so the brightness slider acts relative to the fixed level;
  - that flicker remains unmeasured;
  - Ruling M3b-1 (config).
- [ ] **Spike doc:** correct the line "and re-balance the gamma dimming". It is not done; refer to ADR 0004 instead.
- [ ] **Checklist** (Extended build, items from 49 on, each with an observable expected result and a blank "Result:"):
  - covering the camera dims within about 10–20 s, and uncovering restores;
  - turning ambient off restores the plain profile brightness;
  - turning flicker reduction on fades the backlight to the set level within about 1 s;
  - a brightness key moves the fixed level, and it stays there;
  - auto-brightness drift is invisible;
  - disable, the emergency reset and quit each bring back the previous backlight level, immediately for the emergency reset and quit;
  - `kill -9` while pinned, then relaunch, restores the earlier level;
  - the standard build shows no "Light & Backlight" tab.
- [ ] **README:** an Extended-only section with an honest note on flicker.
- [ ] Commit `docs: M3b manual verification, README and ADR 0004`.
