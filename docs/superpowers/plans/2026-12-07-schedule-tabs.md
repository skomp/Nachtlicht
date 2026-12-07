# Schedule tabs and "Use current settings" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings > Schedule shows the four phases as native tabs in one bordered panel, and each tab can take over the hand-made look on screen ("Use current settings").

**Architecture:** The rules live in `NachtlichtCore` (`AppState`): which phase is "now", which look is keepable, and a `.saveCurrentToProfile` event that writes the profile and ends or shortens the override. The UI (`NachtlichtUI`) only reads those and sends the event. SwiftUI `TabView` draws the tabs.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing (`import Testing`, `@Test`, `#expect`).

**Spec:** `docs/superpowers/specs/2026-12-07-schedule-tabs-design.md` (read it; this plan argues from it).

**Outcome note (2026-12-07):** Task 2's `TabView` showed no tab bar inside the form in the real app; commit `b0eb8a6` replaced it with a segmented control on the card's edge (spec, "Approaches"). The plan text below is kept as written.

**Out of scope here:** the popover's "Save to <phase>" button (goal 4 of the spec). It waits for a popover redesign that is still being decided. Do not touch `PopoverView.swift`.

## Global Constraints

- Swift 6 language mode; `swift build --build-tests -Xswiftc -warnings-as-errors` must stay clean.
- `NachtlichtCore` imports only Foundation.
- The quality gate is `bash scripts/ci-check.sh`. Baseline at `e9ef30d`: `swift test` passes 215 + 4 + 177 = 396 tests.
- Copy is fixed by the spec: button **Use current settings**; row text **On screen now: 2200 K · 60 % · 5 %** (kelvin as an integer with " K", percentages rounded, separated by " · ").
- Never copy start, offset or transition. Never copy the ambient-scaled or floor-limited result.

## Already measured — do not re-derive

| Fact | Where |
|---|---|
| `ScheduleTarget` has `activeProfile` (inside a fade: the phase being left), `transitioningTo: ProfileKind?` (the phase faded into), `nextTransitionEnd` (end of the **next** phase's fade, not the current one), `nextUpdate`, `fadeFraction`. No field for the current fade's end. | `Sources/NachtlichtCore/Schedule.swift:4-30` |
| Current fade end is computed locally in `Schedule.target` as `fadeEnd = min(p.start + T_p, next.start)`; a fade is "in progress" when `t < fadeEnd`. | `Schedule.swift:83-84` |
| `reduce` clears expired overrides (global and per display) before every event. | `AppState.swift:98-103` |
| `status` returns `.override` from the selected display's own override (sync off, not excluded), else the global override; `.disabled` and `.exception` win over it; Manual mode returns `.manual`. | `AppState.swift:329-343` |
| A global override can outlive switching sync off; `setSyncDisplays` clears only per-display overrides. | `AppState.swift:~167` |
| `AppModel.displayedAdjustment` = the popover slider values (ignores disabled; sync off: selected display). | `Sources/NachtlichtUI/AppModel.swift:198-209` |
| Test helpers `auto(...)` (automatic, Berlin, `winterNoon` 2026-12-21 12:00) and `state(...)` (manual) exist. | `Tests/NachtlichtCoreTests/AppStateTests.swift:1-35` |
| `.setProfile(kind, settings)` re-inits `ProfileSettings` so clamps apply. | `AppState.swift:119-122` |

## Review Focus

1. Saving mid-fade into the incoming phase must not change the screen at that instant, and after the fade ends the screen must equal the saved values.
2. Sync off with only a **global** override (outlived the switch): the save must shorten/end that global override.
3. Automatic, Nachtlicht disabled (or exception app) with a stored override: nothing keepable, the save is a no-op.
4. Manual mode: the save copies `config.manual` (or, sync off, the selected display's own override) and changes nothing else.
5. An override that expired before the save: no-op (nothing keepable).

Each has a test in Task 1.

---

### Task 1: Core rules for saving the current look

**Files:**
- Modify: `Sources/NachtlichtCore/Schedule.swift` (add `currentFadeEnd` to `ScheduleTarget`, set it in `Schedule.target`)
- Modify: `Sources/NachtlichtCore/AppState.swift`
- Test: `Tests/NachtlichtCoreTests/SaveCurrentTests.swift` (new), `Tests/NachtlichtCoreTests/ScheduleTests.swift` (one test)

**Interfaces — Produces:**
- `ScheduleTarget.currentFadeEnd: Date?` — end of the fade in progress (`fadeEnd` above); `nil` outside a fade. Add it to the memberwise init and every construction site.
- `AppState.nowProfile(at: Date, calendar: Calendar) -> ProfileKind` — `transitioningTo ?? activeProfile` of the schedule target at that date.
- `AppState.keepableAdjustment(at: Date, calendar: Calendar) -> DisplayAdjustment?`
  - Automatic: only when `status(at:calendar:)` is `.override`; returns the supplying override's adjustment: the selected display's own active override (sync off, display not excluded), else the global active override.
  - Manual mode (Automatic off): sync off with a selected display that has its own override → that override's adjustment; else `config.manual`. (Disabled state does not matter in Manual mode — spec: "Manual mode … copies `config.manual`".)
  - Otherwise `nil`.
- `AppEvent.saveCurrentToProfile(ProfileKind)` handled in `reduce`:
  1. `guard let a = keepableAdjustment(at: now, calendar:)` else no-op.
  2. Write `a` as the profile's adjustment, keeping its start and transition (go through the same clamping path as `.setProfile`).
  3. Only in Automatic and only when `kind == nowProfile(at: now)` (computed **before** step 2): if the target's `transitioningTo == kind`, set the supplying override's `expiresAt = min(expiresAt ?? .distantFuture, currentFadeEnd!)`; otherwise remove the supplying override. Other kinds: leave overrides alone. Sync off: only the supplying override is touched, never another display's.

- [ ] **Step 1: Write the failing tests** in `SaveCurrentTests.swift` (use the `auto`/`state` helper pattern from `AppStateTests.swift`; copy the helpers, they are `private`). Use non-binary-fraction values such as kelvin 2730, brightness 0.74, deepRed 0.07.
  - `scheduleTargetCurrentFadeEnd` (in `ScheduleTests.swift`): inside a fade `currentFadeEnd == min(start + transition, next start)` of the incoming phase; outside a fade `nil`.
  - `nowProfileIsIncomingDuringFade`: at Evening start + 20 min (default Evening transition 60 min) `nowProfile == .evening`; at 12:00 `== .day`.
  - `noKeepableWithoutOverride`: automatic, no override → `keepableAdjustment == nil`, and `.saveCurrentToProfile(.day)` leaves `config.schedule` unchanged.
  - `savesOverrideIntoNowPhaseAndEndsIt`: at 12:00 set kelvin 2730 / brightness 0.74 (creates override), save to `.day` → `schedule.day.adjustment` equals the override's values, `config.override == nil`, `effectiveAdjustment` before == after.
  - `midFadeSaveHoldsOverrideUntilFadeEnd`: at Evening start + 20 min create an override, record `effectiveAdjustment(at: now)`, save to `.evening` → `effectiveAdjustment(at: now)` unchanged (Review Focus 1), `config.override?.expiresAt == currentFadeEnd`, and at `currentFadeEnd + 1 s` `effectiveAdjustment == ` the saved values.
  - `saveToOtherPhaseKeepsOverride`: at 12:00 override, save to `.night` → night updated, override unchanged.
  - `startAndTransitionNotCopied`: after a save, `start` and `transitionMinutes` of the profile are unchanged.
  - `syncOffGlobalOverrideIsTheSupplier` (Review Focus 2): global override, then `.setSyncDisplays(false)`, select a display with no own override, save to now phase → global override removed.
  - `syncOffDisplayOverrideOnlyThatDisplay`: two displays, each with its own override, selected A, save → A's override removed, B's unchanged.
  - `disabledAutomaticIsNoOp` (Review Focus 3): override, then `.disable(.indefinitely)`, save → schedule unchanged, override unchanged.
  - `manualModeCopiesManual` (Review Focus 4): manual mode with kelvin 2730, save to `.night` → night has those values, `config.manual` unchanged, no override created.
  - `expiredOverrideIsNoOp` (Review Focus 5): override with `.afterMinutes(1)` expiry, save 2 min later → schedule unchanged.
- [ ] **Step 2: Run** `swift test --filter SaveCurrentTests` and `swift test --filter ScheduleTests` → the new tests fail to compile or fail.
- [ ] **Step 3: Implement** the interfaces above. Reuse the private helpers (`activeOverride`, `activeDisplayOverride`, `editDisplay`); add a private helper that returns which override supplies the look (global or a display key) so steps 1 and 3 agree.
- [ ] **Step 4: Run** `swift test` → all pass (396 + new).
- [ ] **Step 5: Commit** `feat: save the hand-made look into a schedule phase (core)`.

### Task 2: Schedule tabs and the "Use current settings" row

**Files:**
- Modify: `Sources/NachtlichtUI/Settings/ScheduleSettingsView.swift`
- Modify: `Sources/NachtlichtUI/AppModel.swift` (two read-only helpers)
- Test: `Tests/NachtlichtUITests/SettingsHelpersTests.swift`

**Interfaces — Consumes:** Task 1's `nowProfile`, `keepableAdjustment`, `.saveCurrentToProfile`.
**Produces:**
- `func onScreenNowText(_ a: DisplayAdjustment) -> String` (free function in `NachtlichtUI`, next to the existing helpers) → `"On screen now: 2200 K · 60 % · 5 %"`.
- `func sameAtDisplayedPrecision(_ a: DisplayAdjustment, _ b: DisplayAdjustment) -> Bool` — equal when rounded kelvin, rounded brightness percent and rounded deep-red percent all match.
- `AppModel.nowProfile: ProfileKind` and `AppModel.keepableAdjustment: DisplayAdjustment?` (observe `lastEvaluated` like `status` does, use `clock()`).

- [ ] **Step 1: Failing tests** in `SettingsHelpersTests.swift`: `onScreenNowText` for kelvin 2203.6, brightness 0.604, deepRed 0.049 → `"On screen now: 2204 K · 60 % · 5 %"`; `sameAtDisplayedPrecision` true for 0.604 vs 0.596 brightness, false for 0.604 vs 0.594.
- [ ] **Step 2: Run** `swift test --filter SettingsHelpersTests` → fail.
- [ ] **Step 3: Implement the helpers**, then the view:
  - Replace the four stacked profile sections with one `TabView(selection:)` holding one tab per `ProfileKind.allCases`, each tab showing exactly today's rows for that phase (reuse `profileSection`'s content; drop its per-phase heading, the tab names the phase). Tab labels: "Morning", "Day", "Evening", "Night"; the phase equal to `model.nowProfile` gets a marker. Try an SF Symbol dot in the tab label; if `TabView` drops it, use the label text `"Night · now"`.
  - Selection: `@State` initialised to `model.nowProfile` when the view appears; not saved.
  - Last row of each tab: `onScreenNowText(model.displayedAdjustment)` and a **Use current settings** button that sends `.saveCurrentToProfile(kind)`. Disabled when `model.keepableAdjustment == nil` or `sameAtDisplayedPrecision(keepable, schedule[kind].adjustment)`.
  - Keep "Today's schedule", Bedtime/Wake, the explanatory footnote and the preview banner as they are.
- [ ] **Step 4: Run** `swift test` → all pass; `swift build --build-tests -Xswiftc -warnings-as-errors` clean.
- [ ] **Step 5: Look at it.** `bash scripts/build-app.sh` and open `build/Nachtlicht.app`, open Settings > Schedule, take a screenshot (`screencapture -x -l <windowID>` or `screencapture -x <file>`), save it under `/private/tmp/claude-501/s/143868062483/scratchpad/schedule-tabs.png`. If the `TabView` renders badly inside the form (wrong height, clipped rows, double background), do **not** switch to the fallback on your own: report with the screenshot. Quit the app afterwards.
- [ ] **Step 6: Commit** `feat: schedule phases as tabs with "Use current settings"`.

### Task 3: README

**Files:** Modify `README.md` (section "Schedule").

- [ ] **Step 1:** Describe the tabs and the button in the existing tone: Settings > Schedule shows each profile in a tab, the tab on screen now is marked, and **Use current settings** copies temperature, brightness and deep red from a manual override (or Manual mode) into that profile; during a fade, saving into the incoming profile keeps the override until the fade ends. Leave the screenshots alone (the owner retakes them).
- [ ] **Step 2:** `bash scripts/ci-check.sh` → exit 0.
- [ ] **Step 3: Commit** `docs: README for schedule tabs`.
