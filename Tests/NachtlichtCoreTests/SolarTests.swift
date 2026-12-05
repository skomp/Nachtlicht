import Foundation
import Testing
@testable import NachtlichtCore

@Suite struct SolarTests {
    static func calendar(_ id: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: id)!
        return c
    }

    static let berlin = GeoLocation(latitude: 52.52, longitude: 13.405)
    static let tromso = GeoLocation(latitude: 69.65, longitude: 18.96)

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    /// Minutes by which `date` is after the given local clock time on its local day.
    static func minutes(_ date: Date, after hour: Int, _ minute: Int, _ cal: Calendar) -> Double {
        let start = cal.startOfDay(for: date)
        let ref = cal.date(bySettingHour: hour, minute: minute, second: 0, of: start)!
        return date.timeIntervalSince(ref) / 60
    }

    @Test func berlinSummer() throws {
        let cal = Self.calendar("Europe/Berlin")
        let t = try #require(Solar.times(on: Self.date(2026, 6, 21, 12, cal), at: Self.berlin, calendar: cal))
        #expect(abs(Self.minutes(t.sunrise, after: 4, 43, cal)) <= 3)
        #expect(abs(Self.minutes(t.sunset, after: 21, 33, cal)) <= 3)
    }

    @Test func berlinWinter() throws {
        let cal = Self.calendar("Europe/Berlin")
        let t = try #require(Solar.times(on: Self.date(2026, 12, 21, 12, cal), at: Self.berlin, calendar: cal))
        #expect(abs(Self.minutes(t.sunrise, after: 8, 16, cal)) <= 3)
        #expect(abs(Self.minutes(t.sunset, after: 15, 55, cal)) <= 3)
    }

    @Test func tromsoPolarNight() {
        let cal = Self.calendar("Europe/Oslo")
        #expect(Solar.times(on: Self.date(2026, 12, 21, 12, cal), at: Self.tromso, calendar: cal) == nil)
    }

    @Test func tromsoMidnightSun() {
        let cal = Self.calendar("Europe/Oslo")
        #expect(Solar.times(on: Self.date(2026, 6, 21, 12, cal), at: Self.tromso, calendar: cal) == nil)
    }

    @Test func dstDayStillLocal() throws {
        let cal = Self.calendar("Europe/Berlin")
        let day = Self.date(2027, 3, 28, 12, cal)
        let t = try #require(Solar.times(on: day, at: Self.berlin, calendar: cal))
        #expect(cal.isDate(t.sunrise, inSameDayAs: day))
        #expect(Self.minutes(t.sunrise, after: 6, 30, cal) >= 0)
        #expect(Self.minutes(t.sunrise, after: 7, 15, cal) <= 0)
    }

    @Test func sunriseBeforeSunset() throws {
        let cal = Self.calendar("Europe/Berlin")
        for month in 1...12 {
            let day = Self.date(2027, month, 17, 13, cal)
            let t = try #require(Solar.times(on: day, at: Self.berlin, calendar: cal))
            #expect(t.sunrise < t.sunset)
            #expect(cal.isDate(t.sunrise, inSameDayAs: day))
            #expect(cal.isDate(t.sunset, inSameDayAs: day))
        }
    }
}
