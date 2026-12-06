import Foundation
import Testing
@testable import NachtlichtCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()
private let t0 = cal.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: 21, minute: 7))!

private func manual(brightness: Double = 0.81, kelvin: Double = 2810, floor: Double = 0.03) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.automatic = false
    cfg.manual = DisplayAdjustment(kelvin: kelvin, deepRed: 0, brightness: brightness)
    cfg.safetyFloor = floor
    return AppState(config: cfg)
}

private func send(_ s: inout AppState, _ events: AppEvent...) {
    for e in events { s.reduce(e, now: t0, calendar: cal) }
}

private func adj(_ b: Double, kelvin: Double = 2810) -> DisplayAdjustment {
    DisplayAdjustment(kelvin: kelvin, deepRed: 0, brightness: b)
}

@Suite struct ExtendedSettingsTests {
    @Test func newKeysRoundTripAndDefault() throws {
        let base = try JSONEncoder().encode(NachtlichtConfig.defaults)
        var obj = try #require(JSONSerialization.jsonObject(with: base) as? [String: Any])
        obj["ambient"] = nil
        obj["flicker"] = nil
        let old = try JSONSerialization.data(withJSONObject: obj)
        let decoded = try JSONDecoder().decode(NachtlichtConfig.self, from: old)
        #expect(decoded.ambient == AmbientSettings())
        #expect(decoded.flicker == FlickerSettings())
        #expect(decoded.ambient.enabled == false && decoded.ambient.darkFactor == 0.55)
        #expect(decoded.flicker.backlightLevel == 0.8 && decoded.flicker.restoreLevel == nil)

        var c = NachtlichtConfig.defaults
        c.ambient.darkFactor = 0.43
        c.flicker.backlightLevel = 0.71
        c.flicker.restoreLevel = 0.62
        let back = try JSONDecoder().decode(NachtlichtConfig.self, from: JSONEncoder().encode(c))
        #expect(back == c)
        #expect(back.schemaVersion == 3)
    }

    @Test func normalizedClampsExtendedValues() {
        var c = NachtlichtConfig.defaults
        c.ambient.darkFactor = -0.3
        #expect(c.normalized().ambient.darkFactor == 0.2)
        c.ambient.darkFactor = 0.43
        c.ambient.brightFactor = 0.1
        #expect(c.normalized().ambient.brightFactor == 0.43)
        c.ambient.brightLux = 7
        #expect(c.normalized().ambient.brightLux == 50)
        c.ambient.brightLux = 3000
        #expect(c.normalized().ambient.brightLux == 1000)
        c.flicker.backlightLevel = 1.7
        #expect(c.normalized().flicker.backlightLevel == 1.0)
        c.ambient.darkFactor = .nan
        c.ambient.brightFactor = .nan
        c.ambient.brightLux = .nan
        c.flicker.backlightLevel = .nan
        let n = c.normalized()
        #expect(n.ambient.darkFactor == 0.55 && n.ambient.brightFactor == 1.0 && n.ambient.brightLux == 200)
        #expect(n.flicker.backlightLevel == 0.8)
    }

    @Test func ambientFactorScalesBrightness() {
        var s = manual()
        s.config.ambient.enabled = true
        s.ambientFactor = 0.62
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == gains(for: adj(0.81 * 0.62), floor: 0.03))
        s.config.ambient.enabled = false
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == gains(for: adj(0.81), floor: 0.03))
    }

    @Test func ambientFactorCannotBreakFloor() {
        var s = manual(brightness: 0.07)
        s.config.ambient.enabled = true
        s.ambientFactor = 0.2
        let g = s.effectiveGains(for: "A", at: t0, calendar: cal)
        #expect(luminance(g) >= 0.03 - 1e-9)
    }

    @Test func ambientFactorIrrelevantWhenDisabledOrException() {
        var s = manual()
        s.config.ambient.enabled = true
        s.ambientFactor = 0.62
        send(&s, .disable(.indefinitely))
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == .identity)
        send(&s, .enable, .addException(AppException(bundleID: "com.x.y", name: "X")), .frontmostAppChanged("com.x.y"))
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == .identity)
    }

    @Test func factorEventClampedToLimits() {
        var s = manual()
        send(&s, .setAmbientLimits(dark: 0.43, bright: 0.91))
        send(&s, .ambientFactorChanged(0.1))
        #expect(s.ambientFactor == 0.43)
        send(&s, .ambientFactorChanged(1.3))
        #expect(s.ambientFactor == 0.91)
        send(&s, .ambientFactorChanged(.nan))
        #expect(s.ambientFactor == 0.91)
    }

    @Test func disablingAmbientResetsFactor() {
        var s = manual()
        send(&s, .setAmbientEnabled(true), .ambientFactorChanged(0.62))
        #expect(s.ambientFactor == 0.62)
        send(&s, .setAmbientEnabled(false))
        #expect(s.ambientFactor == 1)
    }

    @Test func compensationScalesOnlyItsDisplay() {
        var s = manual()
        s.config.ambient.enabled = true
        s.ambientFactor = 0.62
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 0.679)))
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == gains(for: adj(0.81 * 0.62 * 0.679), floor: 0.03))
        #expect(s.effectiveGains(for: "B", at: t0, calendar: cal) == gains(for: adj(0.81 * 0.62), floor: 0.03))
    }

    /// Final review I2: when the adjustment becomes nil (disable, exception, exclusion) while the
    /// backlight still fades back, the compensation keeps the perceived brightness: neutral colour at
    /// brightness c. The ambient factor does not apply to a neutral result.
    @Test func compensationAppliesWhileAdjustmentIsNil() {
        var s = manual()
        s.config.ambient.enabled = true
        s.ambientFactor = 0.62
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 0.679)))
        send(&s, .disable(.indefinitely))
        let neutralAt = { (b: Double) in
            gains(for: DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: b), floor: 0.03)
        }
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == neutralAt(0.679))
        #expect(abs(luminance(s.effectiveGains(for: "A", at: t0, calendar: cal)) - 0.679) < 1e-9)
        #expect(s.effectiveGains(for: "B", at: t0, calendar: cal) == .identity)
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 1)))
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == .identity)
        send(&s, .backlightCompensationChanged(nil))
        #expect(s.effectiveGains(for: "A", at: t0, calendar: cal) == .identity)
        // The floor still holds.
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 0.013)))
        #expect(luminance(s.effectiveGains(for: "A", at: t0, calendar: cal)) >= 0.03 - 1e-9)
    }

    @Test func compensationCannotBreakFloor() {
        var s = manual(brightness: 0.07)
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 0.13)))
        #expect(luminance(s.effectiveGains(for: "A", at: t0, calendar: cal)) >= 0.03 - 1e-9)
    }

    @Test func compensationEventClamped() {
        var s = manual()
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 1.37)))
        #expect(s.backlightCompensation?.factor == 1)
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: -0.2)))
        #expect(s.backlightCompensation?.factor == 0)
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: 0.57)))
        send(&s, .backlightCompensationChanged(BacklightCompensation(display: "A", factor: .nan)))
        #expect(s.backlightCompensation?.factor == 0.57)
    }
}
