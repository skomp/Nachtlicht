# Popover redesign (Control Center style) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the menu bar popover in Control Center style, as specified, without changing any behaviour except the "Automatic" → "Follow schedule" rename and the header switch.

**Architecture:** `PopoverView` is rebuilt from three new small SwiftUI components in a new file; all texts come from pure functions in `StatusText.swift` so they are unit-tested. The model (`AppModel`, `AppState`) is unchanged; every control sends the same `AppEvent` as today.

**Tech Stack:** Swift 6.2, SwiftUI `MenuBarExtra(.window)`, macOS 26, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-07-popover-redesign-design.md` (read fully; it lists every row). Mockup to match by eye: `.superpowers/brainstorm/94974-1796659326/content/popover-final.html` in the main checkout `/Users/robert/src/github.com/skomp/Nachtlicht` (open it in a browser or read the HTML; it is git-ignored, so it is not in your worktree).

**Out of scope:** the "Other lights" section (keyboard, MagSafe): it does not exist yet; leave no placeholder. Settings window sliders stay standard.

## Global Constraints

- `swift build --build-tests -Xswiftc -warnings-as-errors` clean; `bash scripts/ci-check.sh` exits 0.
- Popover width 300 pt (today 280).
- All buttons/pills grey (secondary background), never accent-blue. Blue only for switch "on" and slider fill (system defaults).
- Copy, verbatim: "Follow schedule", "Resume", "Keep these values?", "Save to <Phase>", "Turn off for", "15 minutes", "1 hour", "Until tomorrow", "Settings…", "Quit Nachtlicht", "Paused by your changes until <time>", "Paused by your changes" (no expiry), "Off", "Off until <time>", "Screen", "Screen · changes apply when on", "Emergency shortcut unavailable".

## Already measured — do not re-derive

| Fact | Where |
|---|---|
| Today's popover: status line, Automatic toggle, Resume schedule button (only `case .override`), Display picker (`online.count > 1 && !syncDisplays`), "Changes apply when enabled" (disabled), three sliders with `spokenKelvin` / `spokenBrightness(_:effective:)` / `spokenPercent` accessibility values, floor-limited brightness text, shortcut warning (`hotKeyAttempted && !hotKeyRegistered`), Enable / Disable menu (15 min, 1 h, until tomorrow, indefinitely), Settings… (`openSettings(); NSApp.activate()`), Quit. | `Sources/NachtlichtUI/PopoverView.swift` |
| `statusLine(for:calendar:locale:)` and its tests. | `Sources/NachtlichtUI/StatusText.swift`, `Tests/NachtlichtUITests/StatusTextTests.swift` |
| "Automatic is off, so the schedule is not applied." is asserted. | `Sources/NachtlichtUI/ScheduleStrip.swift:117`, `Tests/NachtlichtUITests/ScheduleStripTests.swift:93` |
| `AppModel.nowProfile`, `keepableAdjustment`, `displayedAdjustment`, event `.saveCurrentToProfile(ProfileKind)`, and `sameAtDisplayedPrecision(_:_:)` exist on main. | `AppModel.swift`, `Settings/ScheduleSettingsView.swift` |
| `MenuBarExtra { PopoverView(model:) }.menuBarExtraStyle(.window)` | `Sources/NachtlichtUI/NachtlichtScene.swift` |
| Baseline at the dispatch commit: `swift test` 218 + 4 + 191 = 413. | |

## Review Focus

1. Disabled with a timer: header switch shows off, header line "Off until 22:15"; switching on sends `.enable`; switching off while on sends `.disable(.indefinitely)`.
2. Override without expiry (`OverrideExpiry.never`): "Paused by your changes" without a time.
3. Exception app in front: header line keeps today's "Paused while <App> is in front"; no Resume card line (status is not `.override`).
4. Floor-limited brightness: the slider's value text shows both values (see Task 1) and the spoken value is unchanged.
5. Save to <Phase>: visible only when `status` is `.override` **and** `keepableAdjustment` differs from `schedule[nowProfile]` at displayed precision; it sends `.saveCurrentToProfile(nowProfile)`.

---

### Task 1: Texts as pure functions

**Files:** Modify `Sources/NachtlichtUI/StatusText.swift`, `Sources/NachtlichtUI/ScheduleStrip.swift`; Test `Tests/NachtlichtUITests/StatusTextTests.swift`, `Tests/NachtlichtUITests/ScheduleStripTests.swift`.

**Produces:**
- `func popoverHeaderLine(for status: AppStatus, target: ScheduleTarget, calendar: Calendar, locale: Locale) -> String` — `.disabled(nil)` → "Off"; `.disabled(t)` → "Off until <time>"; `.exception` → as `statusLine`; `.manual` → "Manual"; `.override` and `.automatic` → the schedule phase from `target`: "Day → Evening" in a fade, else "Night".
- `func pausedLine(until: Date?, calendar: Calendar, locale: Locale) -> String` — "Paused by your changes until <time>" / "Paused by your changes".
- `func sliderValueText(brightness: Double, effective: Double) -> String` — "75 %" normally; when floor-limited (`effective > brightness + 0.0005`, today's rule) "75 % · floor 60 %".
- ScheduleStrip text becomes "Follow schedule is off, so the schedule is not applied."

- [ ] Step 1: failing tests for each case above (Review Focus 1–4 texts), plus the updated strip sentence. Use times like 22:15 with the existing test calendar/locale helpers.
- [ ] Step 2: `swift test --filter StatusTextTests` / `ScheduleStripTests` fail.
- [ ] Step 3: implement.
- [ ] Step 4: `swift test` passes.
- [ ] Step 5: commit `feat: popover texts for the Control Center layout`.

### Task 2: Components

**Files:** Create `Sources/NachtlichtUI/PopoverComponents.swift`.

**Produces (internal):**
- `struct ControlSlider: View` — `init(value: Binding<Double>, in range: ClosedRange<Double>, systemImage: String, valueText: String, accessibilityLabel: String, accessibilityValue: String)`. A capsule about 24–26 pt high, filled from the left to the value; the SF Symbol inside at the left, `valueText` inside at the right. Drag anywhere to set; `.accessibilityAdjustableAction` steps by 1/20 of the range; arrow keys when focused. Colours from the system (`.quaternary` track, a light fill), legible in light and dark mode.
- `struct SwitchRow: View` — label and a `Toggle` with `.toggleStyle(.switch)`, optional `detail` view below (used for the Paused line + Resume pill).
- `struct MenuRow: View` — full-width button: title left, optional shortcut text or "›" right, hover highlight (rounded, subtle, like a menu item) via `.onHover`.
- `struct PillButton: View` — grey capsule-ish button (secondary fill), never accent.

Symbols: temperature `thermometer.sun` (or `sun.max`), brightness `sun.min`, deep red `circle.fill` tinted red. Pick and say which in the report.

- [ ] Step 1: write them; no unit tests (pure views). `swift build -Xswiftc -warnings-as-errors` clean.
- [ ] Step 2: commit `feat: Control Center style popover components`.

### Task 3: The new PopoverView

**Files:** Modify `Sources/NachtlichtUI/PopoverView.swift`.

Layout and conditions exactly as the spec's "Goals" 1–7 (skip 5, Other lights). Events: header switch on → `.enable`, off → `.disable(.indefinitely)`; Follow schedule → `.setAutomatic`; Resume → `.resumeSchedule`; Display › → a `Menu` of display names sending `.selectDisplay`; sliders → `.setKelvin` / `.setBrightness` / `.setDeepRed`; Save → `.saveCurrentToProfile(model.nowProfile)` with the Review Focus 5 condition; Turn off for › → `Menu` with `.disable(.minutes(15))`, `.disable(.minutes(60))`, `.disable(.untilTomorrow)`; Settings… ⌘, (`.keyboardShortcut(",")`), Quit Nachtlicht ⌘Q (`.keyboardShortcut("q")`). While disabled: the Screen sliders dimmed (`.opacity`), still enabled, heading "Screen · changes apply when on". Keep the recovery notice (yellow-tinted box with Dismiss) and the shortcut warning. Keep every accessibility label from today, renaming "Automatic" to "Follow schedule".

- [ ] Step 1: implement. `bash scripts/ci-check.sh` exits 0.
- [ ] Step 2: `bash scripts/build-app.sh --flavour extended` (do not launch; the owner looks at it).
- [ ] Step 3: commit `feat: popover in Control Center style`.

### Task 4: Docs

**Files:** `README.md` (popover screenshot alt text and any "Automatic" wording → "Follow schedule"; describe the header switch and "Turn off for"), `docs/accessibility.md` if it names popover controls.

- [ ] Step 1: update; `bash scripts/ci-check.sh` exits 0.
- [ ] Step 2: commit `docs: popover redesign`.
