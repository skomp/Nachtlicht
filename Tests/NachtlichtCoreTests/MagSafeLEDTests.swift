import Foundation
import Testing
@testable import NachtlichtCore

private let berlin: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()

private func at(_ h: Int, _ mi: Int, day: Int = 21) -> Date {
    berlin.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: mi))!
}

private let noon = at(12, 0)
/// Night starts at bedtime − 60 = 22:00 with a 45-minute fade; Morning at wake 07:00 with a 30-minute fade.
private let nightFadeStart = at(22, 0)
private let nightFadeMid = at(22, 20)
private let morningFadeMid = at(7, 15, day: 22)
private let morningFadeEnd = at(7, 30, day: 22)

private func auto(syncDisplays: Bool = true, selected: DisplayKey? = nil) -> AppState {
    var cfg = NachtlichtConfig.defaults
    cfg.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
    cfg.syncDisplays = syncDisplays
    return AppState(config: cfg, selectedDisplay: selected)
}

extension AppState {
    fileprivate mutating func apply(_ events: AppEvent..., at t: Date) {
        for e in events { reduce(e, now: t, calendar: berlin) }
    }

    fileprivate func led(_ t: Date) -> Bool { magSafeLEDOff(at: t, calendar: berlin) }
}

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-led-\(UUID().uuidString)")
}

@Suite struct MagSafeLEDTests {
    /// A real schema-3 file, as the encoder at 518b331 wrote it (no MagSafe keys anywhere), with a global
    /// and a per-display override.
    static let v3JSON = """
    {"ambient":{"brightFactor":1,"brightLux":200,"darkFactor":0.55,"enabled":false},"automatic":true,\
    "disabledIndefinitely":false,"displays":{"ABC":{"excluded":false,"name":"Studio","override":{"adjustment":\
    {"brightness":0.7,"deepRed":0.5,"kelvin":3000}},"renderer":"automatic"}},"exceptions":[],"flicker":\
    {"backlightLevel":0.8,"enabled":false},"manual":{"brightness":1,"deepRed":0,"kelvin":3400},"override":\
    {"adjustment":{"brightness":0.8,"deepRed":0,"kelvin":2700},"expiresAt":"2026-12-11T14:40:00Z"},\
    "overrideExpiry":{"nextProfileChange":{}},"safetyFloor":0.03,"schedule":{"bedtime":{"hour":23,"minute":0},\
    "day":{"adjustment":{"brightness":1,"deepRed":0,"kelvin":6500},"start":{"sunrise":{"offsetMinutes":0}},"transitionMinutes":60},\
    "evening":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":3400},"start":{"sunset":{"offsetMinutes":0}},"transitionMinutes":60},\
    "morning":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":4500},"start":{"wake":{"offsetMinutes":0}},"transitionMinutes":30},\
    "night":{"adjustment":{"brightness":0.6,"deepRed":0,"kelvin":1900},"start":{"bedtime":{"offsetMinutes":-60}},"transitionMinutes":45},\
    "wake":{"hour":7,"minute":0}},"schemaVersion":3,"shortcuts":{"brighter":{"keyCode":126,"modifiers":6400},\
    "cooler":{"keyCode":124,"modifiers":6400},"dimmer":{"keyCode":125,"modifiers":6400},"emergencyReset":\
    {"keyCode":29,"modifiers":6400},"toggleDeepRed":{"keyCode":2,"modifiers":6400},"toggleDisable":\
    {"keyCode":35,"modifiers":6400},"warmer":{"keyCode":123,"modifiers":6400}},"syncDisplays":true}
    """

    // MARK: - Defaults and upgrade (Review Focus 4)

    @Test func defaults() {
        let s = ScheduleConfig.defaults
        #expect(s.night.magSafeLEDOff)
        #expect(!s.morning.magSafeLEDOff && !s.day.magSafeLEDOff && !s.evening.magSafeLEDOff)
        #expect(!NachtlichtConfig.defaults.manualMagSafeLEDOff)
        #expect(ManualOverride(adjustment: .neutral).magSafeLEDOff == nil)
    }

    @Test func schema3FileWithoutKeysReadsDefaults() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.v3JSON.utf8).write(to: dir.appendingPathComponent("config.json"))
        let result = ConfigStore(directory: dir).load()
        #expect(!result.recovered)
        let c = result.config
        #expect(c.schemaVersion == 3)
        #expect(c.schedule.night.magSafeLEDOff)
        #expect(!c.schedule.morning.magSafeLEDOff && !c.schedule.day.magSafeLEDOff && !c.schedule.evening.magSafeLEDOff)
        #expect(!c.manualMagSafeLEDOff)
        #expect(c.override?.magSafeLEDOff == nil)
        #expect(c.displays["ABC"]?.override?.magSafeLEDOff == nil)
        // Nothing else changes: the file equals the defaults with the same overrides and displays.
        var expected = NachtlichtConfig.defaults
        expected.override = ManualOverride(
            adjustment: DisplayAdjustment(kelvin: 2700, deepRed: 0, brightness: 0.8),
            expiresAt: ISO8601DateFormatter().date(from: "2026-12-11T14:40:00Z"))
        expected.displays["ABC"] = DisplaySettings(
            name: "Studio",
            override: ManualOverride(adjustment: DisplayAdjustment(kelvin: 3000, deepRed: 0.5, brightness: 0.7)))
        #expect(c == expected)
    }

    @Test func explicitValuesRoundTrip() throws {
        var c = NachtlichtConfig.defaults
        c.schedule.night.magSafeLEDOff = false
        c.schedule.day.magSafeLEDOff = true
        c.manualMagSafeLEDOff = true
        c.override = ManualOverride(adjustment: .neutral, expiresAt: nil, magSafeLEDOff: false)
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try ConfigStore(directory: dir).save(c)
        let loaded = ConfigStore(directory: dir).load().config
        #expect(loaded == c)
    }

    @Test func setProfileKeepsTheLEDValue() {
        var s = auto()
        var p = s.config.schedule.evening
        p.magSafeLEDOff = true
        s.apply(.setProfile(.evening, p), at: noon)
        #expect(s.config.schedule.evening.magSafeLEDOff)
    }

    // MARK: - The wanted state

    @Test func scheduleOutsideFades() {
        let s = auto()
        #expect(!s.led(noon))
        #expect(s.led(at(23, 30)))
        #expect(s.led(at(3, 0, day: 22)))
        #expect(!s.led(at(21, 59)))
    }

    /// Review Focus 2: off from the start of a fade into a profile that turns it off; back to system only at
    /// the end of a fade into one that does not.
    @Test func fadeStartAndEnd() {
        let s = auto()
        #expect(s.led(nightFadeStart))
        #expect(s.led(nightFadeMid))
        #expect(s.led(morningFadeMid))
        #expect(!s.led(morningFadeEnd))
        // Neither side turns it off: system throughout.
        var t = auto()
        var n = t.config.schedule.night
        n.magSafeLEDOff = false
        t.apply(.setProfile(.night, n), at: noon)
        #expect(!t.led(nightFadeMid))
    }

    @Test func disabledIsSystem() {
        var s = auto()
        s.apply(.disable(.indefinitely), at: at(23, 30))
        #expect(!s.led(at(23, 30)))
        s.apply(.enable, at: at(23, 30))
        #expect(s.led(at(23, 30)))
        var m = auto()
        m.apply(.setAutomatic(false), .setMagSafeLEDOff(true), .disable(.minutes(10)), at: noon)
        #expect(!m.led(noon))
        #expect(m.led(noon.addingTimeInterval(11 * 60)))
    }

    @Test func exceptionAppDoesNotAffectTheLED() {
        var s = auto()
        s.apply(.addException(AppException(bundleID: "com.x", name: "X")), .frontmostAppChanged("com.x"), at: at(23, 30))
        #expect(s.led(at(23, 30)))
    }

    @Test func previewDoesNotAffectTheLED() {
        var s = auto()
        s.apply(.startPreview(.night), at: noon)
        #expect(!s.led(noon))
    }

    // MARK: - Manual mode

    @Test func manualMode() {
        var s = auto()
        s.apply(.setAutomatic(false), at: at(23, 30))
        #expect(!s.led(at(23, 30)))
        s.apply(.setMagSafeLEDOff(true), at: noon)
        #expect(s.config.manualMagSafeLEDOff)
        #expect(s.config.override == nil)
        #expect(s.led(noon))
        #expect(s.status(at: noon, calendar: berlin) == .manual)
        #expect(s.keepableMagSafeLEDOff(at: noon, calendar: berlin) == true)
    }

    // MARK: - Override (Review Focus 1)

    @Test func toggleCreatesAnOverrideLikeASlider() throws {
        var s = auto()
        let look = s.effectiveAdjustment(at: noon, calendar: berlin)
        s.apply(.setMagSafeLEDOff(true), at: noon)
        let o = try #require(s.config.override)
        #expect(o.magSafeLEDOff == true)
        #expect(o.adjustment == look)
        let expected = Schedule.target(at: noon, schedule: s.config.schedule, calendar: berlin).nextTransitionEnd
        #expect(o.expiresAt == expected)
        #expect(s.status(at: noon, calendar: berlin) == .override(until: expected))
        #expect(s.led(noon))
        // The override ends; the schedule decides again.
        #expect(s.led(expected.addingTimeInterval(-1)))
        #expect(!s.led(expected))
    }

    @Test func toggleKeepsAnExistingOverridesLook() throws {
        var s = auto()
        s.apply(.setKelvin(2500), .setMagSafeLEDOff(true), at: noon)
        let o = try #require(s.config.override)
        #expect(o.adjustment.kelvin == 2500)
        #expect(o.magSafeLEDOff == true)
        // A later slider move keeps the LED value.
        s.apply(.setBrightness(0.5), at: noon)
        #expect(s.config.override?.magSafeLEDOff == true)
    }

    @Test func sliderOnlyOverrideFollowsTheSchedulesLED() {
        var s = auto()
        s.apply(.setKelvin(2500), at: at(23, 30))
        #expect(s.config.override?.magSafeLEDOff == nil)
        #expect(s.led(at(23, 30)))
    }

    @Test func overrideCanTurnTheLEDBackOnAtNight() {
        var s = auto()
        s.apply(.setMagSafeLEDOff(false), at: at(23, 30))
        #expect(!s.led(at(23, 30)))
    }

    @Test func resumeClearsTheLEDOverride() {
        var s = auto()
        s.apply(.setMagSafeLEDOff(true), at: noon)
        s.apply(.resumeSchedule, at: noon)
        #expect(s.config.override == nil)
        #expect(!s.led(noon))
    }

    @Test func syncOffEditsTheSelectedDisplaysOverride() throws {
        var s = auto(syncDisplays: false, selected: "A")
        s.apply(.setMagSafeLEDOff(true), at: noon)
        #expect(s.config.override == nil)
        let o = try #require(s.config.displays["A"]?.override)
        #expect(o.magSafeLEDOff == true)
        guard case .override = s.status(at: noon, calendar: berlin) else {
            Issue.record("status is not .override")
            return
        }
        #expect(s.led(noon))
        // Selecting another display does not change the LED.
        s.apply(.selectDisplay("B"), at: noon)
        #expect(s.led(noon))
        // Resume clears it.
        s.apply(.selectDisplay("A"), .resumeSchedule, at: noon)
        #expect(s.config.displays["A"]?.override == nil)
        #expect(!s.led(noon))
    }

    @Test func statusSourceWinsOverOtherOverrides() {
        var s = auto(syncDisplays: false, selected: "A")
        s.apply(.setMagSafeLEDOff(true), .selectDisplay("B"), .setMagSafeLEDOff(false), at: noon)
        #expect(!s.led(noon))
        s.apply(.selectDisplay("A"), at: noon)
        #expect(s.led(noon))
    }

    // MARK: - Keepable and Save

    @Test func keepable() {
        var s = auto()
        #expect(s.keepableMagSafeLEDOff(at: noon, calendar: berlin) == nil)
        // A slider-only override has no LED value of its own: nothing LED-wise to keep.
        s.apply(.setKelvin(2500), at: noon)
        #expect(s.keepableMagSafeLEDOff(at: noon, calendar: berlin) == nil)
        s.apply(.setMagSafeLEDOff(true), at: noon)
        #expect(s.keepableMagSafeLEDOff(at: noon, calendar: berlin) == true)
        s.apply(.setMagSafeLEDOff(false), at: noon)
        #expect(s.keepableMagSafeLEDOff(at: noon, calendar: berlin) == false)
    }

    /// Leaving Night, the LED stays off until the fade ends. A slider move during that fade must not
    /// copy "off" into Morning on Save: only an LED value the user set is kept.
    @Test func sliderOnlySaveDuringFadeOutOfNightKeepsThePhasesLED() {
        var s = auto()
        s.apply(.setKelvin(3000), at: morningFadeMid)
        #expect(s.led(morningFadeMid))
        s.apply(.saveCurrentToProfile(.morning), at: morningFadeMid)
        #expect(!s.config.schedule.morning.magSafeLEDOff)
    }

    @Test func saveCopiesTheLED() {
        var s = auto()
        s.apply(.setMagSafeLEDOff(true), .saveCurrentToProfile(.day), at: noon)
        #expect(s.config.schedule.day.magSafeLEDOff)
        #expect(s.config.override == nil)
        #expect(s.led(noon))
        // A slider-only override saves the LED it shows (here the schedule's): Night keeps "off".
        var t = auto()
        t.apply(.setKelvin(2000), .saveCurrentToProfile(.night), at: at(23, 30))
        #expect(t.config.schedule.night.magSafeLEDOff)
    }

    @Test func saveWithSyncOffCopiesTheSelectedDisplaysLED() {
        var s = auto(syncDisplays: false, selected: "A")
        s.apply(.setKelvin(2000), .setMagSafeLEDOff(true), .saveCurrentToProfile(.evening), at: noon)
        #expect(s.config.schedule.evening.magSafeLEDOff)
        #expect(s.config.schedule.evening.adjustment.kelvin == 2000)
    }

    @Test func manualSaveCopiesTheManualLED() {
        var s = auto()
        s.apply(.setAutomatic(false), .setMagSafeLEDOff(true), .saveCurrentToProfile(.morning), at: noon)
        #expect(s.config.schedule.morning.magSafeLEDOff)
    }
}

@Suite struct MagSafeLEDEvaluationTests {
    /// A slider-only override hides the schedule's next update, but the LED still follows the schedule:
    /// the next evaluation is the start of the Night fade, where the LED goes off.
    @Test func sliderOverrideWakesAtTheLEDChange() {
        var s = auto()
        s.apply(.setKelvin(3000), at: at(21, 30))
        #expect(s.nextEvaluationDate(after: at(21, 30), calendar: berlin) == nightFadeStart)
    }

    @Test func overrideWithItsOwnLEDValueKeepsItsExpiry() throws {
        var s = auto()
        s.apply(.setMagSafeLEDOff(false), at: at(21, 30))
        let expiry = try #require(s.config.override?.expiresAt)
        #expect(s.nextEvaluationDate(after: at(21, 30), calendar: berlin) == expiry)
    }

    @Test func inFadeOutOfNightWakesAtTheFadeEnd() {
        var s = auto()
        s.apply(.setKelvin(3000), at: morningFadeMid)
        #expect(s.nextEvaluationDate(after: morningFadeMid, calendar: berlin) == morningFadeEnd)
    }

    @Test func noLEDChangeAddsNothing() throws {
        var s = auto()
        s.apply(.setKelvin(3000), at: noon)
        let expiry = try #require(s.config.override?.expiresAt)
        #expect(s.nextEvaluationDate(after: noon, calendar: berlin) == expiry)
    }
}
