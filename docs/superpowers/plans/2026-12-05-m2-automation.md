# Nachtlicht M2 — Automation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Profiles (Morning, Day, Evening, Night) on a schedule that follows sunrise, sunset, bedtime and wake time, with smooth transitions, manual overrides that expire, re-applying after sleep, wake and display changes, and launch at login.

**Architecture:** The schedule is a pure function in `NachtlichtCore`. `Schedule.target(at:schedule:calendar:)` returns the adjustment, the active profile and the next change date, and `AppState` layers disable > override > schedule on top of it. `NachtlichtPlatform` gains system-event observation, display reload, launch at login and a one-shot location lookup. `AppModel` adds short animations for jumps and one timer for the next change.

**Tech Stack:** As M1 (Swift 6.4, SwiftPM, Swift Testing, SwiftUI/AppKit, CoreGraphics), plus ServiceManagement (`SMAppService`) and CoreLocation.

**Spec:** `docs/superpowers/specs/2026-12-05-nachtlicht-design.md` (§6.2 Scheduling, §6.3 re-apply and transitions, §6.6 app shell). M1 code on `main` (tag `m1`).

## Global Constraints

- All M1 global constraints still hold (in `docs/superpowers/plans/2026-12-05-m1-core-app.md`): Core is Foundation-only; the standard app does not link Extended; the safety floor is enforced in Core; brightness is perceived light; no network.
- Sunrise and sunset are computed locally (NOAA algorithm). Location permission stays optional; manual coordinates are the default path.
- No polling while stable. One timer for the next change. During a schedule transition the timer steps every **15 s**; otherwise it sleeps until the next transition starts.
- Temperature is interpolated in mired (1e6/K); deepRed and brightness are interpolated linearly.
- Animated jumps last **0.6 s** at about 30 frames per second, then the animation timer stops. Slider drags and the emergency reset are never animated.
- **The owner's M1 install is under manual test.** Implementers never launch the app, never run `scripts/build-app.sh --install`, and never run code that calls gamma APIs, registers hotkeys, uses SMAppService or requests location. Verification is `swift build` with 0 warnings, `swift test`, and building both flavours with `scripts/build-app.sh` (without `--install`).

## Already measured — do not re-derive

| Fact | Value |
|---|---|
| M1 config as written by the app (owner's file) | `{"disabledIndefinitely":false,"disabledUntil":"2026-12-05T16:34:17Z","manual":{"brightness":0.34721403301886794,"deepRed":0,"kelvin":1344.3722345132742},"safetyFloor":0.03,"schemaVersion":1}` |
| Berlin (52.52 N, 13.405 E), 2026-06-21 | sunrise ≈ 04:43 CEST, sunset ≈ 21:33 CEST (published; ±3 min) |
| Berlin, 2026-12-21 | sunrise ≈ 08:16 CET, sunset ≈ 15:55 CET (published; ±3 min) |
| Tromsø (69.65 N, 18.96 E), 2026-12-21 | no sunrise (polar night, 27 Nov 2026 – 15 Jan 2027) |
| EU DST 2027 | starts Sun 2027-03-28 02:00→03:00; ends Sun 2027-10-31 03:00→02:00 |
| Gamma tables | capacity 1024, identity base; macOS may reset them on login, display connect/disconnect, wake (reports) |

## Review Focus

1. **Summer: the sunrise-anchored Day starts before the wake-anchored Morning** (Berlin June: sunrise+60 = 05:43 < wake 07:00) → starts are clamped so they never run backwards. No jump, and Morning is skipped cleanly. (Task 3)
2. **DST days and time-zone changes** → profile times stay on the correct local day, with no gap jump or double transition. (Task 3)
3. **No location set, or polar day/night** → fallback sunrise 07:00 and sunset 19:00, no crash or NaN. (Tasks 2, 3)
4. **The Mac sleeps across a profile change** → on wake the current value is applied straight away, without first animating from the stale value. (Task 6)
5. **The owner's real M1 config** → migrates to v2 in manual mode with the same values, and is not treated as corrupt. (Task 1)

## Note to implementers

Code in this plan is a **proposal, not a requirement**: be sceptical, and report defects rather than silently "fixing" them. If you conclude that a step is wrong, say so with evidence. Numeric tests use non-binary values.

## File map

```
Sources/NachtlichtCore/ScheduleConfig.swift   ProfileKind, Anchor, TimeOfDay, GeoLocation, ProfileSettings, ScheduleConfig, OverrideExpiry, ManualOverride
Sources/NachtlichtCore/Config.swift           (modify) v2 fields + defaults
Sources/NachtlichtCore/ConfigMigration.swift  v1 → v2
Sources/NachtlichtCore/ConfigStore.swift      (modify) decode v1 via migration
Sources/NachtlichtCore/Solar.swift            NOAA sunrise/sunset
Sources/NachtlichtCore/Schedule.swift         profile timeline, interpolation, ScheduleTarget
Sources/NachtlichtCore/AppState.swift         (modify) automatic mode, override, status, events
Sources/NachtlichtPlatform/SystemEvents.swift wake/session/display/clock observation
Sources/NachtlichtPlatform/GammaTableOutput.swift (modify) invalidate(), reloadDisplays() on protocol
Sources/NachtlichtPlatform/LaunchAtLogin.swift
Sources/NachtlichtPlatform/LocationProvider.swift
Sources/NachtlichtUI/AppModel.swift           (modify) animator, system events, schedule timer
Sources/NachtlichtUI/PopoverView.swift        (modify) Auto/Manual, status, resume
Sources/NachtlichtUI/Settings/*.swift         ScheduleSettingsView, LocationSettingsView, GeneralSettingsView
Resources/Info.plist.template, Resources/Nachtlicht.entitlements (modify) location usage
docs/decisions/0002-schedule-semantics.md, docs/manual-verification.md, README.md
```

---

### Task 1: Schedule config types and v1→v2 migration

**Files:** Create `ScheduleConfig.swift` and `ConfigMigration.swift`. Modify `Config.swift` and `ConfigStore.swift`. Test `Tests/NachtlichtCoreTests/ConfigMigrationTests.swift`; update `ConfigStoreTests` where the defaults changed.

**Interfaces — produces (`public`, all `Codable, Equatable, Sendable`):**
- `enum ProfileKind: String, CaseIterable { case morning, day, evening, night }`. Cyclic order as listed.
- `enum Anchor { case sunrise(offsetMinutes: Int), sunset(offsetMinutes: Int), clock(TimeOfDay), bedtime(offsetMinutes: Int), wake(offsetMinutes: Int) }`
- `struct TimeOfDay { var hour: Int; var minute: Int }`. Initialising clamps hour to 0…23 and minute to 0…59.
- `struct GeoLocation { var latitude: Double; var longitude: Double }`. Initialising clamps to ±90 and ±180, and maps non-finite values to 0.
- `struct ProfileSettings { var adjustment: DisplayAdjustment; var start: Anchor; var transitionMinutes: Int }`. Transition is clamped to 0…240.
- `struct ScheduleConfig { var morning, day, evening, night: ProfileSettings; var bedtime: TimeOfDay; var wake: TimeOfDay; var location: GeoLocation?; subscript(kind: ProfileKind) -> ProfileSettings { get set }; static let defaults }`
- `enum OverrideExpiry { case nextProfileChange, afterMinutes(Int), never }`
- `struct ManualOverride { var adjustment: DisplayAdjustment; var expiresAt: Date? }`
- `NachtlichtConfig`: `currentSchemaVersion = 2`; new fields `automatic: Bool`, `schedule: ScheduleConfig`, `override: ManualOverride?`, `overrideExpiry: OverrideExpiry`. Existing fields are unchanged.
- `enum ConfigMigration { static func migrate(data: Data, fromVersion: Int) -> NachtlichtConfig? }`

**Defaults:**

| Field | Value |
|---|---|
| automatic | true |
| overrideExpiry | .nextProfileChange |
| morning | `.wake(offsetMinutes: 0)`, (4500 K, deepRed 0, brightness 0.9), transition 30 |
| day | `.sunrise(offsetMinutes: 0)`, (6500, 0, 1.0), transition 60 |
| evening | `.sunset(offsetMinutes: 0)`, (3400, 0, 0.9), transition 60 |
| night | `.bedtime(offsetMinutes: -60)`, (1900, 0, 0.6), transition 45 |
| bedtime / wake | 23:00 / 07:00 |
| location | nil |

**Migration:** a v1 file becomes v2 with `automatic = false`, so the owner's manual values keep applying. `manual`, `safetyFloor`, `disabledUntil` and `disabledIndefinitely` are copied, and the schedule takes its defaults.

- [ ] **Step 1: Failing tests:**
  - `migratesOwnersM1File`: the literal JSON from "Already measured" loads with `recovered == false`, `schemaVersion == 2`, `automatic == false`, `manual.kelvin ≈ 1344.372`, brightness ≈ 0.3472, and the same `disabledUntil`.
  - `v2RoundTrip`: a non-default schedule round-trips, with location (52.52, 13.405), evening `.sunset(-45)` and night transition 74.
  - `newerSchemaStillCorrupt`: v3 is backed up and defaults are used, as in M1.
  - `clampsOnInit`: `TimeOfDay(hour: 25, minute: -3)` → (23, 0); `GeoLocation(latitude: 91.7, longitude: .nan)` → (90, 0); transition 300 → 240.
  - `defaultsMatchPlan`: the table above, field by field.
- [ ] **Step 2:** Run `swift test --filter "ConfigMigrationTests|ConfigStoreTests"`. Expected: FAIL.
- [ ] **Step 3:** Implement. `ConfigStore.load` dispatches on `Header.schemaVersion`: 1 → `ConfigMigration`, 2 → decode, anything else → corrupt. A migrated config is **not** written back until the next save.
- [ ] **Step 4:** Run `swift test`. Expected: all pass. The M1 tests that used `.defaults` and need the new defaults are updated, not deleted.
- [ ] **Step 5: Commit** `feat: v2 config with schedule, override and v1 migration`.

---

### Task 2: Solar calculator

**Files:** Create `Sources/NachtlichtCore/Solar.swift` and `Tests/NachtlichtCoreTests/SolarTests.swift`.

**Interfaces — produces:**
- `enum Solar { static func times(on day: Date, at location: GeoLocation, calendar: Calendar) -> (sunrise: Date, sunset: Date)? }`
- `day` is any instant on the local calendar day (`calendar.timeZone`).
- Returns nil for polar day or polar night.
- Uses NOAA's general solar position algorithm with zenith 90.833°.

- [ ] **Step 1: Failing tests** (calendar time zone `Europe/Berlin`, or `Europe/Oslo` for Tromsø):
  - `berlinSummer`: 2026-06-21 sunrise within ±3 min of 04:43 local, sunset within ±3 min of 21:33.
  - `berlinWinter`: 2026-12-21 sunrise ±3 min of 08:16, sunset ±3 min of 15:55.
  - `tromsoPolarNight`: 2026-12-21 → nil.
  - `tromsoMidnightSun`: 2026-06-21 → nil.
  - `dstDayStillLocal`: Berlin 2027-03-28 sunrise lies on 2027-03-28 local and between 06:30 and 07:15 CEST.
  - `sunriseBeforeSunset`: for 12 dates across 2027 in Berlin, sunrise < sunset and both fall on the requested local day.
- [ ] **Step 2:** Run `swift test --filter SolarTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. Compute in UTC from the Julian day, then convert with the calendar. Guard `acos` arguments outside −1…1, which mean polar → nil.
- [ ] **Step 4:** Run `swift test`. Expected: pass.
- [ ] **Step 5: Commit** `feat: local NOAA sunrise/sunset`.

---

### Task 3: Schedule engine

**Files:** Create `Sources/NachtlichtCore/Schedule.swift` and `Tests/NachtlichtCoreTests/ScheduleTests.swift`. Write `docs/decisions/0002-schedule-semantics.md`, about half a page, recording the rules below.

**Interfaces — produces:**
- `struct ScheduleTarget: Equatable, Sendable { var adjustment: DisplayAdjustment; var activeProfile: ProfileKind; var transitioningTo: ProfileKind?; var nextProfile: ProfileKind; var nextTransitionStart: Date; var nextUpdate: Date }`
- `enum Schedule { static func target(at: Date, schedule: ScheduleConfig, calendar: Calendar) -> ScheduleTarget; static let transitionStep: TimeInterval = 15; static let fallbackSunrise = TimeOfDay(7, 0); static let fallbackSunset = TimeOfDay(19, 0) }`
- `func interpolate(_ a: DisplayAdjustment, _ b: DisplayAdjustment, _ t: Double) -> DisplayAdjustment` (mired for kelvin, linear for the rest, t clamped to 0…1)

**Rules (these are the contract):**
1. **Anchors for local day D.** `clock` is that time on D. `sunrise` and `sunset` come from `Solar` and fall back to 07:00 and 19:00 when the location is nil or the place is polar. `wake` is wake time on D. `bedtime` is bedtime on D, or on D+1 if bedtime's time of day is before wake's. Offsets are added after the anchor is resolved. A non-existent local time on a DST day resolves with `.nextTime`.
2. **Order.** For each day, starts are taken in the order morning, day, evening, night and made monotonic: `s_day = max(s_day, s_morning)`, and so on. Then `s_night = min(s_night, s_morning(D+1))`.
3. **Collapsing.** A profile whose start equals the next profile's start is dropped for that day. The later profile wins.
4. **Transitions (owner decision: start at the anchor, like f.lux).** The fade into profile P runs over `[s_P, e_P]` with `e_P = min(s_P + T_P, s_next)`, where next is the following remaining profile (possibly on D+1). The value is constant outside fades.
5. **Value.** Let P be the last remaining profile with `s_P ≤ t`. If `t < e_P` the value is `interpolate(prev, P, (t − s_P)/(e_P − s_P))`; otherwise it is P's. A zero-length transition is a step at s_P.
6. **Next update.** Inside a fade, `nextUpdate = min(t + 15 s, e_P)`. Otherwise it is `s_next`, which may be on D+1.
7. **Status.** Inside the fade into P: `activeProfile = prev`, `transitioningTo = P`. Otherwise `activeProfile = P`, `transitioningTo = nil`. `nextProfile` and `nextTransitionStart` are the next profile with start > t and its start.

- [ ] **Step 1: Failing tests.** Berlin calendar; location Berlin unless noted; defaults unless noted:
  - `winterDayValues`: 2026-12-21 12:00 → day profile (6500 K), no transition. 20:00 → evening (3400 K). 23:30 → night (1900 K, brightness 0.6).
  - `transitionMidpointInMired`: evening→night fade (night start 22:00 = bedtime 23:00 − 60, T 45, so 22:00–22:45), at 22:22:30 → kelvin = 1e6 / ((1e6/3400 + 1e6/1900)/2) ≈ 2437.7 (±0.5); brightness 0.75; `activeProfile == .evening`, `transitioningTo == .night`; `nextUpdate == t + 15 s`.
  - `summerMorningCollapses` (Review Focus 1): Berlin 2026-06-21. Day's raw start ≈04:43 (sunrise) is earlier than morning's 07:00, so day is clamped to 07:00 and morning is dropped. At 06:59 the value is night's (never morning), at 07:30 it is mid night→day fade, at 08:00 it is 6500 K; between 05:00 and 09:00 no 15 s step changes more than 40 mired.
  - `noLocationFallback` (Review Focus 3): location nil → day start 07:00 (fallback sunrise; equals wake, so morning collapses), evening start 19:00.
  - `polarFallback`: Tromsø 2026-12-21 → day start 07:00 local, evening 19:00.
  - `dstSpringForward` and `dstFallBack` (Review Focus 2): sample every 15 min across 2027-03-27 12:00 → 2027-03-29 12:00, and likewise around 2027-10-31. Each profile appears exactly once per local day, and the value never jumps by more than the largest profile difference within one sample, except at real profile starts with transition 0 (none in the defaults).
  - `timeZoneChange`: location nil; the instant 2026-12-21 23:00 Berlin with a Berlin calendar → night (fade ended 22:45); with an `America/New_York` calendar (17:00 local) → day.
  - `bedtimeAfterMidnight`: bedtime 00:30, wake 07:30 → night start D 23:30, fade 23:30–00:15. At D 23:00 active evening, no fade; at D 23:45 `transitioningTo == .night`; at D+1 00:20 active night.
  - `nextUpdateWhenStable`: at 12:00 winter, `nextUpdate == nextTransitionStart` == evening start = sunset (≈15:55 ±3 min).
  - `interpolateEnds`: t = 0 gives a, t = 1 gives b, t = 1.7 gives b.
- [ ] **Step 2:** Run `swift test --filter ScheduleTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. Build keyframes for D−1, D and D+1 and find the segment containing t. Keep it a pure function.
- [ ] **Step 4:** Run `swift test`. Expected: pass. **Step 5:** Write the ADR. **Step 6: Commit** `feat: schedule engine with monotonic profile timeline`.

---

### Task 4: App state with automatic mode and overrides

**Files:** Modify `Sources/NachtlichtCore/AppState.swift` and `Tests/NachtlichtCoreTests/AppStateTests.swift`.

**Interfaces:**
- **New `AppEvent` cases:** `setAutomatic(Bool)`, `resumeSchedule`, `setProfile(ProfileKind, ProfileSettings)`, `setBedtime(TimeOfDay)`, `setWake(TimeOfDay)`, `setLocation(GeoLocation?)`, `setOverrideExpiry(OverrideExpiry)`.
- **Changed signatures** (the calendar is now required): `reduce(_:now:calendar:)` as before; `effectiveAdjustment(at:calendar:) -> DisplayAdjustment?` (nil when disabled); `effectiveGains(at:calendar:) -> ChannelGains`; `nextEvaluationDate(after:calendar:) -> Date?`; `status(at:calendar:) -> AppStatus`.
- `enum AppStatus: Equatable, Sendable { case disabled(until: Date?), manual, override(until: Date?), automatic(ScheduleTarget) }`
- **Semantics:**
  - Disable beats override, and override beats the schedule. Manual mode (`automatic == false`) uses `config.manual`, as in M1.
  - In automatic mode, `setKelvin`, `setBrightness` and `setDeepRed` edit the override. If there is none, a new one starts from the current schedule adjustment, with `expiresAt` set from the policy: `.nextProfileChange` → `target.nextTransitionStart`; `.afterMinutes(n)` → now + n; `.never` → nil. Editing an existing override keeps its `expiresAt`.
  - In manual mode these events edit `config.manual`.
  - `setAutomatic(true)` and `resumeSchedule` clear the override; `setAutomatic(false)` also clears it.
  - An expired override (now ≥ expiresAt) is cleared on every reduce.
  - `nextEvaluationDate` = the earliest of `disabledUntil`, `override.expiresAt`, and, when automatic with no override and not disabled, `Schedule.target(...).nextUpdate`. It is nil when disabled indefinitely.

- [ ] **Step 1: Failing tests** (Berlin calendar, winter date, default schedule with Berlin location):
  - `automaticFollowsSchedule`: 12:00 → `effectiveAdjustment.kelvin == 6500`; status `.automatic` with `activeProfile == .day`.
  - `sliderCreatesOverrideUntilNextProfile`: 12:00 setKelvin 2740 → status `.override(until: eveningTransitionStart)`; kelvin 2740; brightness stays the day value 1.0.
  - `overrideExpires`: evaluating at expiresAt → back to `.automatic`.
  - `overrideNeverPolicy` and `overrideAfterMinutes(37)`.
  - `resumeClearsOverride`.
  - `manualModeLikeM1`: setAutomatic(false), then setKelvin 2740 → `config.manual.kelvin == 2740` and no override.
  - `disableBeatsOverride`.
  - `nextEvaluationInsideTransition`: 22:22:30 → nextEvaluationDate == t + 15 s.
  - `floorStillApplies`: an override with brightness 0 → luminance(effectiveGains) ≈ 0.03.
  - All existing M1 AppState tests are kept, using the new signatures (`automatic = false` where they rely on manual values).
- [ ] **Step 2:** Run `swift test --filter AppStateTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. **Step 4:** Run `swift test`. Expected: pass. **Step 5: Commit** `feat: automatic mode with expiring manual overrides`.

---

### Task 5: Platform — system events, display reload, launch at login, location

**Files:** Create `SystemEvents.swift`, `LaunchAtLogin.swift` and `LocationProvider.swift` in `NachtlichtPlatform`. Modify `GammaTableOutput.swift`, `Resources/Info.plist.template` and `Resources/Nachtlicht.entitlements`.

**Interfaces — produces (`@MainActor`):**
- `DisplayOutput` gains `func invalidate()` and `func reloadDisplays()`.
  - `invalidate()` clears `lastApplied`.
  - `reloadDisplays()` restores ColorSync, re-reads the online displays and their base tables (the same guards as init), then invalidates.
- `enum SystemEvent: Sendable { case wake, sessionActive, displaysChanged, clockChanged }`
- `final class SystemEvents { init(handler: @escaping @MainActor (SystemEvent) -> Void) }` observes:
  - **`NSWorkspace.shared.notificationCenter`:** `didWakeNotification` and `screensDidWakeNotification` → `.wake`; `sessionDidBecomeActiveNotification` → `.sessionActive`.
  - **`NotificationCenter.default`:** `NSApplication.didChangeScreenParametersNotification` → `.displaysChanged`; `.NSSystemClockDidChange`, `.NSSystemTimeZoneDidChange` and `.NSCalendarDayChanged` → `.clockChanged`.
  - Observers are removed in deinit. The caller retains the object.
- `enum LaunchAtLogin { static var status: Status; static func setEnabled(_ on: Bool) throws }` with `enum Status { case enabled, disabled, requiresApproval, unavailable }`, mapped from `SMAppService.mainApp.status`.
- `final class LocationProvider { func requestOnce() async throws -> GeoLocation }`. One-shot `CLLocationManager` lookup. The result is rounded to 2 decimals for privacy. It throws on denial, failure or a 30 s timeout.
- **Bundle and entitlements:**
  - Info.plist template gains `NSLocationUsageDescription` and `NSLocationWhenInUseUsageDescription`: "Nachtlicht uses your approximate location once to compute sunrise and sunset. It never leaves your Mac."
  - The entitlements file gains `com.apple.security.personal-information.location`.

There are no automated tests: these wrap system services, and the hard rule forbids running them. Verification is the manual checklist (Task 8).

- [ ] **Step 1:** Implement. **Step 2:** `swift build` with 0 warnings; `swift test` green; `scripts/build-app.sh` and `--flavour extended` succeed, and `plutil -lint` passes on both built Info.plists. **Step 3: Commit** `feat: system events, display reload, launch at login, location lookup`.

---

### Task 6: App model — schedule timer, animation, system events

**Files:** Modify `Sources/NachtlichtUI/AppModel.swift` and `Tests/NachtlichtUITests/AppModelTests.swift`.

**Interfaces:**
- `AppModel.init(store:output:clock:calendar:startDisabled:animationDuration: TimeInterval = 0.6)`. Tests pass 0.
- `func handle(_ event: SystemEvent)`:
  - `.displaysChanged` → `output.reloadDisplays()`;
  - `.wake` and `.sessionActive` → `output.invalidate()`;
  - `.clockChanged` → nothing extra;
  - then always re-evaluate and apply **without animation**. For `.wake` also schedule one extra re-apply after 2 s (`output.invalidate()` + apply).
- **Animated:** `setDeepRed`, `enable`, `disable`, `resumeSchedule`, `setAutomatic`, and an `.evaluate` that changed the `AppStatus` case (expiry).
  - Animation interpolates `ChannelGains` linearly from the last applied gains to the target over `animationDuration`, with a repeating timer at 1/30 s that is cancelled at the end.
  - A new animation replaces a running one, starting from the current intermediate gains.
- **Not animated:** sliders, `setSafetyFloor`, profile/schedule edits (live preview), `emergencyReset` (immediate `restoreAll`, as in M1), `.evaluate` steps inside a transition.
- `public var status: AppStatus { get }` — computed from `state.status(at: clock(), calendar:)`. The popover reads it; the timer firing triggers a refresh because `.evaluate` mutates observed state (add an observed `lastEvaluated: Date` that updates on evaluate).
- `public var displayedAdjustment: DisplayAdjustment` — the effective adjustment, or the current values when disabled, for the sliders.
- `makeLive()` passes `Calendar.autoupdatingCurrent`, creates and retains `SystemEvents { model.handle($0) }` after the hotkey and before `start()`, and keeps the M1 order otherwise.

- [ ] **Step 1: Failing tests** (`FakeOutput` gains `invalidateCalls` and `reloadCalls`; clock injected; Berlin calendar):
  - `wakeAppliesCurrentImmediately` (Review Focus 4): automatic mode, clock 12:00 → apply. Set the clock to 23:30 and `handle(.wake)` → `invalidateCalls == 1`, and the last applied gains equal the night gains at once, with no intermediate frames (animationDuration 0.6 here, which proves no animation is used).
  - `displaysChangedReloads`: `handle(.displaysChanged)` → `reloadCalls == 1`, then apply.
  - `toggleAnimates`: animationDuration 0.6, setDeepRed(true) → the first applied gains are not yet the final ones. After running the main run loop for 0.8 s the last gains equal the target, and no animation timer is active afterwards (internal `isAnimating == false`).
  - `sliderDoesNotAnimate`: setKelvin → a single apply of the final value.
  - `timerArmedForTransition`: at 22:22:30 → `scheduledEvaluation == t + 15 s`; at 12:00 → the evening start (sunset).
  - Existing M1 model tests are updated to the new init (animationDuration 0) and stay green.
- [ ] **Step 2:** Run `swift test --filter AppModelTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. **Step 4:** `swift test` and `swift build` with 0 warnings. **Step 5: Commit** `feat: schedule-driven model with animated jumps and system-event re-apply`.

---

### Task 7: UI — popover status, schedule, location and general settings

**Files:** Modify `PopoverView.swift` and `NachtlichtScene.swift`. Replace `SettingsView.swift` with `Settings/GeneralSettingsView.swift`, `Settings/ScheduleSettingsView.swift`, `Settings/LocationSettingsView.swift`, and a `TabView` in `SettingsView.swift`.

**Behaviour:**
- **Popover:**
  - An "Automatic" toggle (`setAutomatic`).
  - A status line:
    - `.automatic`: "Day · Evening at 15:53", or "Evening → Night" while fading.
    - `.override`: "Manual until 15:53" plus a "Resume schedule" button; "Manual" with no time for `.never`.
    - `.manual`: "Manual".
    - `.disabled`: as in M1.
  - The sliders show `displayedAdjustment`.
  - The deep red toggle maps to deepRed ≥ 0.5.
  - The M1 hint, emergency warning and Disable menu stay as they are.
- **Schedule tab:**
  - Bedtime and wake `DatePicker`s (hour and minute).
  - For each profile, in cyclic order:
    - an anchor picker (Sunrise, Sunset, Time, Bedtime, Wake time);
    - an offset stepper (−180…180 min, step 5), or a time picker for Time;
    - a transition stepper (0…240, step 5);
    - temperature, brightness and deep red (0–100 %) sliders.
  - Edits send `setProfile`, which applies live.
  - Under each anchor, a caption with today's resolved start time from `Schedule.target`-based helpers.
- **Location tab:**
  - Latitude and longitude text fields, validated −90…90 and −180…180, with an inline error.
  - "Use current location", which calls `LocationProvider.requestOnce()` and shows errors inline.
  - "Clear".
  - A caption with today's sunrise and sunset, or "Using 07:00 / 19:00 (no location)" / "(polar day/night)".
- **General tab:**
  - "Launch at login" toggle bound to `LaunchAtLogin`, showing "Needs approval in System Settings → General → Login Items" when that is the status.
  - An "Manual changes last" picker: until the next profile, 1 hour, 3 hours, until I resume. These map to `.nextProfileChange`, `.afterMinutes(60)`, `.afterMinutes(180)` and `.never`.
  - The M1 safety floor and reset controls.
- **Accessibility:** every control has an accessibility label. Times are formatted with the user's locale (`Date.FormatStyle`).

- [ ] **Step 1:** Implement. **Step 2:** `swift build` with 0 warnings, `swift test` green, and both flavours build. **Step 3: Commit** `feat: schedule, location and general settings; automatic status in popover`.

---

### Task 8: Docs and manual verification for M2

**Files:** `docs/manual-verification.md` (add an M2 section and remove the M1 "known limitation" note, since it is now fixed), `README.md`, `docs/decisions/0002-schedule-semantics.md` (check it matches the final code).

- [ ] **Step 1: M2 checklist**, each item with its expected result:
  - first launch after M1 → manual mode with the previous values (migration), and `config.json` becomes schemaVersion 2 after the first change;
  - switch Automatic on → the current profile is applied with a short fade;
  - set the location manually → sunrise and sunset captions are plausible;
  - "Use current location" → permission prompt, then coordinates are filled in;
  - set evening to start in 2 minutes with transition 1 → a visible smooth transition, with no stepping visible;
  - slider while automatic → "Manual until …", and Resume returns to the schedule with a fade;
  - sleep the Mac for 1 minute, then wake → the tint is present right after wake;
  - lock and unlock → the tint is present;
  - change the time zone in System Settings → the profile updates;
  - Launch at login on, log out and in → the app starts with the right profile;
  - CPU stays at 0.0 % in a stable period, and the timer fires only every 15 s inside a transition (Activity Monitor "Idle Wake Ups").
- [ ] **Step 2:** Update the README: schedule, overrides, location privacy note, launch at login.
- [ ] **Step 3: Commit** `docs: M2 manual verification, README and schedule ADR`.
