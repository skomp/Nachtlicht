import Foundation
import Testing
@testable import NachtlichtCore

private let berlin: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()

/// Midday, so the schedule shows Day and an Evening preview differs from it.
private let noon = berlin.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12, minute: 0))!
private let displayA: DisplayKey = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
private let photoshop = AppException(bundleID: "com.adobe.Photoshop", name: "Photoshop")

private func state(_ events: AppEvent...) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    cfg.displays = [displayA: DisplaySettings(name: "Built-in Retina Display")]
    cfg.exceptions = [photoshop]
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: noon, calendar: berlin) }
    return s
}

private func gainsA(_ s: AppState) -> ChannelGains {
    s.effectiveGains(for: displayA, at: noon, calendar: berlin)
}

private func eveningGains(_ s: AppState, brightnessScale: Double = 1) -> ChannelGains {
    var a = s.config.schedule.evening.adjustment
    a.brightness *= brightnessScale
    return gains(for: a, floor: s.config.safetyFloor)
}

@Suite struct PreviewStateTests {
    @Test func previewShowsProfileOverSchedule() {
        let before = state()
        let s = state(.startPreview(.evening))
        #expect(s.preview == .evening)
        #expect(gainsA(s) == eveningGains(s))
        #expect(gainsA(s) != gainsA(before))
    }

    @Test func previewShowsProfileWhileDisabled() {
        let s = state(.disable(.indefinitely), .startPreview(.evening))
        #expect(gainsA(s) == eveningGains(s))
        #expect(s.effectiveAdjustment(for: displayA, at: noon, calendar: berlin) == nil)
        #expect(s.isDisabled(at: noon))
    }

    @Test func previewShowsProfileDuringException() {
        let s = state(.frontmostAppChanged("com.adobe.Photoshop"), .startPreview(.night))
        #expect(gainsA(s) == gains(for: s.config.schedule.night.adjustment, floor: s.config.safetyFloor))
        #expect(s.status(at: noon, calendar: berlin) == .exception(appName: "Photoshop"))
    }

    @Test func previewKeepsExcludedDisplayNeutral() {
        let s = state(.setDisplayExcluded(displayA, true), .startPreview(.evening))
        #expect(gainsA(s) == .identity)
    }

    @Test func previewAppliesAmbientFactor() {
        let s = state(.setAmbientEnabled(true), .ambientFactorChanged(0.74), .startPreview(.evening))
        #expect(s.ambientFactor == 0.74)
        #expect(gainsA(s) == eveningGains(s, brightnessScale: 0.74))
    }

    @Test func previewFollowsEditedProfile() {
        var s = state(.startPreview(.evening))
        var p = s.config.schedule.evening
        p.adjustment.brightness = 0.37
        s.reduce(.setProfile(.evening, p), now: noon, calendar: berlin)
        #expect(gainsA(s) == eveningGains(s))
    }

    @Test func endPreviewRestores() {
        let before = state(.disable(.indefinitely))
        let s = state(.disable(.indefinitely), .startPreview(.evening), .endPreview)
        #expect(s.preview == nil)
        #expect(gainsA(s) == gainsA(before))
        #expect(gainsA(s) == .identity)
    }

    @Test func emergencyResetClearsPreview() {
        let s = state(.startPreview(.night), .emergencyReset)
        #expect(s.preview == nil)
        #expect(gainsA(s) == .identity)
    }

    @Test func previewNeverTouchesConfig() {
        let before = state()
        let during = state(.startPreview(.evening))
        let after = state(.startPreview(.evening), .endPreview)
        #expect(during.config == before.config)
        #expect(after.config == before.config)
    }
}
