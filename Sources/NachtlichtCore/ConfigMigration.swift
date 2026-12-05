import Foundation

/// Upgrades older config files to the current schema.
public enum ConfigMigration {
    private struct V1: Decodable {
        var manual: DisplayAdjustment
        var safetyFloor: Double
        var disabledUntil: Date?
        var disabledIndefinitely: Bool
    }

    /// Returns nil when the data cannot be read as the given version. A v1 file keeps its manual values by
    /// becoming `automatic == false`; the schedule takes its defaults. v1 goes through v2 to v3. A v2 file
    /// keeps every field and gains the v3 defaults (displays synced, no displays or exceptions, default shortcuts).
    public static func migrate(data: Data, fromVersion: Int) -> NachtlichtConfig? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        switch fromVersion {
        case 1:
            guard let v1 = try? decoder.decode(V1.self, from: data) else { return nil }
            return NachtlichtConfig(
                manual: v1.manual,
                safetyFloor: v1.safetyFloor,
                disabledUntil: v1.disabledUntil,
                disabledIndefinitely: v1.disabledIndefinitely,
                automatic: false)
        case 2:
            // The v2 shape is a subset of v3; the v3 fields are absent and decode to their defaults.
            guard var config = try? decoder.decode(NachtlichtConfig.self, from: data) else { return nil }
            config.schemaVersion = NachtlichtConfig.currentSchemaVersion
            config.syncDisplays = true
            config.displays = [:]
            config.exceptions = []
            config.shortcuts = Shortcuts.defaults
            return config
        default: return nil
        }
    }
}
