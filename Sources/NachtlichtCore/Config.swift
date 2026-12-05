import Foundation

/// Persisted user settings. Deep red on/off is `manual.deepRed` (1 or 0; profiles may use fractions).
public struct NachtlichtConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var manual: DisplayAdjustment
    public var safetyFloor: Double
    public var disabledUntil: Date?
    public var disabledIndefinitely: Bool
    public var automatic: Bool
    public var schedule: ScheduleConfig
    public var `override`: ManualOverride?
    public var overrideExpiry: OverrideExpiry

    public init(
        schemaVersion: Int = NachtlichtConfig.currentSchemaVersion,
        manual: DisplayAdjustment,
        safetyFloor: Double,
        disabledUntil: Date? = nil,
        disabledIndefinitely: Bool = false,
        automatic: Bool = true,
        schedule: ScheduleConfig = .defaults,
        override: ManualOverride? = nil,
        overrideExpiry: OverrideExpiry = .nextProfileChange
    ) {
        self.schemaVersion = schemaVersion
        self.manual = manual
        self.safetyFloor = safetyFloor
        self.disabledUntil = disabledUntil
        self.disabledIndefinitely = disabledIndefinitely
        self.automatic = automatic
        self.schedule = schedule
        self.override = `override`
        self.overrideExpiry = overrideExpiry
    }

    public static let defaults = NachtlichtConfig(
        manual: DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 1),
        safetyFloor: SafetyFloor.default)
}
