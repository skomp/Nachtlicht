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

private func state(_ events: AppEvent..., at t: Date = now) -> AppState {
    var s = AppState(config: .defaults)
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

    @Test func deepRedToggle() {
        let on = state(.setDeepRed(true))
        #expect(on.config.manual.deepRed == 1)
        let g = on.effectiveGains(at: now)
        #expect(g.g == 0 && g.b == 0)
        #expect(state(.setDeepRed(true), .setDeepRed(false)).config.manual.deepRed == 0)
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
        #expect(s.nextEvaluationDate(after: now) == nil)
        #expect(s.config.disabledUntil == nil)
    }

    @Test func timedNextEvaluation() {
        let s = state(.disable(.minutes(15)))
        #expect(s.nextEvaluationDate(after: now) == now.addingTimeInterval(900))
        #expect(s.nextEvaluationDate(after: now.addingTimeInterval(900)) == nil)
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
        let s = state(.setKelvin(500), .setDeepRed(true), .setBrightness(0), .emergencyReset)
        #expect(s.config.disabledIndefinitely)
        #expect(s.effectiveGains(at: now) == .identity)
        #expect(s.config.manual == DisplayAdjustment(kelvin: 500, deepRed: 1, brightness: 0))
    }

    @Test func floorEventClamped() {
        #expect(state(.setSafetyFloor(0.002)).config.safetyFloor == 0.01)
        #expect(state(.setSafetyFloor(0.9)).config.safetyFloor == SafetyFloor.maximum)
        #expect(state(.setSafetyFloor(.nan)).config.safetyFloor == SafetyFloor.default)
    }

    @Test func effectiveGainsAppliesFloor() {
        var s = state(.setBrightness(0))
        let l1 = luminance(s.effectiveGains(at: now))
        #expect(l1 > 0)
        #expect(abs(l1 - 0.03) < 1e-6)
        s.reduce(.setSafetyFloor(0.11), now: now, calendar: berlin)
        #expect(abs(luminance(s.effectiveGains(at: now)) - 0.11) < 1e-6)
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
        cfg.disabledUntil = now.addingTimeInterval(-60)
        let s = AppState(config: cfg)
        #expect(!s.isDisabled(at: now))
        #expect(s.effectiveGains(at: now) == gains(for: cfg.manual, floor: cfg.safetyFloor))
    }
}
