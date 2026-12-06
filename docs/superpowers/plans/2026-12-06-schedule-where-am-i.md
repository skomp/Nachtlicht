# Schedule Where-Am-I Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Today strip and profile state in Settings > Schedule; live edits for the on-screen profile; a visible, counting-down preview banner.

**Architecture:** Pure helpers in `Sources/NachtlichtUI/ScheduleStrip.swift` (samples, header and banner text, which profiles are on screen); `AppModel` gains `previewEndsAt` and `editedProfileLook(_:)`; `ScheduleSettingsView` draws the strip, headers and banner.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-06-schedule-where-am-i-design.md`

## Global Constraints

- Strip samples: every 300 s from local midnight to the next local midnight (DST days have 23/25 h), fraction = elapsed / day length, adjustment = `Schedule.target(at:).adjustment`.
- "On screen" = `status` is `.automatic(target)` and kind ∈ {target.activeProfile, target.transitioningTo}.
- Banner copy: "Previewing \(kind.title). Back to the current look in \(n) s." Button: "Stop preview".
- Header copy: "\(title) · active now", "\(title) · fading in", "\(title) · fading out", "\(title) · previewing" (previewing wins).
- Never `--install`, never launch, no real gamma/hotkey APIs.

## Review Focus

1. Manual override in force + editing the active profile → preview (owner's option b), not live (Task 2 test).
2. Preview of Night running + edit Evening while Evening is on screen → preview ends, edit is live (Task 2 test).
3. Fade in progress: editing either the leaving or the arriving profile is live (Task 1 test).
4. DST day: strip covers 23 h / 25 h without a gap or overlap (Task 1 test).
5. Countdown reaches 0 and the banner disappears when the preview ends (Task 2 test via `previewEndsAt == nil`).

---

### Task 1: Pure helpers

**Files:** Create `Sources/NachtlichtUI/ScheduleStrip.swift`; Test `Tests/NachtlichtUITests/ScheduleStripTests.swift`.

**Produces:** `func stripSamples(on day: Date, schedule: ScheduleConfig, calendar: Calendar, step: TimeInterval = 300) -> [(fraction: Double, adjustment: DisplayAdjustment)]`; `func profilesOnScreen(_ status: AppStatus) -> Set<ProfileKind>`; `func profileHeader(_ kind: ProfileKind, target: ScheduleTarget, previewing: ProfileKind?) -> String`; `func previewBannerText(_ kind: ProfileKind, secondsLeft: Int) -> String`; `func stripAccessibilityLabel(starts:calendar:locale:) -> String`.

- [ ] Tests: samples start at 0 and end at 1; 288 + 1 samples on a normal day, 276 + 1 / 300 + 1 on DST days; a sample at 22:30 equals `Schedule.target(at: 22:30)`; `profilesOnScreen` for steady, fading, override, disabled; header strings incl. previewing precedence; banner copy.
- [ ] Watch fail, implement, pass, commit `feat: schedule strip helpers`.

### Task 2: Model and view

**Files:** Modify `AppModel.swift`, `ExtendedControllers.swift` (exit), `Settings/ScheduleSettingsView.swift`, `README.md`, `docs/accessibility.md`, `docs/manual-verification.md`; Test `Tests/NachtlichtUITests/SchedulePreviewTests.swift`.

**Produces:** `public private(set) var previewEndsAt: Date?` (set by `previewProfile`, nil whenever the preview ends); `func editedProfileLook(_ kind: ProfileKind)` (live → `endPreview()`; else `previewProfile(kind)`).

- [ ] Tests: `editingOnScreenProfileIsLive` (no preview, no timer, screen shows the edit); `editingOnScreenProfileEndsOtherPreview`; `editingUnderOverrideStillPreviews`; `previewEndsAtFollowsPreview` (set to now+6, moves on re-arm, nil after end, reset and exit).
- [ ] Watch fail, implement, view (strip in a `TimelineView` refreshing every 60 s; banner in a `TimelineView` every 1 s), docs, checklist items 86–88; pass, commit `feat: where am I in the schedule; live edits; visible preview`.
