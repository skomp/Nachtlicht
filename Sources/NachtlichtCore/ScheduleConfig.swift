import Foundation

public enum ProfileKind: String, CaseIterable, Codable, Equatable, Sendable {
    case morning, day, evening, night
}

public struct TimeOfDay: Codable, Equatable, Sendable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(hour: try c.decode(Int.self, forKey: .hour), minute: try c.decode(Int.self, forKey: .minute))
    }

    private enum CodingKeys: String, CodingKey { case hour, minute }
}

public enum Anchor: Codable, Equatable, Sendable {
    case sunrise(offsetMinutes: Int)
    case sunset(offsetMinutes: Int)
    case clock(TimeOfDay)
    case bedtime(offsetMinutes: Int)
    case wake(offsetMinutes: Int)

    public static let maxOffsetMinutes = 720

    /// The anchor with its offset clamped to ±720 minutes.
    public var sanitized: Anchor {
        func c(_ v: Int) -> Int { min(max(v, -Anchor.maxOffsetMinutes), Anchor.maxOffsetMinutes) }
        switch self {
        case .sunrise(let o): return .sunrise(offsetMinutes: c(o))
        case .sunset(let o): return .sunset(offsetMinutes: c(o))
        case .clock(let t): return .clock(t)
        case .bedtime(let o): return .bedtime(offsetMinutes: c(o))
        case .wake(let o): return .wake(offsetMinutes: c(o))
        }
    }
}

public struct GeoLocation: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude.isFinite ? min(max(latitude, -90), 90) : 0
        self.longitude = longitude.isFinite ? min(max(longitude, -180), 180) : 0
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            latitude: try c.decode(Double.self, forKey: .latitude),
            longitude: try c.decode(Double.self, forKey: .longitude))
    }

    private enum CodingKeys: String, CodingKey { case latitude, longitude }
}

public struct ProfileSettings: Codable, Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    public var start: Anchor
    public var transitionMinutes: Int
    /// True: the MagSafe LED is off during this profile (charging continues). False: macOS decides.
    public var magSafeLEDOff: Bool

    public init(adjustment: DisplayAdjustment, start: Anchor, transitionMinutes: Int, magSafeLEDOff: Bool = false) {
        self.adjustment = adjustment
        self.start = start.sanitized
        self.transitionMinutes = min(max(transitionMinutes, 0), 240)
        self.magSafeLEDOff = magSafeLEDOff
    }

    /// A missing `magSafeLEDOff` reads as false here; `ScheduleConfig`'s decoder, which knows the kind,
    /// turns a missing one into the kind's default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            adjustment: try c.decode(DisplayAdjustment.self, forKey: .adjustment),
            start: try c.decode(Anchor.self, forKey: .start),
            transitionMinutes: try c.decode(Int.self, forKey: .transitionMinutes),
            magSafeLEDOff: try c.decodeIfPresent(Bool.self, forKey: .magSafeLEDOff) ?? false)
    }

    /// The LED default for a profile kind: off at night, macOS decides otherwise.
    public static func defaultMagSafeLEDOff(for kind: ProfileKind) -> Bool { kind == .night }

    private enum CodingKeys: String, CodingKey { case adjustment, start, transitionMinutes, magSafeLEDOff }
}

/// Reads only whether a profile object carries `magSafeLEDOff`.
private struct MagSafeLEDProbe: Decodable {
    var magSafeLEDOff: Bool?
}

public struct ScheduleConfig: Codable, Equatable, Sendable {
    public var morning: ProfileSettings
    public var day: ProfileSettings
    public var evening: ProfileSettings
    public var night: ProfileSettings
    public var bedtime: TimeOfDay
    public var wake: TimeOfDay
    public var location: GeoLocation?

    public init(
        morning: ProfileSettings, day: ProfileSettings, evening: ProfileSettings, night: ProfileSettings,
        bedtime: TimeOfDay, wake: TimeOfDay, location: GeoLocation? = nil
    ) {
        self.morning = morning
        self.day = day
        self.evening = evening
        self.night = night
        self.bedtime = bedtime
        self.wake = wake
        self.location = location
    }

    private enum CodingKeys: String, CodingKey { case morning, day, evening, night, bedtime, wake, location }

    /// A profile without `magSafeLEDOff` (files written before the MagSafe option) takes its kind's default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func profile(_ key: CodingKeys, _ kind: ProfileKind) throws -> ProfileSettings {
            var p = try c.decode(ProfileSettings.self, forKey: key)
            if try c.decode(MagSafeLEDProbe.self, forKey: key).magSafeLEDOff == nil {
                p.magSafeLEDOff = ProfileSettings.defaultMagSafeLEDOff(for: kind)
            }
            return p
        }
        self.init(
            morning: try profile(.morning, .morning),
            day: try profile(.day, .day),
            evening: try profile(.evening, .evening),
            night: try profile(.night, .night),
            bedtime: try c.decode(TimeOfDay.self, forKey: .bedtime),
            wake: try c.decode(TimeOfDay.self, forKey: .wake),
            location: try c.decodeIfPresent(GeoLocation.self, forKey: .location))
    }

    public subscript(kind: ProfileKind) -> ProfileSettings {
        get {
            switch kind {
            case .morning: morning
            case .day: day
            case .evening: evening
            case .night: night
            }
        }
        set {
            switch kind {
            case .morning: morning = newValue
            case .day: day = newValue
            case .evening: evening = newValue
            case .night: night = newValue
            }
        }
    }

    public static let defaults = ScheduleConfig(
        morning: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 4500, deepRed: 0, brightness: 0.9),
            start: .wake(offsetMinutes: 0), transitionMinutes: 30),
        day: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: 1.0),
            start: .sunrise(offsetMinutes: 0), transitionMinutes: 60),
        evening: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 0.9),
            start: .sunset(offsetMinutes: 0), transitionMinutes: 60),
        night: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 1900, deepRed: 0, brightness: 0.6),
            start: .bedtime(offsetMinutes: -60), transitionMinutes: 45, magSafeLEDOff: true),
        bedtime: TimeOfDay(hour: 23, minute: 0),
        wake: TimeOfDay(hour: 7, minute: 0),
        location: nil)
}

public enum OverrideExpiry: Codable, Equatable, Sendable {
    case nextProfileChange
    case afterMinutes(Int)
    case never

    public static let maxAfterMinutes = 10_080

    /// The expiry with `afterMinutes` clamped to 1...10080 (one week; 0 would make a slider edit expire at once).
    public var sanitized: OverrideExpiry {
        if case .afterMinutes(let m) = self { return .afterMinutes(min(max(m, 1), OverrideExpiry.maxAfterMinutes)) }
        return self
    }
}

public struct ManualOverride: Codable, Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    public var expiresAt: Date?
    /// The MagSafe LED value set from the popover while this override is in force; nil follows the schedule.
    public var magSafeLEDOff: Bool?

    public init(adjustment: DisplayAdjustment, expiresAt: Date? = nil, magSafeLEDOff: Bool? = nil) {
        self.adjustment = adjustment
        self.expiresAt = expiresAt
        self.magSafeLEDOff = magSafeLEDOff
    }

    /// Whether the override is still in force at `date`; it ends at `expiresAt` exactly.
    public func isActive(at date: Date) -> Bool {
        expiresAt.map { date < $0 } ?? true
    }
}
