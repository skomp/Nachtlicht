# Schedule Preview Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Preview an edited schedule profile on screen until 6 s after the last slider change; General tab first.

**Architecture:** A runtime-only `AppState.preview: ProfileKind?`, read only in `effectiveGains(for:at:calendar:)`. Reducer events start and end it. `AppModel` arms a one-shot 6 s timer on its `scheduler` and applies with the existing jump animation.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-06-schedule-preview-design.md`

## Global Constraints

- Preview duration: 6 s after the last `previewProfile` call.
- `preview` is runtime state: never encoded, never saved, not part of `config`.
- Only `effectiveGains(for:at:calendar:)` reads `preview`. `effectiveAdjustment(...)`, the status, the popover sliders, `isDisabled` and the backlight pin rule ignore it.
- During a preview an excluded display stays neutral. Every other display gets `config.schedule[kind].adjustment` (per-display overrides, disable and exception apps are ignored), then the ambient factor and backlight compensation as today, then the safety floor.
- Entering, switching or leaving a preview applies with `ApplyMode.animated`; a repeated start for the same profile uses `.followAnimation` (gains change only through the edited profile, as `.setProfile` already applied them).
- `swift build --build-tests -Xswiftc -warnings-as-errors` clean; `swift test` green.
- Never `--install`, never launch the app, never touch real gamma/hotkey/overlay/private APIs (tests use fakes).

## Review Focus

1. Settings closed during a preview → the preview ends at once (`SettingsView.onDisappear` calls `model.endPreview()`; Task 2 tests `endPreview`).
2. Emergency reset during a preview → preview cleared, timer cancelled (Task 1 reducer test; Task 2 model test).
3. Preview while disabled with flicker reduction on → backlight pin does not start (Task 2 test).
4. Editing another profile during a preview → switches to it and restarts the 6 s (Task 2 test).
5. Quit during a preview → `prepareForExit()` cancels the timer (Task 2 test).

---

### Task 1: Core preview state

**Files:** Modify `Sources/NachtlichtCore/AppState.swift`; Test `Tests/NachtlichtCoreTests/PreviewStateTests.swift` (new).

**Interfaces — Produces:** `public var preview: ProfileKind?` on `AppState` (init parameter, default nil); `AppEvent.startPreview(ProfileKind)`, `AppEvent.endPreview`.

- [ ] Step 1 — failing tests:
  - `previewShowsProfileWhileDisabled`: disabled indefinitely, `.startPreview(.evening)` → `effectiveGains(for: key)` equals `gains(for: schedule.evening.adjustment, floor: safetyFloor)`; `effectiveAdjustment(for: key)` still nil.
  - `previewShowsProfileDuringException`: exception app in front → same as above.
  - `previewKeepsExcludedDisplayNeutral`: excluded display → `.identity`.
  - `previewAppliesAmbientFactor`: ambient on, factor 0.74 → brightness scaled by 0.74 before the floor.
  - `endPreviewRestores`: after `.endPreview`, gains equal the gains before the preview.
  - `emergencyResetClearsPreview`: `.emergencyReset` → `preview == nil`.
  - `previewNeverTouchesConfig`: `config` equal before and after start/end.
- [ ] Step 2 — `swift test --filter PreviewStateTests`: FAIL (no `startPreview`).
- [ ] Step 3 — implement: reducer sets/clears `preview`; `.emergencyReset` also clears it; `effectiveGains(for:)` uses the profile when `preview` is set and the display is not excluded.
- [ ] Step 4 — `swift test`: PASS. Commit `feat: runtime profile preview in AppState`.

### Task 2: Preview timer, Schedule sliders, tab order

**Files:** Modify `Sources/NachtlichtUI/AppModel.swift`, `Sources/NachtlichtUI/Settings/ScheduleSettingsView.swift`, `Sources/NachtlichtUI/SettingsView.swift`, `README.md`; Test `Tests/NachtlichtUITests/SchedulePreviewTests.swift` (new; reuse `FakeScheduler` from `ExtendedControllerTests.swift`).

**Interfaces — Consumes:** Task 1. **Produces:** `static let previewDuration: TimeInterval = 6`; `func previewProfile(_ kind: ProfileKind)` (sends `.startPreview`, cancels and re-arms the one-shot timer whose action calls `endPreview()`); `func endPreview()` (cancels the timer; sends `.endPreview` only if a preview is on).

- [ ] Step 1 — failing tests:
  - `previewEndsSixSecondsAfterLastChange`: preview evening; advance 4 s; preview evening; advance 4 s → still `.evening`; advance 2.1 s → nil.
  - `switchingProfileRestartsPreview`: evening, then night after 3 s → `.night`; ends 6 s after the night call.
  - `emergencyResetCancelsPreviewTimer`: no armed preview timer afterwards; advancing 6 s sends nothing.
  - `prepareForExitEndsPreview`; `endPreviewIsIdempotent`.
  - `previewWhileDisabledDoesNotPin`: backlight rig, flicker on, disabled → `previewProfile(.night)` → no backlight level change.
- [ ] Step 2 — `swift test --filter SchedulePreviewTests`: FAIL.
- [ ] Step 3 — implement. `send`: `.startPreview` → `.animated` if `preview` changed else `.followAnimation`; `.endPreview` → `.animated`; `.emergencyReset` and `prepareForExit()` cancel the preview timer. The three look sliders call `model.previewProfile(kind)` after `.setProfile`. Tabs: General, Schedule, Location, Displays, Ambient & Backlight, Exceptions, Shortcuts; `.onDisappear { model.endPreview() }`. Caption in the Schedule form: "Moving a profile's sliders shows it on screen for a few seconds." README Schedule section: one sentence.
- [ ] Step 4 — `swift build --build-tests -Xswiftc -warnings-as-errors && swift test`: PASS. Commit `feat: preview a schedule profile while editing it; General tab first`.
