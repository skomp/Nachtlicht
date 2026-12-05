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
    /// becoming `automatic == false`; the schedule takes its defaults.
    public static func migrate(data: Data, fromVersion: Int) -> NachtlichtConfig? {
        guard fromVersion == 1 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let v1 = try? decoder.decode(V1.self, from: data) else { return nil }
        return NachtlichtConfig(
            manual: v1.manual,
            safetyFloor: v1.safetyFloor,
            disabledUntil: v1.disabledUntil,
            disabledIndefinitely: v1.disabledIndefinitely,
            automatic: false)
    }
}
