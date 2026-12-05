import Foundation

/// Persisted user settings. Deep red on/off is `manual.deepRed` (1 or 0; profiles may use fractions).
public struct NachtlichtConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var manual: DisplayAdjustment
    public var safetyFloor: Double
    public var disabledUntil: Date?
    public var disabledIndefinitely: Bool

    public init(
        schemaVersion: Int = NachtlichtConfig.currentSchemaVersion,
        manual: DisplayAdjustment,
        safetyFloor: Double,
        disabledUntil: Date? = nil,
        disabledIndefinitely: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.manual = manual
        self.safetyFloor = safetyFloor
        self.disabledUntil = disabledUntil
        self.disabledIndefinitely = disabledIndefinitely
    }

    public static let defaults = NachtlichtConfig(
        manual: DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 1),
        safetyFloor: SafetyFloor.default)
}
