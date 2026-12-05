import Foundation
import Testing
@testable import NachtlichtCore

@Suite struct ScheduleTests {
    static func calendar(_ id: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: id)!
        return c
    }

    static let berlinCal = calendar("Europe/Berlin")
    static let berlin = GeoLocation(latitude: 52.52, longitude: 13.405)
    static let tromso = GeoLocation(latitude: 69.65, longitude: 18.96)

    static func date(
        _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, _ s: Int = 0,
        _ cal: Calendar = berlinCal
    ) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    static func config(location: GeoLocation? = berlin) -> ScheduleConfig {
        var c = ScheduleConfig.defaults
        c.location = location
        return c
    }

    static func mired(_ k: Double) -> Double { 1e6 / k }

    static func start(_ kind: ProfileKind, _ starts: [(kind: ProfileKind, start: Date)]) -> Date? {
        starts.first { $0.kind == kind }?.start
    }

    // MARK: - Values

    @Test func winterDayValues() {
        let c = Self.config()
        let noon = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(noon.activeProfile == .day)
        #expect(noon.transitioningTo == nil)
        #expect(noon.adjustment == c.day.adjustment)
        #expect(noon.adjustment.kelvin == 6500)

        let evening = Schedule.target(at: Self.date(2026, 12, 21, 20), schedule: c, calendar: Self.berlinCal)
        #expect(evening.activeProfile == .evening)
        #expect(evening.transitioningTo == nil)
        #expect(evening.adjustment.kelvin == 3400)

        let night = Schedule.target(at: Self.date(2026, 12, 21, 23, 30), schedule: c, calendar: Self.berlinCal)
        #expect(night.activeProfile == .night)
        #expect(night.transitioningTo == nil)
        #expect(night.adjustment.kelvin == 1900)
        #expect(night.adjustment.brightness == 0.6)
    }

    @Test func transitionMidpointInMired() {
        let c = Self.config()
        let t = Self.date(2026, 12, 21, 21, 37, 30)
        let r = Schedule.target(at: t, schedule: c, calendar: Self.berlinCal)
        let expected = 1e6 / ((1e6 / 3400 + 1e6 / 1900) / 2)
        #expect(abs(expected - 2437.7) < 0.05)
        #expect(abs(r.adjustment.kelvin - expected) <= 0.5)
        #expect(abs(r.adjustment.brightness - 0.75) < 1e-9)
        #expect(r.activeProfile == .evening)
        #expect(r.transitioningTo == .night)
        #expect(r.nextUpdate == t.addingTimeInterval(15))
        // The next transition not yet started: into morning, 07:00 − 30 min on D+1.
        #expect(r.nextProfile == .morning)
        #expect(r.nextTransitionStart == Self.date(2026, 12, 22, 6, 30))
    }

    @Test func summerMorningCollapses() {
        let c = Self.config()
        let cal = Self.berlinCal
        let starts = Schedule.profileStarts(on: Self.date(2026, 6, 21, 12), schedule: c, calendar: cal)
        #expect(starts.map(\.kind) == [.day, .evening, .night])
        #expect(Self.start(.day, starts) == Self.date(2026, 6, 21, 7))

        let r659 = Schedule.target(at: Self.date(2026, 6, 21, 6, 59), schedule: c, calendar: cal)
        #expect(r659.activeProfile == .night)
        #expect(r659.transitioningTo == .day)
        #expect(r659.adjustment.kelvin > 1900 && r659.adjustment.kelvin < 6500)
        let r700 = Schedule.target(at: Self.date(2026, 6, 21, 7), schedule: c, calendar: cal)
        #expect(r700.activeProfile == .day)
        #expect(r700.transitioningTo == nil)
        #expect(r700.adjustment.kelvin == 6500)

        var t = Self.date(2026, 6, 21, 5)
        let end = Self.date(2026, 6, 21, 8)
        var prev = Schedule.target(at: t, schedule: c, calendar: cal)
        while t < end {
            t = t.addingTimeInterval(15)
            let cur = Schedule.target(at: t, schedule: c, calendar: cal)
            #expect(cur.activeProfile != .morning)
            #expect(cur.transitioningTo != .morning)
            #expect(abs(Self.mired(cur.adjustment.kelvin) - Self.mired(prev.adjustment.kelvin)) <= 40)
            prev = cur
        }
    }

    // MARK: - Fallbacks

    @Test func noLocationFallback() {
        let c = Self.config(location: nil)
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(Self.start(.day, starts) == Self.date(2026, 12, 21, 8))
        #expect(Self.start(.evening, starts) == Self.date(2026, 12, 21, 18, 30))
        let r = Schedule.target(at: Self.date(2026, 12, 21, 8), schedule: c, calendar: Self.berlinCal)
        #expect(r.activeProfile == .day)
    }

    @Test func polarFallback() {
        let cal = Self.calendar("Europe/Oslo")
        let c = Self.config(location: Self.tromso)
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12, 0, 0, cal), schedule: c, calendar: cal)
        #expect(Self.start(.day, starts) == Self.date(2026, 12, 21, 8, 0, 0, cal))
        #expect(Self.start(.evening, starts) == Self.date(2026, 12, 21, 18, 30, 0, cal))
    }

    // MARK: - DST

    /// Samples every 15 minutes and checks profile entries per local day and value continuity.
    static func checkDST(from: Date, to: Date, completeDays: [Date]) {
        let c = config()
        let cal = berlinCal
        let profiles = ProfileKind.allCases.map { c[$0].adjustment }
        let mireds = profiles.map { mired($0.kelvin) }
        let maxMired = mireds.max()! - mireds.min()!
        let brightness = profiles.map(\.brightness)
        let maxBrightness = brightness.max()! - brightness.min()!

        var entries: [Date: [ProfileKind: Int]] = [:]
        var t = from
        var prev = Schedule.target(at: t, schedule: c, calendar: cal)
        while t < to {
            t = t.addingTimeInterval(15 * 60)
            let cur = Schedule.target(at: t, schedule: c, calendar: cal)
            if cur.activeProfile != prev.activeProfile {
                entries[cal.startOfDay(for: t), default: [:]][cur.activeProfile, default: 0] += 1
            }
            #expect(abs(mired(cur.adjustment.kelvin) - mired(prev.adjustment.kelvin)) <= maxMired + 1e-9)
            #expect(abs(cur.adjustment.brightness - prev.adjustment.brightness) <= maxBrightness + 1e-9)
            #expect(cur.nextUpdate > t)
            prev = cur
        }
        for (day, counts) in entries {
            for (kind, n) in counts {
                #expect(n <= 1, "\(kind) entered \(n) times on \(day)")
            }
        }
        for day in completeDays {
            let counts = entries[cal.startOfDay(for: day)] ?? [:]
            for kind in ProfileKind.allCases {
                #expect(counts[kind] == 1, "\(kind) on \(day): \(counts[kind] ?? 0)")
            }
            let starts = Schedule.profileStarts(on: day, schedule: c, calendar: cal)
            #expect(starts.map(\.kind) == ProfileKind.allCases)
        }
    }

    @Test func dstSpringForward() {
        Self.checkDST(
            from: Self.date(2027, 3, 27, 12), to: Self.date(2027, 3, 29, 12),
            completeDays: [Self.date(2027, 3, 28, 12)])
        // Morning starts at wake 07:00 CEST on the short day.
        let starts = Schedule.profileStarts(on: Self.date(2027, 3, 28, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(Self.start(.morning, starts) == Self.date(2027, 3, 28, 7))
    }

    @Test func dstFallBack() {
        Self.checkDST(
            from: Self.date(2027, 10, 30, 12), to: Self.date(2027, 11, 1, 12),
            completeDays: [Self.date(2027, 10, 31, 12)])
        let starts = Schedule.profileStarts(on: Self.date(2027, 10, 31, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(Self.start(.morning, starts) == Self.date(2027, 10, 31, 7))
    }

    @Test func nonexistentLocalTimeUsesNextTime() {
        var c = Self.config()
        c.morning = ProfileSettings(
            adjustment: c.morning.adjustment, start: .clock(TimeOfDay(hour: 2, minute: 30)), transitionMinutes: 30)
        let starts = Schedule.profileStarts(on: Self.date(2027, 3, 28, 12), schedule: c, calendar: Self.berlinCal)
        // 02:30 does not exist on 2027-03-28 in Berlin; .nextTime gives 03:00 CEST.
        #expect(Self.start(.morning, starts) == Self.date(2027, 3, 28, 3))
    }

    // MARK: - Calendar and anchors

    @Test func timeZoneChange() {
        let c = Self.config(location: nil)
        let instant = Self.date(2026, 12, 21, 22)
        let inBerlin = Schedule.target(at: instant, schedule: c, calendar: Self.berlinCal)
        #expect(inBerlin.activeProfile == .night)
        let inNewYork = Schedule.target(at: instant, schedule: c, calendar: Self.calendar("America/New_York"))
        #expect(inNewYork.activeProfile == .day)
        #expect(inNewYork.transitioningTo == nil)
    }

    @Test func bedtimeAfterMidnight() {
        var c = Self.config()
        c.bedtime = TimeOfDay(hour: 0, minute: 30)
        c.wake = TimeOfDay(hour: 7, minute: 30)
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(Self.start(.night, starts) == Self.date(2026, 12, 21, 23, 30))

        let r2300 = Schedule.target(at: Self.date(2026, 12, 21, 23), schedule: c, calendar: Self.berlinCal)
        #expect(r2300.activeProfile == .evening)
        #expect(r2300.transitioningTo == .night)
        let before = Schedule.target(at: Self.date(2026, 12, 21, 22, 44, 59), schedule: c, calendar: Self.berlinCal)
        #expect(before.transitioningTo == nil)
        #expect(before.nextTransitionStart == Self.date(2026, 12, 21, 22, 45))
        let r2345 = Schedule.target(at: Self.date(2026, 12, 21, 23, 45), schedule: c, calendar: Self.berlinCal)
        #expect(r2345.activeProfile == .night)
        #expect(r2345.transitioningTo == nil)
    }

    @Test func nextUpdateWhenStable() {
        let r = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(r.transitioningTo == nil)
        #expect(r.nextProfile == .evening)
        #expect(r.nextUpdate == r.nextTransitionStart)
        let offset = r.nextTransitionStart.timeIntervalSince(Self.date(2026, 12, 21, 14, 25)) / 60
        #expect(abs(offset) <= 3)
    }

    @Test func winterStarts() {
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(starts.map(\.kind) == ProfileKind.allCases)
        #expect(Self.start(.morning, starts) == Self.date(2026, 12, 21, 7))
        #expect(Self.start(.night, starts) == Self.date(2026, 12, 21, 22))
        let day = Self.start(.day, starts)!.timeIntervalSince(Self.date(2026, 12, 21, 9, 16)) / 60
        let evening = Self.start(.evening, starts)!.timeIntervalSince(Self.date(2026, 12, 21, 15, 25)) / 60
        #expect(abs(day) <= 3)
        #expect(abs(evening) <= 3)
    }

    @Test func lateEveningCappedAtNextMorning() {
        // Evening = sunset + 12 h lands on D+1 09:33, after D+1's morning (07:00).
        // Day is pinned to 09:00 so morning survives and the cap is observable.
        var c = Self.config()
        c.evening = ProfileSettings(
            adjustment: c.evening.adjustment, start: .sunset(offsetMinutes: 720), transitionMinutes: 60)
        c.day = ProfileSettings(
            adjustment: c.day.adjustment, start: .clock(TimeOfDay(hour: 9, minute: 0)), transitionMinutes: 60)
        let cal = Self.berlinCal

        var all: [(kind: ProfileKind, start: Date)] = []
        for d in 20...23 {
            let day = Self.date(2026, 6, d, 12)
            let starts = Schedule.profileStarts(on: day, schedule: c, calendar: cal)
            let nextMorning = Self.date(2026, 6, d + 1, 7)
            #expect(starts.allSatisfy { $0.start < nextMorning })
            all += starts
        }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.start < $1.start })
        let d21 = Schedule.profileStarts(on: Self.date(2026, 6, 21, 12), schedule: c, calendar: cal)
        #expect(d21.map(\.kind) == [.morning, .day])

        let late = Schedule.target(at: Self.date(2026, 6, 21, 23), schedule: c, calendar: cal)
        #expect(late.activeProfile == .day)
        #expect(late.nextProfile == .morning)
        #expect(late.nextTransitionStart == Self.date(2026, 6, 22, 6, 30))

        var t = Self.date(2026, 6, 21, 0)
        while t < Self.date(2026, 6, 23, 0) {
            let r = Schedule.target(at: t, schedule: c, calendar: cal)
            #expect(r.activeProfile == .morning || r.activeProfile == .day)
            #expect(r.nextUpdate > t)
            t = t.addingTimeInterval(15 * 60)
        }
    }

    // MARK: - Interpolation

    @Test func interpolateEnds() {
        let a = DisplayAdjustment(kelvin: 3400, deepRed: 0.15, brightness: 0.9)
        let b = DisplayAdjustment(kelvin: 1900, deepRed: 0.35, brightness: 0.6)
        #expect(interpolate(a, b, 0) == a)
        #expect(interpolate(a, b, 1) == b)
        #expect(interpolate(a, b, 1.7) == b)
        #expect(interpolate(a, b, -0.3) == a)
        let mid = interpolate(a, b, 0.5)
        #expect(abs(mid.deepRed - 0.25) < 1e-9)
        #expect(abs(mid.brightness - 0.75) < 1e-9)
    }
}
