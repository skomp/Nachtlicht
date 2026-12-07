import Foundation
import Testing
@testable import NachtlichtCore

private let berlin: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()

private func berlinDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    berlin.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

private let winterNoon = berlinDate(2026, 12, 21, 12, 0)

/// Manual mode.
private func state(_ events: AppEvent..., at t: Date = winterNoon) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.automatic = false
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

/// Automatic mode with the default schedule and the Berlin location.
private func auto(_ events: AppEvent..., at t: Date = winterNoon, expiry: OverrideExpiry = .nextProfileChange) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    cfg.overrideExpiry = expiry
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

/// Values a test sets by hand; none is a binary fraction.
private let kept = DisplayAdjustment(kelvin: 2730, deepRed: 0.07, brightness: 0.74)
private let handMade: [AppEvent] = [.setKelvin(kept.kelvin), .setBrightness(kept.brightness), .setDeepRed(kept.deepRed)]

/// Evening's start on 2026-12-21 (sunset in Berlin) and an instant 20 minutes into its 60-minute fade.
private let eveningStart = Schedule.target(at: winterNoon, schedule: auto().config.schedule, calendar: berlin)
    .nextTransitionStart
private let midFade = eveningStart.addingTimeInterval(20 * 60)

extension AppState {
    fileprivate mutating func apply(_ events: [AppEvent], at t: Date) {
        for e in events { reduce(e, now: t, calendar: berlin) }
    }
}

@Suite struct SaveCurrentTests {
    @Test func nowProfileIsIncomingDuringFade() {
        let s = auto()
        #expect(s.nowProfile(at: midFade, calendar: berlin) == .evening)
        #expect(s.nowProfile(at: winterNoon, calendar: berlin) == .day)
    }

    @Test func noKeepableWithoutOverride() {
        var s = auto()
        #expect(s.keepableAdjustment(at: winterNoon, calendar: berlin) == nil)
        let before = s.config.schedule
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule == before)
    }

    @Test func savesOverrideIntoNowPhaseAndEndsIt() {
        var s = auto()
        s.apply(handMade, at: winterNoon)
        #expect(s.keepableAdjustment(at: winterNoon, calendar: berlin) == kept)
        let before = s.effectiveAdjustment(at: winterNoon, calendar: berlin)
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.day.adjustment == kept)
        #expect(s.config.override == nil)
        #expect(s.effectiveAdjustment(at: winterNoon, calendar: berlin) == before)
    }

    @Test func midFadeSaveHoldsOverrideUntilFadeEnd() throws {
        var s = auto(at: midFade)
        s.apply(handMade, at: midFade)
        let before = s.effectiveAdjustment(at: midFade, calendar: berlin)
        #expect(before == kept)
        let fadeEnd = try #require(
            Schedule.target(at: midFade, schedule: s.config.schedule, calendar: berlin).currentFadeEnd)
        s.reduce(.saveCurrentToProfile(.evening), now: midFade, calendar: berlin)
        #expect(s.config.schedule.evening.adjustment == kept)
        #expect(s.effectiveAdjustment(at: midFade, calendar: berlin) == before)
        #expect(s.config.override?.expiresAt == fadeEnd)
        #expect(s.effectiveAdjustment(at: fadeEnd.addingTimeInterval(1), calendar: berlin) == kept)
    }

    @Test func saveToOtherPhaseKeepsOverride() {
        var s = auto()
        s.apply(handMade, at: winterNoon)
        let override = s.config.override
        s.reduce(.saveCurrentToProfile(.night), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.night.adjustment == kept)
        #expect(s.config.override == override)
        #expect(override != nil)
    }

    @Test func startAndTransitionNotCopied() {
        var s = auto()
        let night = s.config.schedule.night
        s.apply(handMade, at: winterNoon)
        s.reduce(.saveCurrentToProfile(.night), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.night.start == night.start)
        #expect(s.config.schedule.night.transitionMinutes == night.transitionMinutes)
        #expect(s.config.schedule.night.adjustment == kept)
    }

    @Test func syncOffGlobalOverrideIsTheSupplier() {
        var s = auto()
        s.apply(handMade, at: winterNoon)
        s.apply([.setSyncDisplays(false), .selectDisplay("A")], at: winterNoon)
        #expect(s.config.override != nil)
        #expect(s.keepableAdjustment(at: winterNoon, calendar: berlin) == kept)
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.day.adjustment == kept)
        #expect(s.config.override == nil)
    }

    @Test func syncOffDisplayOverrideOnlyThatDisplay() {
        var s = auto(.setSyncDisplays(false))
        s.apply([.selectDisplay("B"), .setKelvin(3100)], at: winterNoon)
        s.apply([.selectDisplay("A")] + handMade, at: winterNoon)
        let b = s.config.displays["B"]?.override
        #expect(b != nil)
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.day.adjustment == kept)
        #expect(s.config.displays["A"]?.override == nil)
        #expect(s.config.displays["B"]?.override == b)
    }

    @Test func disabledAutomaticIsNoOp() {
        var s = auto()
        s.apply(handMade + [.disable(.indefinitely)], at: winterNoon)
        let override = s.config.override
        let before = s.config.schedule
        #expect(s.keepableAdjustment(at: winterNoon, calendar: berlin) == nil)
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule == before)
        #expect(s.config.override == override)
        #expect(override != nil)
    }

    @Test func exceptionAppIsNoOp() {
        var s = auto()
        s.apply(handMade + [
            .addException(AppException(bundleID: "com.example.photo", name: "Photo")),
            .frontmostAppChanged("com.example.photo"),
        ], at: winterNoon)
        let before = s.config.schedule
        #expect(s.keepableAdjustment(at: winterNoon, calendar: berlin) == nil)
        s.reduce(.saveCurrentToProfile(.day), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule == before)
        #expect(s.config.override != nil)
    }

    @Test func manualModeCopiesManual() {
        var s = state()
        s.apply(handMade, at: winterNoon)
        let manual = s.config.manual
        #expect(manual == kept)
        s.reduce(.saveCurrentToProfile(.night), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.night.adjustment == kept)
        #expect(s.config.manual == manual)
        #expect(s.config.override == nil)
    }

    @Test func manualModeSyncOffCopiesTheDisplayOverride() {
        var s = state(.setSyncDisplays(false), .selectDisplay("A"))
        s.apply(handMade, at: winterNoon)
        #expect(s.config.manual != kept)
        s.reduce(.saveCurrentToProfile(.night), now: winterNoon, calendar: berlin)
        #expect(s.config.schedule.night.adjustment == kept)
        #expect(s.config.displays["A"]?.override?.adjustment == kept)
    }

    @Test func expiredOverrideIsNoOp() {
        var s = auto(expiry: .afterMinutes(1))
        s.apply(handMade, at: winterNoon)
        let later = winterNoon.addingTimeInterval(2 * 60)
        let before = s.config.schedule
        #expect(s.keepableAdjustment(at: later, calendar: berlin) == nil)
        s.reduce(.saveCurrentToProfile(.day), now: later, calendar: berlin)
        #expect(s.config.schedule == before)
    }
}
