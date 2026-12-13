# Start the next phase now — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A "Start now" button (and an optional shortcut) that fades the screen into the next schedule phase over that phase's own transition time, then holds it until the schedule shows the same look.

**Architecture:** A new saved value `EarlyStart` in `NachtlichtConfig` that sits between the manual override and the schedule in `AppState`'s resolution order. Its look at `t` is a fade from the look on screen at the click to the phase's live look. A new `AppStatus.earlyStart` case drives the popover. Everything else (evaluation timer, animation, saving) reuses the existing paths.

**Tech Stack:** Swift 6.4, SwiftUI, Swift Testing (`import Testing`, `#expect`), SwiftPM. Run tests with `swift test`.

**Spec:** `docs/superpowers/specs/2026-12-13-start-next-phase-design.md`

## Global Constraints

- Worktree: `/Users/robert/src/github.com/skomp/Nachtlicht/.claude/worktrees/start-next-phase`, branch `feat/start-next-phase`. Never work in the main checkout.
- Commits are signed through 1Password and need the owner's approval. Implementer subagents **stage only**; the main session commits in the foreground.
- No schema bump: `earlyStart` is optional, absent means none (as `manualMagSafeLEDOff` was added).
- Fade length = the started phase's `transitionMinutes` (owner). Never stretched to the phase's scheduled start.
- Expiry = `nextTransitionEnd` of the schedule target at the click (ADR 0002 rule 8).
- Copy: button "Start now" (VoiceOver: "Start <Phase> now"); card line "<Phase> started early" in orange with "Resume"; header "Night → Morning" while fading, "Morning" after; shortcut title "Start next phase", unbound by default.
- Test values must not be binary fractions (use 0.3, 0.69, 2730 K, not 0.5).

## Review Focus

1. Clicked shortly before the next phase, when the phase after it starts soon: the fade must end no later than the expiry (`fadeEnd = min(start + T, expiresAt)`). Test in Task 1.
2. A phase with transition 0: a step, never a NaN adjustment. Test in Task 1.
3. Quit and relaunch during the hold, or sleep through the expiry: a saved early start comes back, an expired one is ignored and then cleared. Tests in Task 1.
4. The shortcut pressed while one already runs, while off, in Manual mode or during an override: nothing happens. Test in Task 1.
5. Clicked in the middle of a scheduled fade (Evening → Night): it starts from the mid-fade look and targets the card's "next" phase. Test in Task 1.

## Measured facts (do not re-derive)

- Berlin, 2026-12-21, defaults + location 52.52/13.405: Night active at 05:30; next is Morning at 07:00 (wake), Morning `transitionMinutes` 30; `nextTransitionEnd` at 05:30 is 07:30 (sunrise is after 08:00, so Day does not cut it). Night look 1900 K / deepRed 0 / brightness 0.6, LED off; Morning 4500 K / 0 / 0.9, LED not off.
- `Tests/NachtlichtCoreTests/SaveCurrentTests.swift` has the `berlin` calendar, `berlinDate(...)` and `auto(...)` helpers to copy.
- `AppStatus` is switched exhaustively in `StatusText.swift` (`statusLine`, `popoverHeaderLine`), `ScheduleStrip.swift` (`profilesOnScreen`, `stripSentence`) and `AppModel.statusCase`. `ScheduleStripView.swift:74` and `PopoverView.swift:111` use `if case .override`.
- `ShortcutAction.allCases` drives the Shortcuts settings list and `HotKeyPlan.make`; `HotKeyCenter.assertCoreConstantsMatchCarbon` only checks actions with defaults.

---

### Task 1: Core — `EarlyStart` state, resolution, status, LED, timer

**Files:**
- Create: `Sources/NachtlichtCore/EarlyStart.swift`
- Modify: `Sources/NachtlichtCore/Config.swift` (field, init param default nil, CodingKeys, decodeIfPresent/encodeIfPresent)
- Modify: `Sources/NachtlichtCore/AppState.swift`
- Test: `Tests/NachtlichtCoreTests/EarlyStartTests.swift`

**Interfaces — Produces:**
```swift
public struct EarlyStart: Codable, Equatable, Sendable {
    public var profile: ProfileKind          // the phase started early
    public var fromProfile: ProfileKind      // the phase that was "now" at the click (transitioningTo ?? activeProfile)
    public var from: DisplayAdjustment       // the global look at the click
    public var fromMagSafeLEDOff: Bool       // the LED value shown at the click
    public var startedAt: Date
    public var fadeEnd: Date                 // min(startedAt + T_profile, expiresAt)
    public var expiresAt: Date               // target.nextTransitionEnd at the click
    public func isActive(at date: Date) -> Bool          // date < expiresAt
    public func adjustment(at date: Date, to look: DisplayAdjustment) -> DisplayAdjustment
        // date >= fadeEnd → look; else interpolate(from, look, (date − startedAt)/(fadeEnd − startedAt))
}
public struct EarlyStartStatus: Equatable, Sendable {
    public var profile: ProfileKind
    public var fromProfile: ProfileKind
    public var fading: Bool                  // date < fadeEnd
    public var until: Date                   // expiresAt
}
// AppStatus gains: case earlyStart(EarlyStartStatus)
// AppEvent gains:  case startNextPhase
// NachtlichtConfig gains: public var earlyStart: EarlyStart?   (JSON key "earlyStart")
```

**Rules for `AppState` (from the spec):**
- `reduce` start: drop `config.earlyStart` when it is not active at `now` (next to the override clearing).
- `.startNextPhase`: acts only when `status(at: now)` is `.automatic(target)` and no early start is stored; otherwise no-op. `look` for the LED: `shownMagSafeLEDOff(at: now)`.
- `clearAllOverrides()` also clears `earlyStart` (covers Resume and Follow schedule on/off).
- `editOverride`, global path, when it **creates** a new override: start it from `globalAdjustment(at: now)` (no longer `target.adjustment`, which ignored the early start) and set `config.earlyStart = nil`. Per-display path unchanged.
- `globalAdjustment`: manual → `config.manual`; then active override; then active early start (`adjustment(at:to: config.schedule[e.profile].adjustment)`, so schedule edits show live); then the schedule.
- `status`: after the two override checks, before `.automatic`: active early start → `.earlyStart(...)`.
- `nowProfile`: an active early start (automatic mode) returns its `profile`.
- `shownMagSafeLEDOff`: after the override LED: active early start → during the fade `fromMagSafeLEDOff || schedule[profile].magSafeLEDOff`, after it `schedule[profile].magSafeLEDOff`.
- `nextEvaluationDate`: automatic with an active early start: if no active global override and not disabled, the candidate is `min(date + 15 s, fadeEnd)` while `date < fadeEnd`, else `expiresAt`; this **replaces** the schedule's `nextUpdate`. If disabled or an override is in front, add `expiresAt` only.

- [ ] **Step 1: Write the failing tests** in `EarlyStartTests.swift` (helpers copied from `SaveCurrentTests.swift`; `at(h, m)` = `berlinDate(2026, 12, 21, h, m)`; `night`/`morning` = `ScheduleConfig.defaults.night/.morning.adjustment`):

```swift
@Test func startsMorningAt0530() throws {
    let s = auto(.startNextPhase, at: at(5, 30))
    let e = try #require(s.config.earlyStart)
    #expect(e.profile == .morning && e.fromProfile == .night)
    #expect(e.from == night && e.fromMagSafeLEDOff == true)
    #expect(e.fadeEnd == at(6, 0) && e.expiresAt == at(7, 30))
}
@Test func fadesOverMorningsOwnTransitionThenHolds() {
    let s = auto(.startNextPhase, at: at(5, 30))
    let mid = s.effectiveAdjustment(at: at(5, 39), calendar: berlin)!
    let want = interpolate(night, morning, 0.3)
    #expect(abs(mid.kelvin - want.kelvin) < 1e-6 && abs(mid.brightness - 0.69) < 1e-9)
    #expect(s.effectiveAdjustment(at: at(6, 30), calendar: berlin) == morning)
}
@Test func statusFadingThenHolding() {
    let s = auto(.startNextPhase, at: at(5, 30))
    #expect(s.status(at: at(5, 39), calendar: berlin)
        == .earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: true, until: at(7, 30))))
    #expect(s.status(at: at(6, 30), calendar: berlin)
        == .earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: false, until: at(7, 30))))
    #expect(s.nowProfile(at: at(5, 39), calendar: berlin) == .morning)
}
@Test func handsOverAtExpiry() {
    var s = auto(.startNextPhase, at: at(5, 30))
    s.reduce(.evaluate, now: at(7, 30), calendar: berlin)
    #expect(s.config.earlyStart == nil)
    guard case .automatic = s.status(at: at(7, 30), calendar: berlin) else { Issue.record("not automatic"); return }
    // An expired one is ignored even before a reduce clears it (relaunch after the expiry):
    let stale = auto(.startNextPhase, at: at(5, 30))
    guard case .automatic = stale.status(at: at(8, 0), calendar: berlin) else { Issue.record("stale shown"); return }
}
@Test func nextEvaluation() {
    let s = auto(.startNextPhase, at: at(5, 30))
    #expect(s.nextEvaluationDate(after: at(5, 39), calendar: berlin) == at(5, 39).addingTimeInterval(15))
    #expect(s.nextEvaluationDate(after: at(5, 59).addingTimeInterval(50), calendar: berlin) == at(6, 0))
    #expect(s.nextEvaluationDate(after: at(6, 30), calendar: berlin) == at(7, 30))
}
@Test func ignoredWhenNotAutomaticNow() {
    #expect(state(.startNextPhase, at: at(5, 30)).config.earlyStart == nil)                     // Manual mode
    #expect(auto(.disable(.indefinitely), .startNextPhase, at: at(5, 30)).config.earlyStart == nil)
    #expect(auto(.setKelvin(2730), .startNextPhase, at: at(5, 30)).config.earlyStart == nil)  // override
    var s = auto(.startNextPhase, at: at(5, 30))
    s.reduce(.startNextPhase, now: at(5, 39), calendar: berlin)
    #expect(s.config.earlyStart?.startedAt == at(5, 30))                                      // already running
}
@Test func resumeAndManualModeClearIt() {
    #expect(auto(.startNextPhase, .resumeSchedule, at: at(5, 30)).config.earlyStart == nil)
    #expect(auto(.startNextPhase, .setAutomatic(false), at: at(5, 30)).config.earlyStart == nil)
}
@Test func sliderDuringFadeBecomesOverrideFromLookOnScreen() {
    var s = auto(.startNextPhase, at: at(5, 30))
    s.reduce(.setKelvin(2730), now: at(5, 39), calendar: berlin)
    #expect(s.config.earlyStart == nil)
    #expect(s.config.override?.adjustment.kelvin == 2730)
    #expect(abs((s.config.override?.adjustment.brightness ?? 0) - 0.69) < 1e-9)
    #expect(s.config.override?.expiresAt == at(7, 30))
}
@Test func magSafeLEDFollowsFadeRule() {
    let s = auto(.startNextPhase, at: at(5, 30))
    #expect(s.magSafeLEDOff(at: at(5, 39), calendar: berlin) == true)
    #expect(s.magSafeLEDOff(at: at(6, 30), calendar: berlin) == false)
}
@Test func zeroTransitionIsAStep() {
    var s = auto(at: at(5, 30))
    var m = s.config.schedule.morning; m.transitionMinutes = 0
    s.reduce(.setProfile(.morning, m), now: at(5, 30), calendar: berlin)
    s.reduce(.startNextPhase, now: at(5, 30), calendar: berlin)
    #expect(s.config.earlyStart?.fadeEnd == at(5, 30))
    #expect(s.effectiveAdjustment(at: at(5, 30), calendar: berlin) == morning)
}
@Test func fadeNeverOutlastsExpiry() {
    var s = auto(at: at(6, 50))
    var d = s.config.schedule.day; d.start = .clock(TimeOfDay(hour: 7, minute: 10))
    s.reduce(.setProfile(.day, d), now: at(6, 50), calendar: berlin)
    s.reduce(.startNextPhase, now: at(6, 50), calendar: berlin)
    #expect(s.config.earlyStart?.expiresAt == at(7, 10) && s.config.earlyStart?.fadeEnd == at(7, 10))
}
@Test func startedDuringScheduledFade() throws {
    // Night starts 22:00 with a 45 min fade; at 22:09 Evening → Night is 20 % through.
    let s = auto(.startNextPhase, at: at(22, 9))
    let e = try #require(s.config.earlyStart)
    #expect(e.profile == .morning && e.fromProfile == .night)
    #expect(e.from == Schedule.target(at: at(22, 9), schedule: s.config.schedule, calendar: berlin).adjustment)
}
@Test func scheduleEditsShowLiveDuringHold() {
    var s = auto(.startNextPhase, at: at(5, 30))
    var m = s.config.schedule.morning; m.adjustment.kelvin = 4730
    s.reduce(.setProfile(.morning, m), now: at(6, 30), calendar: berlin)
    #expect(s.effectiveAdjustment(at: at(6, 30), calendar: berlin)?.kelvin == 4730)
}
@Test func exceptionAppBeatsItAndItContinues() {
    var s = auto(.addException(AppException(bundleID: "com.example.x", name: "X")), .startNextPhase, at: at(5, 30))
    s.reduce(.frontmostAppChanged("com.example.x"), now: at(5, 39), calendar: berlin)
    #expect(s.status(at: at(5, 39), calendar: berlin) == .exception(appName: "X"))
    s.reduce(.frontmostAppChanged(nil), now: at(6, 30), calendar: berlin)
    #expect(s.effectiveAdjustment(at: at(6, 30), calendar: berlin) == morning)
}
@Test func savedAndReadBack() throws {
    let s = auto(.startNextPhase, at: at(5, 30))
    let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
    let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
    let back = try dec.decode(NachtlichtConfig.self, from: enc.encode(s.config))
    #expect(back.earlyStart == s.config.earlyStart)
    #expect(try dec.decode(NachtlichtConfig.self, from: enc.encode(NachtlichtConfig.defaults)).earlyStart == nil)
}
```

Adjust only what the compiler forces (for example `AppException`'s real initialiser, or `AppStatus` needing `Equatable` on the new payload); keep every asserted value. If a value above looks wrong to you, report it with evidence instead of changing it.

- [ ] **Step 2: Run** `swift test --filter EarlyStartTests` — expected: compile failure (`startNextPhase`, `EarlyStart` unknown).
- [ ] **Step 3: Implement** the interfaces and rules above. The new `AppStatus` case breaks exhaustive switches in `NachtlichtUI`; add the minimal cases there so the package builds (`statusCase` → a new `StatusCase.earlyStart`; text functions may temporarily return the override text). Task 2 gives them their real behaviour.
- [ ] **Step 4: Run** `swift test` — expected: all tests pass, including the existing suites.
- [ ] **Step 5: Stage** `Sources/NachtlichtCore/EarlyStart.swift Sources/NachtlichtCore/Config.swift Sources/NachtlichtCore/AppState.swift Tests/NachtlichtCoreTests/EarlyStartTests.swift` and any `NachtlichtUI` file touched; the main session commits: `feat: start the next schedule phase early (core)`.

---

### Task 2: Popover, status texts, Settings strip

**Files:**
- Modify: `Sources/NachtlichtUI/StatusText.swift`, `Sources/NachtlichtUI/PopoverView.swift`, `Sources/NachtlichtUI/ScheduleStrip.swift`, `Sources/NachtlichtUI/Settings/ScheduleStripView.swift`, `Sources/NachtlichtUI/AppModel.swift`
- Test: `Tests/NachtlichtUITests/StatusTextTests.swift`

**Interfaces — Consumes:** `AppStatus.earlyStart(EarlyStartStatus)`, `AppEvent.startNextPhase` (Task 1). **Produces:** `func earlyStartLine(_ profile: ProfileKind) -> String` in `StatusText.swift`.

Behaviour:
- `popoverHeaderLine`: `.earlyStart` → `"Night → Morning"` while `fading`, else `"Morning"`.
- `statusLine`: `.earlyStart` → `"Night → Morning · started early"` while fading, else `"Morning · started early"` (my call: the Settings strip's "Now: …" must say it is not the schedule).
- `profilesOnScreen(.earlyStart(e))` → `[e.profile]` (schedule edits of that phase change the screen live, Task 1).
- `stripSentence`: `.earlyStart` is grouped with `.override` ("Now: …. Schedule: Night.").
- `ScheduleStripView`: "Resume schedule" also for `.earlyStart`.
- `PopoverView.followScheduleCard`: `.earlyStart(e)` → `earlyStartLine(e.profile)` in orange + the same Resume pill as an override. `.automatic` → today's `scheduleCardLine` + `PillButton(title: "Start now", accessibilityLabel: "Start \(target.nextProfile.title) now") { model.send(.startNextPhase) }`. Other statuses: unchanged (no button). Keep the row's fixed 22 pt height.
- `AppModel.send`: `.startNextPhase` joins the `.animated` group.

- [ ] **Step 1: Failing tests** in `StatusTextTests.swift`:

```swift
@Test func earlyStartTexts() {
    let fading = AppStatus.earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: true, until: someDate))
    let holding = AppStatus.earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: false, until: someDate))
    #expect(popoverHeaderLine(for: fading, target: someTarget, calendar: cal, locale: loc) == "Night → Morning")
    #expect(popoverHeaderLine(for: holding, target: someTarget, calendar: cal, locale: loc) == "Morning")
    #expect(statusLine(for: holding, calendar: cal, locale: loc) == "Morning · started early")
    #expect(earlyStartLine(.morning) == "Morning started early")
    #expect(profilesOnScreen(holding) == [.morning])
    #expect(offersSaveToPhase(status: holding, keepable: nil, phase: .neutral) == false)
}
```
(`someDate`, `someTarget`, `cal`, `loc`: reuse the fixtures already in the file.)

- [ ] **Step 2: Run** `swift test --filter StatusTextTests` — expected: FAIL.
- [ ] **Step 3: Implement** the behaviour above.
- [ ] **Step 4: Run** `swift test` — expected: all pass. Then `scripts/build-app.sh --flavour extended` builds (do **not** pass `--install`, do not launch the app).
- [ ] **Step 5: Stage** the files; the main session commits `feat: Start now in the popover and early-start status texts`. Main session then screenshots nothing (the owner tests on the installed build).

---

### Task 3: Shortcut action, docs

**Files:**
- Modify: `Sources/NachtlichtCore/Shortcuts.swift` (`case startNextPhase` appended last in `ShortcutAction`; not in `Shortcuts.defaults`)
- Modify: `Sources/NachtlichtUI/ShortcutRecorder.swift` (title `"Start next phase"`), `Sources/NachtlichtUI/AppModel.swift` (`event(for:)`: `.startNextPhase` → `.startNextPhase`)
- Modify: `README.md` (section "Manual overrides": a paragraph "Starting the next phase early"; Shortcuts table row `| Start next phase | none |`)
- Modify: `docs/decisions/0002-schedule-semantics.md` (rule 9: early start — fade length `T_P`, `fadeEnd = min(start + T_P, expiresAt)`, expiry as rule 8, order override > early start > schedule)
- Modify: `docs/manual-test-plan.md` (new "Session K: start the next phase early", before "Not now": click before wake and watch the 30 min fade; Resume; slider during the fade; quit and relaunch during the hold; LED goes on with Morning on the Extended build; the shortcut)
- Test: `Tests/NachtlichtUITests/HotKeyPlanTests.swift` or `AppModelTests.swift`, whichever holds `event(for:)` tests

- [ ] **Step 1: Failing test:** `AppModel.event(for: .startNextPhase, disabledNow: false)` is `.startNextPhase` (pattern match), and `Shortcuts.defaults[.startNextPhase] == nil`; a config JSON whose `shortcuts` contains `"startNextPhase"` decodes it.
- [ ] **Step 2: Run** `swift test` — expected: FAIL.
- [ ] **Step 3: Implement** and write the docs.
- [ ] **Step 4: Run** `swift test` and `scripts/ci-check.sh` — expected: pass.
- [ ] **Step 5: Stage**; the main session commits `feat: shortcut for starting the next phase; docs`.
