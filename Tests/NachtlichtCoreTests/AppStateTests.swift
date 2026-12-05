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

private let now = berlinDate(2027, 1, 12, 21, 7)

/// Manual mode, as in M1.
private func state(_ events: AppEvent..., at t: Date = now) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.automatic = false
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

private let winterNoon = berlinDate(2026, 12, 21, 12, 0)

/// Automatic mode with the default schedule and the Berlin location.
private func auto(_ events: AppEvent..., at t: Date = winterNoon, expiry: OverrideExpiry = .nextProfileChange) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    cfg.overrideExpiry = expiry
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

@Suite struct AppStateTests {
    @Test func slidersUpdateManual() {
        let s = state(.setKelvin(2740), .setBrightness(0.37))
        #expect(s.config.manual.kelvin == 2740)
        #expect(s.config.manual.brightness == 0.37)
        let low = state(.setKelvin(300), .setBrightness(1.7))
        #expect(low.config.manual.kelvin == 500)
        #expect(low.config.manual.brightness == 1)
        let bad = state(.setKelvin(.nan), .setBrightness(.infinity))
        #expect(bad.config.manual == NachtlichtConfig.defaults.manual)
    }

    @Test func deepRedLevel() {
        let full = state(.setDeepRed(1))
        #expect(full.config.manual.deepRed == 1)
        let g = full.effectiveGains(at: now, calendar: berlin)
        #expect(g.g == 0 && g.b == 0)
        #expect(state(.setDeepRed(0.37)).config.manual.deepRed == 0.37)
        #expect(state(.setDeepRed(1.6)).config.manual.deepRed == 1)
        #expect(state(.setDeepRed(-0.2)).config.manual.deepRed == 0)
        #expect(state(.setDeepRed(0.37), .setDeepRed(.nan)).config.manual.deepRed == 0.37)
    }

    @Test func disableMinutesExpires() {
        var s = state(.disable(.minutes(15)))
        #expect(s.isDisabled(at: now.addingTimeInterval(14 * 60 + 59)))
        #expect(!s.isDisabled(at: now.addingTimeInterval(15 * 60)))
        s.reduce(.evaluate, now: now.addingTimeInterval(15 * 60), calendar: berlin)
        #expect(s.config.disabledUntil == nil)
    }

    @Test func sleptPastExpiry() {
        var s = state(.disable(.minutes(15)))
        s.reduce(.evaluate, now: now.addingTimeInterval(9 * 3600), calendar: berlin)
        #expect(!s.isDisabled(at: now.addingTimeInterval(9 * 3600)))
        #expect(s.config.disabledUntil == nil)
    }

    @Test func untilTomorrowAcrossDST() {
        let late = berlinDate(2027, 3, 27, 23, 30)
        let s = state(.disable(.untilTomorrow), at: late)
        #expect(s.config.disabledUntil == berlinDate(2027, 3, 28, 6, 0))
        #expect(!s.config.disabledIndefinitely)
    }

    @Test func indefinite() {
        let s = state(.disable(.indefinitely))
        #expect(s.isDisabled(at: now.addingTimeInterval(400 * 86400)))
        #expect(s.nextEvaluationDate(after: now, calendar: berlin) == nil)
        #expect(s.config.disabledUntil == nil)
    }

    @Test func timedNextEvaluation() {
        let s = state(.disable(.minutes(15)))
        #expect(s.nextEvaluationDate(after: now, calendar: berlin) == now.addingTimeInterval(900))
        #expect(s.nextEvaluationDate(after: now.addingTimeInterval(900), calendar: berlin) == nil)
    }

    @Test func disableSwitchesMode() {
        let s = state(.disable(.indefinitely), .disable(.minutes(5)))
        #expect(!s.config.disabledIndefinitely)
        #expect(s.config.disabledUntil == now.addingTimeInterval(300))
        let t = state(.disable(.minutes(5)), .disable(.indefinitely))
        #expect(t.config.disabledUntil == nil && t.config.disabledIndefinitely)
    }

    @Test func enableClears() {
        let s = state(.disable(.indefinitely), .enable)
        #expect(!s.isDisabled(at: now))
        let t = state(.disable(.minutes(30)), .enable)
        #expect(!t.isDisabled(at: now) && t.config.disabledUntil == nil)
    }

    @Test func emergencyResetPersistsDisabled() {
        let s = state(.setKelvin(500), .setDeepRed(1), .setBrightness(0), .emergencyReset)
        #expect(s.config.disabledIndefinitely)
        #expect(s.effectiveGains(at: now, calendar: berlin) == .identity)
        #expect(s.config.manual == DisplayAdjustment(kelvin: 500, deepRed: 1, brightness: 0))
    }

    @Test func floorEventClamped() {
        #expect(state(.setSafetyFloor(0.002)).config.safetyFloor == 0.01)
        #expect(state(.setSafetyFloor(0.9)).config.safetyFloor == SafetyFloor.maximum)
        #expect(state(.setSafetyFloor(.nan)).config.safetyFloor == SafetyFloor.default)
    }

    @Test func effectiveGainsAppliesFloor() {
        var s = state(.setBrightness(0))
        let l1 = luminance(s.effectiveGains(at: now, calendar: berlin))
        #expect(l1 > 0)
        #expect(abs(l1 - 0.03) < 1e-6)
        s.reduce(.setSafetyFloor(0.11), now: now, calendar: berlin)
        #expect(abs(luminance(s.effectiveGains(at: now, calendar: berlin)) - 0.11) < 1e-6)
        #expect(s.config.manual.brightness == 0)
    }

    @Test func untilTomorrowBoundaries() {
        func until(_ t: Date) -> Date? { state(.disable(.untilTomorrow), at: t).config.disabledUntil }
        #expect(until(berlinDate(2027, 1, 12, 1, 0)) == berlinDate(2027, 1, 12, 6, 0))
        #expect(until(berlinDate(2027, 1, 12, 6, 0)) == berlinDate(2027, 1, 13, 6, 0))
        let just = berlinDate(2027, 1, 12, 6, 0).addingTimeInterval(-1)
        #expect(until(just) == berlinDate(2027, 1, 12, 6, 0))
        #expect(until(berlinDate(2027, 10, 30, 23, 30)) == berlinDate(2027, 10, 31, 6, 0))
    }

    @Test func staleExpiryWithoutEvaluate() {
        var cfg = NachtlichtConfig.defaults
        cfg.automatic = false
        cfg.disabledUntil = now.addingTimeInterval(-60)
        let s = AppState(config: cfg)
        #expect(!s.isDisabled(at: now))
        #expect(s.effectiveGains(at: now, calendar: berlin) == gains(for: cfg.manual, floor: cfg.safetyFloor))
    }

    // MARK: - Automatic mode

    private func eveningStart(_ s: AppState, on t: Date) -> Date {
        Schedule.profileStarts(on: t, schedule: s.config.schedule, calendar: berlin)
            .first { $0.kind == .evening }!.start
    }

    @Test func automaticFollowsSchedule() {
        let s = auto()
        #expect(s.effectiveAdjustment(at: winterNoon, calendar: berlin)?.kelvin == 6500)
        guard case .automatic(let target) = s.status(at: winterNoon, calendar: berlin) else {
            Issue.record("expected .automatic"); return
        }
        #expect(target.activeProfile == .day)
    }

    @Test func sliderCreatesOverrideUntilNextProfile() {
        let s = auto(.setKelvin(2740))
        let evening = eveningStart(s, on: winterNoon)
        #expect(abs(evening.timeIntervalSince(berlinDate(2026, 12, 21, 15, 53))) < 180)
        // The override lasts until evening's 60 min fade has finished (ADR 0002 rule 8).
        let fadeEnd = evening.addingTimeInterval(60 * 60)
        #expect(s.status(at: winterNoon, calendar: berlin) == .override(until: fadeEnd))
        let adj = s.effectiveAdjustment(at: winterNoon, calendar: berlin)
        #expect(adj?.kelvin == 2740)
        #expect(adj?.brightness == 1.0)
    }

    @Test func overrideKeepsExpiryWhenEdited() {
        let later = winterNoon.addingTimeInterval(600)
        var s = auto(.setKelvin(2740))
        let until = s.config.override?.expiresAt
        s.reduce(.setBrightness(0.37), now: later, calendar: berlin)
        #expect(s.config.override?.expiresAt == until)
        #expect(s.config.override?.adjustment.brightness == 0.37)
        #expect(s.config.override?.adjustment.kelvin == 2740)
    }

    @Test func overrideExpires() {
        var s = auto(.setKelvin(2740))
        let until = s.config.override!.expiresAt!
        #expect(s.effectiveAdjustment(at: until.addingTimeInterval(-1), calendar: berlin)?.kelvin == 2740)
        #expect(s.effectiveAdjustment(at: until, calendar: berlin)?.kelvin != 2740)
        guard case .automatic = s.status(at: until, calendar: berlin) else {
            Issue.record("expected .automatic before reduce"); return
        }
        s.reduce(.evaluate, now: until, calendar: berlin)
        #expect(s.config.override == nil)
        guard case .automatic = s.status(at: until, calendar: berlin) else {
            Issue.record("expected .automatic"); return
        }
    }

    @Test func overrideNeverPolicy() {
        let s = auto(.setKelvin(2740), expiry: .never)
        #expect(s.config.override?.expiresAt == nil)
        let far = winterNoon.addingTimeInterval(30 * 86400)
        #expect(s.status(at: far, calendar: berlin) == .override(until: nil))
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == nil)
    }

    @Test func overrideAfterMinutes() {
        let s = auto(.setKelvin(2740), expiry: .afterMinutes(37))
        let until = winterNoon.addingTimeInterval(37 * 60)
        #expect(s.config.override?.expiresAt == until)
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == until)
    }

    @Test func resumeClearsOverride() {
        let s = auto(.setKelvin(2740), .resumeSchedule)
        #expect(s.config.override == nil)
        #expect(s.effectiveAdjustment(at: winterNoon, calendar: berlin)?.kelvin == 6500)
        let t = auto(.setKelvin(2740), .setAutomatic(true))
        #expect(t.config.override == nil)
    }

    @Test func manualModeLikeM1() {
        let s = auto(.setAutomatic(false), .setKelvin(2740))
        #expect(s.config.manual.kelvin == 2740)
        #expect(s.config.override == nil)
        #expect(s.status(at: winterNoon, calendar: berlin) == .manual)
        #expect(s.effectiveAdjustment(at: winterNoon, calendar: berlin)?.kelvin == 2740)
        let t = auto(.setKelvin(2740), .setAutomatic(false))
        #expect(t.config.override == nil)
    }

    @Test func disableBeatsOverride() {
        let s = auto(.setKelvin(2740), .disable(.minutes(10)))
        #expect(s.effectiveAdjustment(at: winterNoon, calendar: berlin) == nil)
        #expect(s.effectiveGains(at: winterNoon, calendar: berlin) == .identity)
        #expect(s.status(at: winterNoon, calendar: berlin) == .disabled(until: winterNoon.addingTimeInterval(600)))
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == winterNoon.addingTimeInterval(600))
        let t = auto(.disable(.indefinitely))
        #expect(t.status(at: winterNoon, calendar: berlin) == .disabled(until: nil))
        #expect(t.nextEvaluationDate(after: winterNoon, calendar: berlin) == nil)
    }

    @Test func slidersWhileDisabledEditOverride() {
        let s = auto(.disable(.indefinitely), .setKelvin(2740))
        #expect(s.config.override?.adjustment.kelvin == 2740)
        let m = auto(.setAutomatic(false), .disable(.indefinitely), .setKelvin(2740))
        #expect(m.config.manual.kelvin == 2740)
    }

    @Test func overrideExpiredWhileDisabledIsClearedOnEnable() {
        var s = auto(.setKelvin(2740), .disable(.indefinitely))
        let until = s.config.override!.expiresAt!
        let after = until.addingTimeInterval(60)
        s.reduce(.enable, now: after, calendar: berlin)
        #expect(s.config.override == nil)
        guard case .automatic = s.status(at: after, calendar: berlin) else {
            Issue.record("expected .automatic"); return
        }
    }

    @Test func nextEvaluationInsideTransition() {
        let t = berlinDate(2026, 12, 21, 22, 22).addingTimeInterval(30)
        let s = auto(at: t)
        #expect(s.nextEvaluationDate(after: t, calendar: berlin) == t.addingTimeInterval(15))
    }

    @Test func nextEvaluationStableIsScheduleUpdate() {
        let s = auto()
        let target = Schedule.target(at: winterNoon, schedule: s.config.schedule, calendar: berlin)
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == target.nextUpdate)
    }

    @Test func overrideStartsFromFadeInProgress() {
        let t = berlinDate(2026, 12, 21, 22, 22).addingTimeInterval(30)
        let s = auto(.setBrightness(0.5), at: t)
        let target = Schedule.target(at: t, schedule: s.config.schedule, calendar: berlin)
        #expect(s.config.override?.adjustment.kelvin == target.adjustment.kelvin)
        #expect(s.config.override?.adjustment.brightness == 0.5)
        #expect(s.config.override?.expiresAt == target.nextTransitionEnd)
        #expect(target.nextTransitionStart > t)
    }

    /// No snap back to the old profile on expiry: the override ends when the next fade is complete.
    @Test func overrideExpiresAtEndOfNextFade() {
        let s = auto(.setKelvin(2740))
        let target = Schedule.target(at: winterNoon, schedule: s.config.schedule, calendar: berlin)
        let until = try! #require(s.config.override?.expiresAt)
        #expect(until == target.nextTransitionEnd)
        #expect(until > target.nextTransitionStart)
        #expect(s.effectiveAdjustment(at: until, calendar: berlin) == s.config.schedule.evening.adjustment)
    }

    @Test func floorStillApplies() {
        let s = auto(.setBrightness(0))
        #expect(abs(luminance(s.effectiveGains(at: winterNoon, calendar: berlin)) - 0.03) < 1e-6)
    }

    @Test func scheduleEventsAreClamped() {
        let p = ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 3100, deepRed: 0, brightness: 0.8),
            start: .sunset(offsetMinutes: 5000), transitionMinutes: 300)
        let s = auto(.setProfile(.evening, p), .setBedtime(TimeOfDay(hour: 22, minute: 15)),
                     .setWake(TimeOfDay(hour: 6, minute: 45)),
                     .setLocation(GeoLocation(latitude: 40.7, longitude: -74.1)))
        #expect(s.config.schedule.evening.transitionMinutes == 240)
        #expect(s.config.schedule.evening.start == .sunset(offsetMinutes: 720))
        #expect(s.config.schedule.bedtime == TimeOfDay(hour: 22, minute: 15))
        #expect(s.config.schedule.wake == TimeOfDay(hour: 6, minute: 45))
        #expect(s.config.schedule.location == GeoLocation(latitude: 40.7, longitude: -74.1))
        #expect(auto(.setLocation(nil)).config.schedule.location == nil)
        #expect(auto(.setOverrideExpiry(.afterMinutes(99999))).config.overrideExpiry == .afterMinutes(10_080))
    }

    // MARK: - Shortcut steps

    @Test func steps() {
        let warmer = state(.setKelvin(3400), .stepWarmer)
        #expect(abs(warmer.config.manual.kelvin - 1e6 / (1e6 / 3400 + 25)) < 1e-9)
        // The brief says ≈ 3141.1; the formula gives 3133.64.
        #expect(abs(warmer.config.manual.kelvin - 3133.64) < 0.005)
        let cooler = state(.setKelvin(3400), .stepCooler)
        #expect(abs(cooler.config.manual.kelvin - 1e6 / (1e6 / 3400 - 25)) < 1e-9)
        #expect(state(.setKelvin(6400), .stepCooler).config.manual.kelvin == 6500)
        #expect(state(.setKelvin(505), .stepWarmer).config.manual.kelvin == 500)
        #expect(state(.setBrightness(0.03), .stepDimmer).config.manual.brightness == 0)
        #expect(state(.setBrightness(0.98), .stepBrighter).config.manual.brightness == 1)
        #expect(abs(state(.setBrightness(0.37), .stepBrighter).config.manual.brightness - 0.42) < 1e-12)
        #expect(abs(state(.setBrightness(0.37), .stepDimmer).config.manual.brightness - 0.32) < 1e-12)
        #expect(state(.setDeepRed(0.37), .toggleDeepRed).config.manual.deepRed == 0)
        #expect(state(.setDeepRed(0), .toggleDeepRed).config.manual.deepRed == 1)
        #expect(state(.setDeepRed(0), .toggleDeepRed, .toggleDeepRed).config.manual.deepRed == 0)
    }

    @Test func stepInAutomaticCreatesOverride() {
        let s = auto(.stepWarmer)
        let target = Schedule.target(at: winterNoon, schedule: s.config.schedule, calendar: berlin)
        let o = try! #require(s.config.override)
        #expect(o.expiresAt == target.nextTransitionEnd)
        #expect(abs(o.adjustment.kelvin - 1e6 / (1e6 / target.adjustment.kelvin + 25)) < 1e-9)
        #expect(o.adjustment.brightness == target.adjustment.brightness)
        #expect(s.status(at: winterNoon, calendar: berlin) == .override(until: target.nextTransitionEnd))
        #expect(s.config.manual == NachtlichtConfig.defaults.manual)
        // A further step edits the same override and keeps its expiry.
        var t = s
        t.reduce(.stepDimmer, now: winterNoon.addingTimeInterval(600), calendar: berlin)
        #expect(t.config.override?.expiresAt == o.expiresAt)
        #expect(t.config.override?.adjustment.kelvin == o.adjustment.kelvin)
        #expect(abs((t.config.override?.adjustment.brightness ?? 0) - (target.adjustment.brightness - 0.05)) < 1e-12)
    }

    // MARK: - Exceptions and shortcuts

    @Test func addExceptionNoDuplicates() {
        let ps = AppException(bundleID: "com.adobe.Photoshop", name: "Photoshop")
        let s = state(.addException(ps), .addException(AppException(bundleID: "com.adobe.Photoshop", name: "Adobe Photoshop 2027")),
                      .addException(AppException(bundleID: "com.apple.FinalCut", name: "Final Cut Pro")))
        #expect(s.config.exceptions == [ps, AppException(bundleID: "com.apple.FinalCut", name: "Final Cut Pro")])
        let removed = state(.addException(ps), .removeException(bundleID: "com.adobe.Photoshop"),
                            .removeException(bundleID: "com.example.missing"))
        #expect(removed.config.exceptions.isEmpty)
    }

    @Test func setShortcut() {
        let combo = KeyCombo(keyCode: 0x0F, modifiers: KeyCombo.controlKey | KeyCombo.shiftKey)
        let s = state(.setShortcut(.warmer, combo), .setShortcut(.toggleDeepRed, nil))
        #expect(s.config.shortcuts[.warmer] == combo)
        #expect(s.config.shortcuts[.toggleDeepRed] == nil)
        #expect(s.config.shortcuts[.cooler] == Shortcuts.defaults[.cooler])
        // The emergency reset can be rebound but never unbound.
        let reset = state(.setShortcut(.emergencyReset, combo), .setShortcut(.emergencyReset, nil))
        #expect(reset.config.shortcuts[.emergencyReset] == combo)
    }

    /// Steps repair a hand-edited config: out-of-range values are clamped first, non-finite ones use the M1 defaults.
    @Test func stepsRepairBadValues() {
        func manual(_ a: DisplayAdjustment, _ e: AppEvent) -> DisplayAdjustment {
            var cfg = NachtlichtConfig.defaults
            cfg.automatic = false
            cfg.manual = a
            var s = AppState(config: cfg)
            s.reduce(e, now: now, calendar: berlin)
            return s.config.manual
        }
        let nanAll = DisplayAdjustment(kelvin: .nan, deepRed: .nan, brightness: .nan)
        #expect(abs(manual(nanAll, .stepWarmer).kelvin - 1e6 / (1e6 / 3400 + 25)) < 1e-9)
        #expect(abs(manual(nanAll, .stepCooler).kelvin - 1e6 / (1e6 / 3400 - 25)) < 1e-9)
        #expect(manual(nanAll, .stepBrighter).brightness == 1)
        #expect(abs(manual(nanAll, .stepDimmer).brightness - 0.95) < 1e-12)
        #expect(manual(nanAll, .toggleDeepRed).deepRed == 1)
        let inf = DisplayAdjustment(kelvin: .infinity, deepRed: 0, brightness: -.infinity)
        #expect(abs(manual(inf, .stepWarmer).kelvin - 1e6 / (1e6 / 3400 + 25)) < 1e-9)
        #expect(abs(manual(inf, .stepBrighter).brightness - 1) < 1e-12)
        let wild = DisplayAdjustment(kelvin: 9100, deepRed: 0, brightness: 1.7)
        #expect(abs(manual(wild, .stepWarmer).kelvin - 1e6 / (1e6 / 6500 + 25)) < 1e-9)
        #expect(manual(wild, .stepCooler).kelvin == 6500)
        #expect(manual(wild, .stepDimmer).brightness == 0.95)
        let low = DisplayAdjustment(kelvin: -270, deepRed: 0, brightness: -0.4)
        #expect(manual(low, .stepWarmer).kelvin == 500)
        #expect(abs(manual(low, .stepCooler).kelvin - 1e6 / (1e6 / 500 - 25)) < 1e-9)
        #expect(abs(manual(low, .stepBrighter).brightness - 0.05) < 1e-12)
    }
}
