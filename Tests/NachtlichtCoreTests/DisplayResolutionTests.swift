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

private let lateEvening = berlinDate(2026, 12, 21, 22, 30)
private let winterNoon = berlinDate(2026, 12, 21, 12, 0)
private let displayA: DisplayKey = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
private let displayB: DisplayKey = "9C1F4E2B-7A3D-4B8E-A1F0-5D6C7B8E9F01"
private let photoshop = AppException(bundleID: "com.adobe.Photoshop", name: "Photoshop")

/// Automatic mode, the default schedule, Berlin, two known displays and Photoshop as an exception.
private func twoDisplays(
    _ events: AppEvent..., at t: Date = lateEvening, expiry: OverrideExpiry = .nextProfileChange
) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    cfg.overrideExpiry = expiry
    cfg.displays = [displayA: DisplaySettings(name: "Built-in Retina Display"), displayB: DisplaySettings(name: "LG UltraFine")]
    cfg.exceptions = [photoshop]
    var s = AppState(config: cfg)
    for e in events { s.reduce(e, now: t, calendar: berlin) }
    return s
}

private func scheduled(_ s: AppState, at t: Date) -> DisplayAdjustment {
    Schedule.target(at: t, schedule: s.config.schedule, calendar: berlin).adjustment
}

@Suite struct DisplayResolutionTests {
    @Test func forgetDisplayRemovesOnlyItsSettings() {
        var s = twoDisplays(
            .setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
            .setDisplayRenderer(displayB, .overlay), .setDisplayExcluded(displayB, true))
        #expect(s.config.displays[displayB]?.override != nil)
        s.reduce(.forgetDisplay(displayB), now: lateEvening, calendar: berlin)
        #expect(s.config.displays[displayB] == nil)
        #expect(s.config.displays[displayA] == DisplaySettings(name: "Built-in Retina Display"))
        #expect(s.selectedDisplay == nil)  // the forgotten display is no longer selected
        // A forgotten display that comes back starts with default settings.
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))

        let before = s
        s.reduce(.forgetDisplay("4F2A9C3E-0000-4000-8000-000000000017"), now: lateEvening, calendar: berlin)
        #expect(s == before)  // unknown key: nothing changes
    }

    @Test func forgetDisplayKeepsAnotherSelection() {
        var s = twoDisplays(.selectDisplay(displayA))
        s.reduce(.forgetDisplay(displayB), now: lateEvening, calendar: berlin)
        #expect(s.selectedDisplay == displayA)
        #expect(s.config.displays.keys.sorted() == [displayA])
    }

    @Test func exceptionNeutralizesAllDisplays() {
        var s = twoDisplays(.frontmostAppChanged("com.adobe.Photoshop"))
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == nil)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == nil)
        #expect(s.effectiveGains(for: displayB, at: lateEvening, calendar: berlin) == .identity)
        #expect(s.status(at: lateEvening, calendar: berlin) == .exception(appName: "Photoshop"))

        s.reduce(.frontmostAppChanged("com.apple.finder"), now: lateEvening, calendar: berlin)
        let target = Schedule.target(at: lateEvening, schedule: s.config.schedule, calendar: berlin)
        // With the default schedule, 22:30 is inside the 45 min fade into night (22:00–22:45).
        #expect(target.transitioningTo == .night)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == target.adjustment)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == target.adjustment)
        #expect(s.effectiveGains(for: displayA, at: lateEvening, calendar: berlin)
            == gains(for: target.adjustment, floor: s.config.safetyFloor))
        #expect(s.status(at: lateEvening, calendar: berlin) == .automatic(target))
    }

    @Test func exceptionMatchIsExactAndCaseSensitive() {
        let s = twoDisplays(.frontmostAppChanged("com.adobe.photoshop"))
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) != nil)
        let none = twoDisplays(.frontmostAppChanged(nil))
        #expect(none.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) != nil)
    }

    @Test func exceptionStatusUsesStoredName() {
        let s = twoDisplays(
            .addException(AppException(bundleID: "com.example.Grader", name: "Colour Grader")),
            .frontmostAppChanged("com.example.Grader"))
        #expect(s.status(at: lateEvening, calendar: berlin) == .exception(appName: "Colour Grader"))
    }

    @Test func disabledBeatsException() {
        let s = twoDisplays(.frontmostAppChanged("com.adobe.Photoshop"), .disable(.minutes(17)))
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == nil)
        #expect(s.status(at: lateEvening, calendar: berlin)
            == .disabled(until: lateEvening.addingTimeInterval(17 * 60)))
    }

    @Test func exceptionBeatsOverride() {
        let global = twoDisplays(.setKelvin(2740), .frontmostAppChanged("com.adobe.Photoshop"))
        #expect(global.config.override?.adjustment.kelvin == 2740)
        #expect(global.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == nil)
        #expect(global.status(at: lateEvening, calendar: berlin) == .exception(appName: "Photoshop"))

        let perDisplay = twoDisplays(
            .setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
            .frontmostAppChanged("com.adobe.Photoshop"))
        #expect(perDisplay.config.displays[displayB]?.override?.adjustment.kelvin == 2740)
        #expect(perDisplay.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == nil)
        #expect(perDisplay.status(at: lateEvening, calendar: berlin) == .exception(appName: "Photoshop"))
    }

    @Test func removeExceptionWhileFrontmostEndsIt() {
        var s = twoDisplays(.frontmostAppChanged("com.adobe.Photoshop"))
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == nil)
        s.reduce(.removeException(bundleID: "com.adobe.Photoshop"), now: lateEvening, calendar: berlin)
        #expect(s.config.exceptions.isEmpty)
        #expect(s.frontmostBundleID == "com.adobe.Photoshop")
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
        guard case .automatic = s.status(at: lateEvening, calendar: berlin) else {
            Issue.record("expected .automatic"); return
        }
    }

    @Test func excludedDisplayNeutral() {
        let s = twoDisplays(.setDisplayExcluded(displayA, true))
        #expect(s.config.displays[displayA]?.excluded == true)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == nil)
        #expect(s.effectiveGains(for: displayA, at: lateEvening, calendar: berlin) == .identity)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
        let back = twoDisplays(.setDisplayExcluded(displayA, true), .setDisplayExcluded(displayA, false))
        #expect(back.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == scheduled(back, at: lateEvening))
    }

    @Test func excludedBeatsPerDisplayOverride() {
        let s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740), .setDisplayExcluded(displayB, true))
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == nil)
    }

    @Test func unsyncedOverrideOnlyOnSelected() {
        let s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740))
        #expect(s.config.override == nil)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin)?.kelvin == 2740)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
        // The per-display override started from B's current (scheduled) adjustment.
        #expect(s.config.displays[displayB]?.override?.adjustment.brightness == scheduled(s, at: lateEvening).brightness)
        #expect(s.status(at: lateEvening, calendar: berlin)
            == .override(until: s.config.displays[displayB]?.override?.expiresAt))
        // The M2 global read ignores per-display settings.
        #expect(s.effectiveAdjustment(at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
    }

    @Test func unsyncedWithoutSelectionEditsGlobal() {
        let s = twoDisplays(.setSyncDisplays(false), .setKelvin(2740))
        #expect(s.config.override?.adjustment.kelvin == 2740)
        #expect(s.config.displays[displayA]?.override == nil)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin)?.kelvin == 2740)
    }

    @Test func syncedSelectionEditsGlobal() {
        let s = twoDisplays(.selectDisplay(displayB), .setKelvin(2740))
        #expect(s.config.override?.adjustment.kelvin == 2740)
        #expect(s.config.displays[displayB]?.override == nil)
    }

    @Test func perDisplayOverrideStartsFromGlobalOverride() {
        let s = twoDisplays(.setKelvin(2740), .setSyncDisplays(false), .selectDisplay(displayB), .setBrightness(0.37))
        let o = s.config.displays[displayB]?.override
        #expect(o?.adjustment.kelvin == 2740)
        #expect(o?.adjustment.brightness == 0.37)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin)?.brightness
            == s.config.override?.adjustment.brightness)
    }

    @Test func perDisplayOverrideEditKeepsExpiry() {
        let later = lateEvening.addingTimeInterval(600)
        var s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740))
        let until = s.config.displays[displayB]?.override?.expiresAt
        s.reduce(.setBrightness(0.37), now: later, calendar: berlin)
        #expect(s.config.displays[displayB]?.override?.expiresAt == until)
        #expect(s.config.displays[displayB]?.override?.adjustment.kelvin == 2740)
        #expect(s.config.displays[displayB]?.override?.adjustment.brightness == 0.37)
    }

    @Test func syncOnClearsPerDisplay() {
        var s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
                            .selectDisplay(displayA), .setBrightness(0.37))
        #expect(s.config.displays[displayA]?.override != nil)
        #expect(s.config.displays[displayB]?.override != nil)
        s.reduce(.setSyncDisplays(true), now: lateEvening, calendar: berlin)
        #expect(s.config.syncDisplays)
        #expect(s.config.displays[displayA]?.override == nil)
        #expect(s.config.displays[displayB]?.override == nil)
        #expect(s.config.displays[displayB]?.name == "LG UltraFine")
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
    }

    @Test func perDisplayOverrideExpires() {
        var s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740), at: winterNoon)
        let target = Schedule.target(at: winterNoon, schedule: s.config.schedule, calendar: berlin)
        let until = try! #require(s.config.displays[displayB]?.override?.expiresAt)
        #expect(until == target.nextTransitionEnd)
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == min(until, target.nextUpdate))
        // While disabled the schedule is not a candidate, so only the expiry can be earlier than the re-enable.
        var off = s
        off.reduce(.disable(.minutes(7 * 60)), now: winterNoon, calendar: berlin)
        #expect(off.nextEvaluationDate(after: winterNoon, calendar: berlin) == until)
        let beforeEnd = until.addingTimeInterval(-1)
        #expect(s.effectiveAdjustment(for: displayB, at: beforeEnd, calendar: berlin)?.kelvin == 2740)
        #expect(s.effectiveAdjustment(for: displayB, at: until, calendar: berlin) == scheduled(s, at: until))
        s.reduce(.evaluate, now: until, calendar: berlin)
        #expect(s.config.displays[displayB]?.override == nil)
        #expect(s.config.displays[displayB]?.name == "LG UltraFine")
    }

    /// The per-display expiry is a candidate even when the schedule would not wake the timer before it.
    @Test func nextEvaluationIncludesPerDisplayExpiry() {
        var s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
                            at: winterNoon, expiry: .afterMinutes(37))
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == winterNoon.addingTimeInterval(37 * 60))
        s.reduce(.disable(.minutes(90)), now: winterNoon, calendar: berlin)
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == winterNoon.addingTimeInterval(37 * 60))
    }

    @Test func manualModePerDisplayOverrideNeverExpires() {
        let s = twoDisplays(.setAutomatic(false), .setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740))
        #expect(s.config.manual == NachtlichtConfig.defaults.manual)
        let o = try! #require(s.config.displays[displayB]?.override)
        #expect(o.expiresAt == nil)
        #expect(o.adjustment.brightness == s.config.manual.brightness)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin)?.kelvin == 2740)
        #expect(s.effectiveAdjustment(for: displayA, at: lateEvening, calendar: berlin) == s.config.manual)
        #expect(s.status(at: lateEvening, calendar: berlin) == .manual)
        #expect(s.nextEvaluationDate(after: lateEvening, calendar: berlin) == nil)
    }

    @Test func slidersWhileDisabledEditPerDisplay() {
        let s = twoDisplays(.disable(.indefinitely), .setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740))
        #expect(s.config.displays[displayB]?.override?.adjustment.kelvin == 2740)
        #expect(s.effectiveAdjustment(for: displayB, at: lateEvening, calendar: berlin) == nil)
    }

    @Test func unknownDisplayKey() {
        let unknown: DisplayKey = "0F3A5C7E-1B2D-4E6F-8A9B-C0D1E2F3A4B5"
        let s = twoDisplays()
        #expect(s.effectiveAdjustment(for: unknown, at: lateEvening, calendar: berlin) == scheduled(s, at: lateEvening))
        #expect(s.config.displays[unknown] == nil)

        let excluded = twoDisplays(.setDisplayExcluded(unknown, true))
        #expect(excluded.config.displays[unknown] == DisplaySettings(name: unknown, excluded: true))
        let rendered = twoDisplays(.setDisplayRenderer(unknown, .overlay))
        #expect(rendered.config.displays[unknown] == DisplaySettings(name: unknown, renderer: .overlay))
        let edited = twoDisplays(.setSyncDisplays(false), .selectDisplay(unknown), .setKelvin(2740))
        #expect(edited.config.displays[unknown]?.name == unknown)
        #expect(edited.config.displays[unknown]?.override?.adjustment.kelvin == 2740)
    }

    @Test func rememberDisplayOnlyRenames() {
        let s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
                            .setDisplayExcluded(displayB, true), .setDisplayRenderer(displayB, .overlay),
                            .rememberDisplay(displayB, name: "LG UltraFine 5K"))
        let b = try! #require(s.config.displays[displayB])
        #expect(b.name == "LG UltraFine 5K")
        #expect(b.excluded && b.renderer == .overlay && b.override?.adjustment.kelvin == 2740)
        let fresh = twoDisplays(.rememberDisplay("NEW-KEY", name: "Sidecar"))
        #expect(fresh.config.displays["NEW-KEY"] == DisplaySettings(name: "Sidecar"))
        let renamed = twoDisplays(.setDisplayExcluded("NEW-KEY", true), .rememberDisplay("NEW-KEY", name: "Sidecar"))
        #expect(renamed.config.displays["NEW-KEY"] == DisplaySettings(name: "Sidecar", excluded: true))
    }

    @Test func runtimeStateIsNotConfig() {
        let s = twoDisplays(.frontmostAppChanged("com.adobe.Photoshop"), .selectDisplay(displayB))
        #expect(s.frontmostBundleID == "com.adobe.Photoshop")
        #expect(s.selectedDisplay == displayB)
        #expect(s.config == twoDisplays().config)
        #expect(twoDisplays(.selectDisplay(displayB), .selectDisplay(nil)).selectedDisplay == nil)
    }

    /// A per-display override as loaded from disk while sync is on: ignored for resolution, status and the timer.
    @Test func staleOverrideIgnoredWhileSynced() {
        let stale = ManualOverride(
            adjustment: DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.37),
            expiresAt: winterNoon.addingTimeInterval(37 * 60))
        var cfg = NachtlichtConfig.defaults
        cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        cfg.displays = [displayB: DisplaySettings(name: "LG UltraFine", override: stale)]
        #expect(cfg.syncDisplays)
        let s = AppState(config: cfg, selectedDisplay: displayB)
        let target = Schedule.target(at: winterNoon, schedule: cfg.schedule, calendar: berlin)
        #expect(s.effectiveAdjustment(for: displayB, at: winterNoon, calendar: berlin) == target.adjustment)
        #expect(s.status(at: winterNoon, calendar: berlin) == .automatic(target))
        #expect(s.nextEvaluationDate(after: winterNoon, calendar: berlin) == target.nextUpdate)
        #expect(target.nextUpdate != stale.expiresAt)
    }

    /// Any change of the sync setting drops per-display overrides, so stale ones cannot come back.
    @Test func syncOffClearsStaleOverrides() {
        var cfg = NachtlichtConfig.defaults
        cfg.displays = [displayB: DisplaySettings(
            name: "LG UltraFine",
            override: ManualOverride(adjustment: DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.37)))]
        var s = AppState(config: cfg, selectedDisplay: displayB)
        s.reduce(.setSyncDisplays(false), now: winterNoon, calendar: berlin)
        #expect(!s.config.syncDisplays)
        #expect(s.config.displays[displayB]?.override == nil)
        #expect(s.config.displays[displayB]?.name == "LG UltraFine")
        #expect(s.effectiveAdjustment(for: displayB, at: winterNoon, calendar: berlin)
            == s.effectiveAdjustment(at: winterNoon, calendar: berlin))
    }

    @Test func excludedSelectedDisplayStatusFallsThrough() {
        let s = twoDisplays(.setSyncDisplays(false), .selectDisplay(displayB), .setKelvin(2740),
                            .setDisplayExcluded(displayB, true), at: winterNoon)
        #expect(s.config.displays[displayB]?.override != nil)
        let target = Schedule.target(at: winterNoon, schedule: s.config.schedule, calendar: berlin)
        #expect(s.status(at: winterNoon, calendar: berlin) == .automatic(target))
        let global = twoDisplays(.setKelvin(2740), .setSyncDisplays(false), .selectDisplay(displayB), .selectDisplay(displayA),
                                 .setBrightness(0.37), .selectDisplay(displayB), .setDisplayExcluded(displayB, true), at: winterNoon)
        #expect(global.status(at: winterNoon, calendar: berlin) == .override(until: global.config.override?.expiresAt))
    }
}
