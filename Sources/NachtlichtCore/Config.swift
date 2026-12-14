import Foundation

/// Persisted user settings. Deep red on/off is `manual.deepRed` (1 or 0; profiles may use fractions).
public struct NachtlichtConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 3

    public var schemaVersion: Int
    public var manual: DisplayAdjustment
    public var safetyFloor: Double
    public var disabledUntil: Date?
    public var disabledIndefinitely: Bool
    public var automatic: Bool
    public var schedule: ScheduleConfig
    public var `override`: ManualOverride?
    public var overrideExpiry: OverrideExpiry
    public var syncDisplays: Bool
    public var displays: [DisplayKey: DisplaySettings]
    public var exceptions: [AppException]
    /// A missing action means "no shortcut".
    public var shortcuts: [ShortcutAction: KeyCombo]
    public var ambient: AmbientSettings
    public var flicker: FlickerSettings
    /// The MagSafe LED in manual mode (Follow schedule off). False: macOS decides.
    public var manualMagSafeLEDOff: Bool
    /// The next phase started early (automatic mode). Absent: none.
    public var earlyStart: EarlyStart?

    public init(
        schemaVersion: Int = NachtlichtConfig.currentSchemaVersion,
        manual: DisplayAdjustment,
        safetyFloor: Double,
        disabledUntil: Date? = nil,
        disabledIndefinitely: Bool = false,
        automatic: Bool = true,
        schedule: ScheduleConfig = .defaults,
        override: ManualOverride? = nil,
        overrideExpiry: OverrideExpiry = .nextProfileChange,
        syncDisplays: Bool = true,
        displays: [DisplayKey: DisplaySettings] = [:],
        exceptions: [AppException] = [],
        shortcuts: [ShortcutAction: KeyCombo] = Shortcuts.defaults,
        ambient: AmbientSettings = AmbientSettings(),
        flicker: FlickerSettings = FlickerSettings(),
        manualMagSafeLEDOff: Bool = false,
        earlyStart: EarlyStart? = nil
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
        self.syncDisplays = syncDisplays
        self.displays = displays
        self.exceptions = exceptions
        self.shortcuts = shortcuts
        self.ambient = ambient
        self.flicker = flicker
        self.manualMagSafeLEDOff = manualMagSafeLEDOff
        self.earlyStart = earlyStart
    }

    /// The config with every load-time invariant applied: clamped floor and expiry, and the emergency reset
    /// always bound (it is the way out of a bad adjustment, so a missing binding is restored to the default).
    public func normalized() -> NachtlichtConfig {
        var c = self
        c.safetyFloor = SafetyFloor.clamp(c.safetyFloor)
        c.overrideExpiry = c.overrideExpiry.sanitized
        if c.shortcuts[.emergencyReset] == nil { c.shortcuts[.emergencyReset] = Shortcuts.defaults[.emergencyReset] }
        c.ambient = c.ambient.normalized()
        c.flicker = c.flicker.normalized()
        return c
    }

    // Shortcuts are stored as an object keyed by action name (synthesised Codable would write an
    // alternating key/value array). Unknown action names are ignored. Fields added in v3 default when absent,
    // as do `manualMagSafeLEDOff` and `earlyStart` (added without a schema bump).
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, manual, safetyFloor, disabledUntil, disabledIndefinitely, automatic, schedule
        case `override`, overrideExpiry, syncDisplays, displays, exceptions, shortcuts
        case ambient, flicker, manualMagSafeLEDOff, earlyStart
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        manual = try c.decode(DisplayAdjustment.self, forKey: .manual)
        safetyFloor = try c.decode(Double.self, forKey: .safetyFloor)
        disabledUntil = try c.decodeIfPresent(Date.self, forKey: .disabledUntil)
        disabledIndefinitely = try c.decode(Bool.self, forKey: .disabledIndefinitely)
        automatic = try c.decode(Bool.self, forKey: .automatic)
        schedule = try c.decode(ScheduleConfig.self, forKey: .schedule)
        `override` = try c.decodeIfPresent(ManualOverride.self, forKey: .override)
        overrideExpiry = try c.decode(OverrideExpiry.self, forKey: .overrideExpiry)
        syncDisplays = try c.decodeIfPresent(Bool.self, forKey: .syncDisplays) ?? true
        displays = try c.decodeIfPresent([DisplayKey: DisplaySettings].self, forKey: .displays) ?? [:]
        exceptions = try c.decodeIfPresent([AppException].self, forKey: .exceptions) ?? []
        if let raw = try c.decodeIfPresent([String: KeyCombo].self, forKey: .shortcuts) {
            shortcuts = Dictionary(
                uniqueKeysWithValues: raw.compactMap { name, combo in
                    ShortcutAction(rawValue: name).map { ($0, combo) }
                })
        } else {
            shortcuts = Shortcuts.defaults
        }
        ambient = try c.decodeIfPresent(AmbientSettings.self, forKey: .ambient) ?? AmbientSettings()
        flicker = try c.decodeIfPresent(FlickerSettings.self, forKey: .flicker) ?? FlickerSettings()
        manualMagSafeLEDOff = try c.decodeIfPresent(Bool.self, forKey: .manualMagSafeLEDOff) ?? false
        earlyStart = try c.decodeIfPresent(EarlyStart.self, forKey: .earlyStart)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(manual, forKey: .manual)
        try c.encode(safetyFloor, forKey: .safetyFloor)
        try c.encodeIfPresent(disabledUntil, forKey: .disabledUntil)
        try c.encode(disabledIndefinitely, forKey: .disabledIndefinitely)
        try c.encode(automatic, forKey: .automatic)
        try c.encode(schedule, forKey: .schedule)
        try c.encodeIfPresent(`override`, forKey: .override)
        try c.encode(overrideExpiry, forKey: .overrideExpiry)
        try c.encode(syncDisplays, forKey: .syncDisplays)
        try c.encode(displays, forKey: .displays)
        try c.encode(exceptions, forKey: .exceptions)
        try c.encode(Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) }), forKey: .shortcuts)
        try c.encode(ambient, forKey: .ambient)
        try c.encode(flicker, forKey: .flicker)
        try c.encode(manualMagSafeLEDOff, forKey: .manualMagSafeLEDOff)
        try c.encodeIfPresent(earlyStart, forKey: .earlyStart)
    }

    public static let defaults = NachtlichtConfig(
        manual: DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 1),
        safetyFloor: SafetyFloor.default)
}
