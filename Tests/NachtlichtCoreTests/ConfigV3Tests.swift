import Foundation
import Testing
@testable import NachtlichtCore

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-v3-\(UUID().uuidString)")
}

private func write(_ text: String, to dir: URL) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: dir.appendingPathComponent("config.json"))
}

@Suite struct ConfigV3Tests {
    /// A real M2 (schemaVersion 2) file, as the M2 encoder wrote it. Pins the on-disk format.
    static let v2JSON = """
    {"automatic":true,"disabledIndefinitely":false,"manual":{"brightness":0.81,"deepRed":0.13,"kelvin":2711},\
    "override":{"adjustment":{"brightness":0.43,"deepRed":0.27,"kelvin":2711},"expiresAt":"2026-12-06T21:00:00Z"},\
    "overrideExpiry":{"nextProfileChange":{}},"safetyFloor":0.04,"schedule":{"bedtime":{"hour":23,"minute":0},\
    "day":{"adjustment":{"brightness":1,"deepRed":0,"kelvin":6500},"start":{"sunrise":{"offsetMinutes":0}},"transitionMinutes":60},\
    "evening":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":3400},"start":{"sunset":{"offsetMinutes":0}},"transitionMinutes":60},\
    "location":{"latitude":52.52,"longitude":13.405},\
    "morning":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":4500},"start":{"wake":{"offsetMinutes":0}},"transitionMinutes":30},\
    "night":{"adjustment":{"brightness":0.6,"deepRed":0,"kelvin":1900},"start":{"bedtime":{"offsetMinutes":-60}},"transitionMinutes":45},\
    "wake":{"hour":7,"minute":0}},"schemaVersion":2}
    """

    @Test func migratesV2() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(Self.v2JSON, to: dir)
        let result = ConfigStore(directory: dir).load()
        let c = result.config
        #expect(!result.recovered)
        #expect(c.schemaVersion == 3)
        #expect(c.automatic)
        #expect(!c.disabledIndefinitely && c.disabledUntil == nil)
        #expect(c.manual == DisplayAdjustment(kelvin: 2711, deepRed: 0.13, brightness: 0.81))
        #expect(c.safetyFloor == 0.04)
        #expect(c.overrideExpiry == .nextProfileChange)
        #expect(c.override == ManualOverride(
            adjustment: DisplayAdjustment(kelvin: 2711, deepRed: 0.27, brightness: 0.43),
            expiresAt: ISO8601DateFormatter().date(from: "2026-12-06T21:00:00Z")))
        var expected = ScheduleConfig.defaults
        expected.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        #expect(c.schedule == expected)
        #expect(c.syncDisplays)
        #expect(c.displays.isEmpty)
        #expect(c.exceptions.isEmpty)
        #expect(c.shortcuts == Shortcuts.defaults)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json.corrupt").path))
    }

    @Test func migratesOwnersM1FileThroughV2() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write("""
        {"disabledIndefinitely":false,"disabledUntil":"2026-12-05T16:34:17Z","manual":{"brightness":0.34721403301886794,\
        "deepRed":0,"kelvin":1344.3722345132742},"safetyFloor":0.03,"schemaVersion":1}
        """, to: dir)
        let result = ConfigStore(directory: dir).load()
        let c = result.config
        #expect(!result.recovered)
        #expect(c.schemaVersion == 3)
        #expect(!c.automatic)
        #expect(abs(c.manual.kelvin - 1344.3722345132742) < 1e-6)
        #expect(abs(c.manual.brightness - 0.34721403301886794) < 1e-9)
        #expect(c.schedule == .defaults)
        #expect(c.syncDisplays && c.displays.isEmpty && c.exceptions.isEmpty)
        #expect(c.shortcuts == Shortcuts.defaults)
    }

    @Test func v3RoundTrip() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = NachtlichtConfig.defaults
        config.syncDisplays = false
        config.displays = [
            "11111111-2222-3333-4444-555555555555": DisplaySettings(name: "Built-in Display"),
            "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE": DisplaySettings(
                name: "Studio Display", excluded: true, renderer: .overlay,
                override: ManualOverride(
                    adjustment: DisplayAdjustment(kelvin: 2711, deepRed: 0.27, brightness: 0.37),
                    expiresAt: Date(timeIntervalSince1970: 1_800_000_000))),
        ]
        config.exceptions = [AppException(bundleID: "com.apple.FinalCut", name: "Final Cut Pro")]
        config.shortcuts[.toggleDisable] = nil
        config.shortcuts[.toggleDeepRed] = KeyCombo(keyCode: 0x28, modifiers: 0x100 | 0x800 | 0x1000)
        let store = ConfigStore(directory: dir)
        try store.save(config)
        let result = store.load()
        #expect(!result.recovered)
        #expect(result.config == config)
        #expect(result.config.shortcuts[.toggleDisable] == nil)
        #expect(result.config.shortcuts[.toggleDeepRed]?.displayString == "⌃⌥⌘K")
        // Readable JSON: shortcuts are an object keyed by action name.
        let text = try String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8)
        #expect(text.contains("\"emergencyReset\""))
        #expect(text.contains("\"schemaVersion\" : 3"))
    }

    @Test func unknownShortcutActionIgnored() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        try store.save(.defaults)
        let url = dir.appendingPathComponent("config.json")
        let text = try String(contentsOf: url, encoding: .utf8).replacingOccurrences(
            of: "\"warmer\"", with: "\"teleport\"")
        #expect(text.contains("teleport"))
        try write(text, to: dir)
        let result = store.load()
        #expect(!result.recovered)
        #expect(result.config.shortcuts[.warmer] == nil)
        #expect(result.config.shortcuts[.cooler] == Shortcuts.defaults[.cooler])
    }

    @Test func emergencyResetAlwaysBoundAfterLoad() throws {
        let reset = Shortcuts.defaults[.emergencyReset]
        let cases = [
            "{}",
            "{\"teleport\":{\"keyCode\":1,\"modifiers\":2}}",
            "{\"warmer\":{\"keyCode\":40,\"modifiers\":256}}",
        ]
        for object in cases {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            let store = ConfigStore(directory: dir)
            try store.save(.defaults)
            var text = try String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8)
            let start = try #require(text.range(of: "\"shortcuts\" : {"))
            let end = try #require(text.range(of: "\n  }", range: start.upperBound..<text.endIndex))
            text.replaceSubrange(start.lowerBound..<end.upperBound, with: "\"shortcuts\" : \(object)")
            try write(text, to: dir)
            let result = store.load()
            #expect(!result.recovered, "\(object)")
            #expect(result.config.shortcuts[.emergencyReset] == reset, "\(object)")
            #expect(result.config.shortcuts[.cooler] == nil, "\(object)")
        }
    }

    @Test func v2MigrationClampsValues() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = Self.v2JSON
            .replacingOccurrences(of: "\"safetyFloor\":0.04", with: "\"safetyFloor\":0")
            .replacingOccurrences(of: "{\"nextProfileChange\":{}}", with: "{\"afterMinutes\":{\"_0\":0}}")
        #expect(text.contains("\"safetyFloor\":0,") && text.contains("afterMinutes"))
        try write(text, to: dir)
        let result = ConfigStore(directory: dir).load()
        #expect(!result.recovered)
        #expect(result.config.schemaVersion == 3)
        #expect(result.config.safetyFloor == 0.01)
        #expect(result.config.overrideExpiry == .afterMinutes(1))
    }

    @Test func displayStrings() {
        #expect(Shortcuts.defaults[.emergencyReset]?.displayString == "⌃⌥⌘0")
        #expect(Shortcuts.defaults[.warmer]?.displayString == "⌃⌥⌘←")
        #expect(Shortcuts.defaults[.cooler]?.displayString == "⌃⌥⌘→")
        #expect(Shortcuts.defaults[.brighter]?.displayString == "⌃⌥⌘↑")
        #expect(Shortcuts.defaults[.dimmer]?.displayString == "⌃⌥⌘↓")
        #expect(Shortcuts.defaults[.toggleDeepRed]?.displayString == "⌃⌥⌘D")
        #expect(Shortcuts.defaults[.toggleDisable]?.displayString == "⌃⌥⌘P")
        #expect(KeyCombo(keyCode: 0x28, modifiers: 0x200 | 0x100).displayString == "⇧⌘K")
        #expect(KeyCombo(keyCode: 0x7A, modifiers: 0x100).displayString == "⌘ Key 122")
    }

    @Test func defaultsV3() {
        #expect(NachtlichtConfig.currentSchemaVersion == 3)
        // Every action has a default except Start next phase, which is unbound until the user sets one.
        #expect(Shortcuts.defaults.count == ShortcutAction.allCases.count - 1)
        #expect(Shortcuts.defaults[.startNextPhase] == nil)
        let json = #"{"startNextPhase":{"keyCode":45,"modifiers":6400}}"#.data(using: .utf8)!
        #expect(try! JSONDecoder().decode([String: KeyCombo].self, from: json).keys.compactMap(ShortcutAction.init(rawValue:))
            == [.startNextPhase])
        #expect(Shortcuts.warmerStepMired == 25)
        #expect(Shortcuts.brightnessStep == 0.05)
        #expect(NachtlichtConfig.defaults.syncDisplays)
        let d = DisplaySettings(name: "X")
        #expect(!d.excluded && d.renderer == .automatic && d.override == nil)
    }
}
