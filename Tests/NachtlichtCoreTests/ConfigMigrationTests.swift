import Foundation
import Testing
@testable import NachtlichtCore

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-mig-\(UUID().uuidString)")
}

@Suite struct ConfigMigrationTests {
    @Test func migratesOwnersM1File() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = """
        {"disabledIndefinitely":false,"disabledUntil":"2026-12-05T16:34:17Z","manual":{"brightness":0.34721403301886794,\
        "deepRed":0,"kelvin":1344.3722345132742},"safetyFloor":0.03,"schemaVersion":1}
        """
        try Data(json.utf8).write(to: dir.appendingPathComponent("config.json"))
        let result = ConfigStore(directory: dir).load()
        #expect(!result.recovered)
        #expect(result.config.schemaVersion == 2)
        #expect(!result.config.automatic)
        #expect(abs(result.config.manual.kelvin - 1344.3722345132742) < 1e-6)
        #expect(abs(result.config.manual.brightness - 0.34721403301886794) < 1e-9)
        #expect(result.config.disabledUntil == ISO8601DateFormatter().date(from: "2026-12-05T16:34:17Z"))
        #expect(result.config.safetyFloor == 0.03)
        #expect(!result.config.disabledIndefinitely)
        #expect(result.config.schedule == .defaults)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json.corrupt").path))
        // Not written back until the next save.
        #expect(try String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8) == json)
    }

    @Test func v2RoundTrip() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = NachtlichtConfig.defaults
        config.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        config.schedule.evening.start = .sunset(offsetMinutes: -45)
        config.schedule.night.transitionMinutes = 74
        config.schedule.wake = TimeOfDay(hour: 6, minute: 41)
        config.automatic = false
        config.override = ManualOverride(
            adjustment: DisplayAdjustment(kelvin: 2711, deepRed: 0.27, brightness: 0.43),
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000))
        config.overrideExpiry = .afterMinutes(37)
        let store = ConfigStore(directory: dir)
        try store.save(config)
        let result = store.load()
        #expect(!result.recovered)
        #expect(result.config == config)
        #expect(result.config.schedule.location == GeoLocation(latitude: 52.52, longitude: 13.405))
    }

    @Test func newerSchemaStillCorrupt() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let text = "{\"schemaVersion\":3,\"future\":true}"
        try Data(text.utf8).write(to: dir.appendingPathComponent("config.json"))
        let result = ConfigStore(directory: dir).load()
        #expect(result.recovered)
        #expect(result.config == .defaults)
        #expect(try String(contentsOf: dir.appendingPathComponent("config.json.corrupt"), encoding: .utf8) == text)
    }

    @Test func clampsOnInit() {
        let t = TimeOfDay(hour: 25, minute: -3)
        #expect(t.hour == 23 && t.minute == 0)
        let g = GeoLocation(latitude: 91.7, longitude: .nan)
        #expect(g.latitude == 90 && g.longitude == 0)
        #expect(ProfileSettings(adjustment: .neutral, start: .clock(t), transitionMinutes: 300).transitionMinutes == 240)
        #expect(ProfileSettings(adjustment: .neutral, start: .clock(t), transitionMinutes: -5).transitionMinutes == 0)
    }

    @Test func decodedValuesAreClamped() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = NachtlichtConfig.defaults
        config.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        config.overrideExpiry = .afterMinutes(5)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var text = String(decoding: try encoder.encode(config), as: UTF8.self)
        for (from, to) in [
            ("\"hour\":23", "\"hour\":25"),
            ("\"latitude\":52.52", "\"latitude\":200"),
            ("\"transitionMinutes\":45", "\"transitionMinutes\":300"),
            ("\"sunset\":{\"offsetMinutes\":-30}", "\"sunset\":{\"offsetMinutes\":99999}"),
            ("\"afterMinutes\":{\"_0\":5}", "\"afterMinutes\":{\"_0\":-5}"),
        ] {
            #expect(text.contains(from), "fixture missing \(from)")
            text = text.replacingOccurrences(of: from, with: to)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: dir.appendingPathComponent("config.json"))
        let result = ConfigStore(directory: dir).load()
        #expect(!result.recovered)
        #expect(result.config.schedule.bedtime.hour == 23)
        #expect(result.config.schedule.location?.latitude == 90)
        #expect(result.config.schedule.night.transitionMinutes == 240)
        #expect(result.config.schedule.evening.start == .sunset(offsetMinutes: 720))
        #expect(result.config.overrideExpiry == .afterMinutes(0))
    }

    @Test func defaultsMatchPlan() {
        let c = NachtlichtConfig.defaults
        #expect(c.schemaVersion == 2)
        #expect(c.automatic)
        #expect(c.overrideExpiry == .nextProfileChange)
        #expect(c.override == nil)
        let s = c.schedule
        #expect(s.morning.start == .wake(offsetMinutes: 0))
        #expect(s.morning.adjustment == DisplayAdjustment(kelvin: 4500, deepRed: 0, brightness: 0.9))
        #expect(s.morning.transitionMinutes == 30)
        #expect(s.day.start == .sunrise(offsetMinutes: 60))
        #expect(s.day.adjustment == DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: 1.0))
        #expect(s.day.transitionMinutes == 60)
        #expect(s.evening.start == .sunset(offsetMinutes: -30))
        #expect(s.evening.adjustment == DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 0.9))
        #expect(s.evening.transitionMinutes == 60)
        #expect(s.night.start == .bedtime(offsetMinutes: -60))
        #expect(s.night.adjustment == DisplayAdjustment(kelvin: 1900, deepRed: 0, brightness: 0.6))
        #expect(s.night.transitionMinutes == 45)
        #expect(s.bedtime == TimeOfDay(hour: 23, minute: 0))
        #expect(s.wake == TimeOfDay(hour: 7, minute: 0))
        #expect(s.location == nil)
        #expect(ProfileKind.allCases == [.morning, .day, .evening, .night])
        #expect(s[.morning] == s.morning && s[.day] == s.day && s[.evening] == s.evening && s[.night] == s.night)
    }
}
