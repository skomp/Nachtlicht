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
}

public enum Anchor: Codable, Equatable, Sendable {
    case sunrise(offsetMinutes: Int)
    case sunset(offsetMinutes: Int)
    case clock(TimeOfDay)
    case bedtime(offsetMinutes: Int)
    case wake(offsetMinutes: Int)
}

public struct GeoLocation: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude.isFinite ? min(max(latitude, -90), 90) : 0
        self.longitude = longitude.isFinite ? min(max(longitude, -180), 180) : 0
    }
}

public struct ProfileSettings: Codable, Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    public var start: Anchor
    public var transitionMinutes: Int

    public init(adjustment: DisplayAdjustment, start: Anchor, transitionMinutes: Int) {
        self.adjustment = adjustment
        self.start = start
        self.transitionMinutes = min(max(transitionMinutes, 0), 240)
    }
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
            start: .sunrise(offsetMinutes: 60), transitionMinutes: 60),
        evening: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 0.9),
            start: .sunset(offsetMinutes: -30), transitionMinutes: 60),
        night: ProfileSettings(
            adjustment: DisplayAdjustment(kelvin: 1900, deepRed: 0, brightness: 0.6),
            start: .bedtime(offsetMinutes: -60), transitionMinutes: 45),
        bedtime: TimeOfDay(hour: 23, minute: 0),
        wake: TimeOfDay(hour: 7, minute: 0),
        location: nil)
}

public enum OverrideExpiry: Codable, Equatable, Sendable {
    case nextProfileChange
    case afterMinutes(Int)
    case never
}

public struct ManualOverride: Codable, Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    public var expiresAt: Date?

    public init(adjustment: DisplayAdjustment, expiresAt: Date? = nil) {
        self.adjustment = adjustment
        self.expiresAt = expiresAt
    }
}
