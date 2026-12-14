import Foundation
import Testing
@testable import NachtlichtCore

// Spec: docs/superpowers/specs/2026-12-13-start-next-phase-design.md

private let berlin: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()

/// 2026-12-21 in Berlin. Defaults: Night active at 05:30, Morning (30 min fade) at 07:00, Day at sunrise after 08:00.
private func at(_ h: Int, _ m: Int) -> Date {
    berlin.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: h, minute: m))!
}

private func makeConfig(automatic: Bool) -> NachtlichtConfig {
    var cfg = NachtlichtConfig.defaults
    cfg.automatic = automatic
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    return cfg
}

/// Manual mode.
private func state(_ events: AppEvent..., at t: Date) -> AppState {
    var s = AppState(config: makeConfig(automatic: false))
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

/// Automatic mode with the default schedule and the Berlin location.
private func auto(_ events: AppEvent..., at t: Date) -> AppState {
    var s = AppState(config: makeConfig(automatic: true))
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

private let night = ScheduleConfig.defaults.night.adjustment
private let morning = ScheduleConfig.defaults.morning.adjustment

@Test func startsMorningAt0530() throws {
    let s = auto(.startNextPhase, at: at(5, 30))
    let e = try #require(s.config.earlyStart)
    #expect(e.profile == .morning && e.fromProfile == .night)
    #expect(e.from == night && e.fromMagSafeLEDOff == true)
    #expect(e.startedAt == at(5, 30))
    #expect(e.fadeEnd == at(6, 0) && e.expiresAt == at(7, 30))
}

@Test func fadesOverMorningsOwnTransitionThenHolds() {
    let s = auto(.startNextPhase, at: at(5, 30))
    let mid = s.effectiveAdjustment(at: at(5, 39), calendar: berlin)!
    let want = interpolate(night, morning, 0.3)
    #expect(abs(mid.kelvin - want.kelvin) < 1e-6)
    #expect(abs(mid.brightness - 0.69) < 1e-9)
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
    guard case .automatic = s.status(at: at(7, 30), calendar: berlin) else {
        Issue.record("not automatic at the expiry")
        return
    }
}

@Test func expiredOneIsIgnoredBeforeAReduceClearsIt() {
    // A relaunch after the expiry: the saved value is still there, but no longer in force.
    let stale = auto(.startNextPhase, at: at(5, 30))
    guard case .automatic = stale.status(at: at(8, 0), calendar: berlin) else {
        Issue.record("an expired early start is still shown")
        return
    }
    #expect(stale.effectiveAdjustment(at: at(8, 0), calendar: berlin)
        == Schedule.target(at: at(8, 0), schedule: stale.config.schedule, calendar: berlin).adjustment)
}

@Test func nextEvaluation() {
    let s = auto(.startNextPhase, at: at(5, 30))
    #expect(s.nextEvaluationDate(after: at(5, 39), calendar: berlin) == at(5, 39).addingTimeInterval(15))
    #expect(s.nextEvaluationDate(after: at(5, 59).addingTimeInterval(50), calendar: berlin) == at(6, 0))
    #expect(s.nextEvaluationDate(after: at(6, 30), calendar: berlin) == at(7, 30))
}

@Test func ignoredWhenNotAutomaticNow() {
    #expect(state(.startNextPhase, at: at(5, 30)).config.earlyStart == nil)
    #expect(auto(.disable(.indefinitely), .startNextPhase, at: at(5, 30)).config.earlyStart == nil)
    #expect(auto(.setKelvin(2730), .startNextPhase, at: at(5, 30)).config.earlyStart == nil)
    var s = auto(.startNextPhase, at: at(5, 30))
    s.reduce(.startNextPhase, now: at(5, 39), calendar: berlin)
    #expect(s.config.earlyStart?.startedAt == at(5, 30))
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
    var m = s.config.schedule.morning
    m.transitionMinutes = 0
    s.reduce(.setProfile(.morning, m), now: at(5, 30), calendar: berlin)
    s.reduce(.startNextPhase, now: at(5, 30), calendar: berlin)
    #expect(s.config.earlyStart?.fadeEnd == at(5, 30))
    #expect(s.effectiveAdjustment(at: at(5, 30), calendar: berlin) == morning)
}

@Test func fadeNeverOutlastsExpiry() {
    var s = auto(at: at(6, 50))
    var d = s.config.schedule.day
    d.start = .clock(TimeOfDay(hour: 7, minute: 10))
    s.reduce(.setProfile(.day, d), now: at(6, 50), calendar: berlin)
    s.reduce(.startNextPhase, now: at(6, 50), calendar: berlin)
    #expect(s.config.earlyStart?.expiresAt == at(7, 10))
    #expect(s.config.earlyStart?.fadeEnd == at(7, 10))
}

@Test func startedDuringScheduledFade() throws {
    // Night starts 22:00 with a 45 min fade; at 22:09 Evening → Night is 20 % through.
    let s = auto(.startNextPhase, at: at(22, 9))
    let e = try #require(s.config.earlyStart)
    #expect(e.profile == .morning && e.fromProfile == .night)
    #expect(e.from == Schedule.target(at: at(22, 9), schedule: s.config.schedule, calendar: berlin).adjustment)
    #expect(e.from != night)
}

@Test func scheduleEditsShowLiveDuringHold() {
    var s = auto(.startNextPhase, at: at(5, 30))
    var m = s.config.schedule.morning
    m.adjustment.kelvin = 4730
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
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .iso8601
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .iso8601
    let back = try dec.decode(NachtlichtConfig.self, from: enc.encode(s.config))
    #expect(back.earlyStart != nil)
    #expect(back.earlyStart == s.config.earlyStart)
    #expect(try dec.decode(NachtlichtConfig.self, from: enc.encode(NachtlichtConfig.defaults)).earlyStart == nil)
}
