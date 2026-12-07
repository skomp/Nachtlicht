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

    static func minutes(_ a: Date?, from b: Date) -> Double {
        a.map { $0.timeIntervalSince(b) / 60 } ?? .infinity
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
        let t = Self.date(2026, 12, 21, 22, 22, 30)
        let r = Schedule.target(at: t, schedule: c, calendar: Self.berlinCal)
        let expected = 1e6 / ((1e6 / 3400 + 1e6 / 1900) / 2)
        #expect(abs(expected - 2437.7) < 0.05)
        #expect(abs(r.adjustment.kelvin - expected) <= 0.5)
        #expect(abs(r.adjustment.brightness - 0.75) < 1e-9)
        #expect(r.activeProfile == .evening)
        #expect(r.transitioningTo == .night)
        #expect(r.nextUpdate == t.addingTimeInterval(15))
        // The next profile with a start after t: morning at wake (07:00) on D+1.
        #expect(r.nextProfile == .morning)
        #expect(r.nextTransitionStart == Self.date(2026, 12, 22, 7))
        // Morning's 30 min fade ends before day starts at sunrise (≈ 08:16).
        #expect(r.nextTransitionEnd == Self.date(2026, 12, 22, 7, 30))
    }

    // MARK: - Next transition end (ADR 0002 rule 8)

    @Test func nextTransitionEndIsEndOfNextFade() {
        let c = Self.config()
        let r = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(r.nextProfile == .evening)
        #expect(r.nextTransitionEnd == r.nextTransitionStart.addingTimeInterval(60 * 60))
        let atEnd = Schedule.target(at: r.nextTransitionEnd, schedule: c, calendar: Self.berlinCal)
        #expect(atEnd.adjustment == c.evening.adjustment)
        #expect(atEnd.transitioningTo == nil)
    }

    @Test func nextTransitionEndIsCutByTheFollowingStart() {
        var c = Self.config()
        c.evening.transitionMinutes = 240
        c.night.start = .clock(TimeOfDay(hour: 17, minute: 10))
        let r = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(r.nextProfile == .evening)
        #expect(r.nextTransitionEnd == Self.date(2026, 12, 21, 17, 10))
    }

    @Test func scheduleTargetCurrentFadeEnd() {
        var c = Self.config()
        let noon = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(noon.transitioningTo == nil)
        #expect(noon.currentFadeEnd == nil)

        // Inside Evening's fade: start + 60 min.
        let eveningStart = noon.nextTransitionStart
        let mid = Schedule.target(
            at: eveningStart.addingTimeInterval(20 * 60), schedule: c, calendar: Self.berlinCal)
        #expect(mid.transitioningTo == .evening)
        #expect(mid.currentFadeEnd == eveningStart.addingTimeInterval(60 * 60))

        // Cut by the following start.
        c.evening.transitionMinutes = 240
        c.night.start = .clock(TimeOfDay(hour: 17, minute: 10))
        let cut = Schedule.target(
            at: eveningStart.addingTimeInterval(20 * 60), schedule: c, calendar: Self.berlinCal)
        #expect(cut.transitioningTo == .evening)
        #expect(cut.currentFadeEnd == Self.date(2026, 12, 21, 17, 10))
    }

    @Test func summerMorningCollapses() {
        let c = Self.config()
        let cal = Self.berlinCal
        let starts = Schedule.profileStarts(on: Self.date(2026, 6, 21, 12), schedule: c, calendar: cal)
        #expect(starts.map(\.kind) == [.day, .evening, .night])
        #expect(Self.start(.day, starts) == Self.date(2026, 6, 21, 7))

        let r659 = Schedule.target(at: Self.date(2026, 6, 21, 6, 59), schedule: c, calendar: cal)
        #expect(r659.activeProfile == .night)
        #expect(r659.transitioningTo == nil)
        #expect(r659.adjustment == c.night.adjustment)
        #expect(r659.nextProfile == .day)
        #expect(r659.nextUpdate == Self.date(2026, 6, 21, 7))

        let r730 = Schedule.target(at: Self.date(2026, 6, 21, 7, 30), schedule: c, calendar: cal)
        #expect(r730.activeProfile == .night)
        #expect(r730.transitioningTo == .day)
        let mid = 1e6 / ((1e6 / 1900 + 1e6 / 6500) / 2)
        #expect(abs(r730.adjustment.kelvin - mid) <= 0.5)

        let r800 = Schedule.target(at: Self.date(2026, 6, 21, 8), schedule: c, calendar: cal)
        #expect(r800.activeProfile == .day)
        #expect(r800.transitioningTo == nil)
        #expect(r800.adjustment.kelvin == 6500)

        var t = Self.date(2026, 6, 21, 5)
        let end = Self.date(2026, 6, 21, 9)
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

    // MARK: - Boundaries (winter defaults: night fade 22:00–22:45)

    @Test func fadeStartsExactlyAtAnchor() {
        let c = Self.config()
        let t = Self.date(2026, 12, 21, 22)
        let r = Schedule.target(at: t, schedule: c, calendar: Self.berlinCal)
        #expect(r.activeProfile == .evening)
        #expect(r.transitioningTo == .night)
        #expect(r.adjustment == c.evening.adjustment)
        #expect(r.nextUpdate == t.addingTimeInterval(15))
        let before = Schedule.target(at: t.addingTimeInterval(-1), schedule: c, calendar: Self.berlinCal)
        #expect(before.transitioningTo == nil)
        #expect(before.nextProfile == .night)
        #expect(before.nextTransitionStart == t)
        #expect(before.nextUpdate == t)
    }

    @Test func fadeEndsExactly() {
        let c = Self.config()
        let t = Self.date(2026, 12, 21, 22, 45)
        let r = Schedule.target(at: t, schedule: c, calendar: Self.berlinCal)
        #expect(r.activeProfile == .night)
        #expect(r.transitioningTo == nil)
        #expect(r.adjustment == c.night.adjustment)
        #expect(r.nextProfile == .morning)
        #expect(r.nextUpdate == Self.date(2026, 12, 22, 7))
    }

    @Test func lastStepClampsToFadeEnd() {
        let t = Self.date(2026, 12, 21, 22, 44, 50)
        let r = Schedule.target(at: t, schedule: Self.config(), calendar: Self.berlinCal)
        #expect(r.transitioningTo == .night)
        #expect(r.nextUpdate == Self.date(2026, 12, 21, 22, 45))
    }

    @Test func zeroTransitionIsStep() {
        var c = Self.config()
        c.night = ProfileSettings(adjustment: c.night.adjustment, start: c.night.start, transitionMinutes: 0)
        let s = Self.date(2026, 12, 21, 22)
        let before = Schedule.target(at: s.addingTimeInterval(-1), schedule: c, calendar: Self.berlinCal)
        #expect(before.adjustment == c.evening.adjustment)
        #expect(before.nextUpdate == s)
        let at = Schedule.target(at: s, schedule: c, calendar: Self.berlinCal)
        #expect(at.activeProfile == .night)
        #expect(at.transitioningTo == nil)
        #expect(at.adjustment == c.night.adjustment)
        #expect(at.nextUpdate > s)
        #expect(at.nextUpdate == Self.date(2026, 12, 22, 7))
    }

    // MARK: - Fallbacks

    @Test func noLocationFallback() {
        let c = Self.config(location: nil)
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12), schedule: c, calendar: Self.berlinCal)
        #expect(starts.map(\.kind) == [.day, .evening, .night])
        #expect(Self.start(.day, starts) == Self.date(2026, 12, 21, 7))
        #expect(Self.start(.evening, starts) == Self.date(2026, 12, 21, 19))
    }

    @Test func polarFallback() {
        let cal = Self.calendar("Europe/Oslo")
        let c = Self.config(location: Self.tromso)
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12, 0, 0, cal), schedule: c, calendar: cal)
        #expect(Self.start(.day, starts) == Self.date(2026, 12, 21, 7, 0, 0, cal))
        #expect(Self.start(.evening, starts) == Self.date(2026, 12, 21, 19, 0, 0, cal))
    }

    // MARK: - DST

    /// Independent oracle built from `profileStarts`: the expected value and fade at `t`.
    struct Oracle {
        let c: ScheduleConfig
        let frames: [(kind: ProfileKind, start: Date)]

        init(_ c: ScheduleConfig, from: Date, to: Date, _ cal: Calendar) {
            self.c = c
            var all: [(kind: ProfileKind, start: Date)] = []
            var day = cal.date(byAdding: .day, value: -2, to: from)!
            while day < cal.date(byAdding: .day, value: 2, to: to)! {
                all += Schedule.profileStarts(on: day, schedule: c, calendar: cal)
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
            frames = all
        }

        /// (prev, P, s_P, e_P) for the last start ≤ t.
        func fade(at t: Date) -> (prev: ProfileKind, p: ProfileKind, s: Date, e: Date) {
            let i = frames.lastIndex { $0.start <= t }!
            let p = frames[i]
            let end = min(p.start.addingTimeInterval(Double(c[p.kind].transitionMinutes) * 60), frames[i + 1].start)
            return (frames[i - 1].kind, p.kind, p.start, end)
        }

        /// Largest |Δmired| and |Δbrightness| per second over all fades.
        var maxSlope: (mired: Double, brightness: Double) {
            var m = 0.0, b = 0.0
            for i in 1..<(frames.count - 1) {
                let a = c[frames[i - 1].kind].adjustment, z = c[frames[i].kind].adjustment
                let end = min(
                    frames[i].start.addingTimeInterval(Double(c[frames[i].kind].transitionMinutes) * 60),
                    frames[i + 1].start)
                let len = end.timeIntervalSince(frames[i].start)
                guard len > 0 else { continue }
                m = max(m, abs(1e6 / a.kelvin - 1e6 / z.kelvin) / len)
                b = max(b, abs(a.brightness - z.brightness) / len)
            }
            return (m, b)
        }
    }

    static func checkValue(_ r: ScheduleTarget, at t: Date, _ o: Oracle) {
        let f = o.fade(at: t)
        if t < f.e {
            #expect(r.activeProfile == f.prev)
            #expect(r.transitioningTo == f.p)
            let fraction = t.timeIntervalSince(f.s) / f.e.timeIntervalSince(f.s)
            let expected = interpolate(o.c[f.prev].adjustment, o.c[f.p].adjustment, fraction)
            #expect(abs(r.adjustment.kelvin - expected.kelvin) < 1e-6)
            #expect(abs(r.adjustment.brightness - expected.brightness) < 1e-9)
            #expect(r.nextUpdate == min(t.addingTimeInterval(15), f.e))
        } else {
            #expect(r.activeProfile == f.p)
            #expect(r.transitioningTo == nil)
            #expect(r.adjustment == o.c[r.activeProfile].adjustment)
            #expect(r.nextUpdate == r.nextTransitionStart)
        }
        #expect(r.nextUpdate > t)
    }

    /// Samples every 15 s over `ranges` and bounds each step by the steepest fade.
    static func checkFine(_ ranges: [(Date, Date)], _ o: Oracle) {
        let slope = o.maxSlope
        for (from, to) in ranges {
            var t = from
            var prev = Schedule.target(at: t, schedule: o.c, calendar: berlinCal)
            while t < to {
                t = t.addingTimeInterval(15)
                let cur = Schedule.target(at: t, schedule: o.c, calendar: berlinCal)
                checkValue(cur, at: t, o)
                #expect(abs(mired(cur.adjustment.kelvin) - mired(prev.adjustment.kelvin)) <= slope.mired * 15 + 1e-9)
                #expect(abs(cur.adjustment.brightness - prev.adjustment.brightness) <= slope.brightness * 15 + 1e-9)
                prev = cur
            }
        }
    }

    /// Every 15 min: values match the oracle, and each profile is entered at most once per local day.
    static func checkDST(from: Date, to: Date, completeDays: [Date]) {
        let c = config()
        let cal = berlinCal
        let o = Oracle(c, from: from, to: to, cal)
        var entries: [Date: [ProfileKind: Int]] = [:]
        var t = from
        var prev = Schedule.target(at: t, schedule: c, calendar: cal)
        while t < to {
            t = t.addingTimeInterval(15 * 60)
            let cur = Schedule.target(at: t, schedule: c, calendar: cal)
            checkValue(cur, at: t, o)
            if cur.activeProfile != prev.activeProfile {
                entries[cal.startOfDay(for: t), default: [:]][cur.activeProfile, default: 0] += 1
            }
            prev = cur
        }
        for (day, counts) in entries {
            for (kind, n) in counts {
                #expect(n <= 1, "\(kind) entered \(n) times on \(day)")
            }
        }
        // On a complete day, exactly the profiles that survive collapsing are entered, once each.
        for day in completeDays {
            let counts = entries[cal.startOfDay(for: day)] ?? [:]
            let kept = Set(Schedule.profileStarts(on: day, schedule: c, calendar: cal).map(\.kind))
            for kind in ProfileKind.allCases {
                #expect((counts[kind] ?? 0) == (kept.contains(kind) ? 1 : 0), "\(kind) on \(day): \(counts[kind] ?? 0)")
            }
        }

        // 15 s sampling across the DST night hours and every fade on the complete days.
        var fine: [(Date, Date)] = []
        for day in completeDays {
            let midnight = cal.startOfDay(for: day)
            fine.append((midnight.addingTimeInterval(3600), midnight.addingTimeInterval(4 * 3600)))
            for s in Schedule.profileStarts(on: day, schedule: c, calendar: cal) {
                fine.append((s.start.addingTimeInterval(-120), s.start.addingTimeInterval(
                    Double(c[s.kind].transitionMinutes) * 60 + 120)))
            }
        }
        checkFine(fine, o)
    }

    @Test func dstSpringForward() {
        Self.checkDST(
            from: Self.date(2027, 3, 27, 12), to: Self.date(2027, 3, 29, 12),
            completeDays: [Self.date(2027, 3, 28, 12)])
        // Sunrise 06:50 CEST is before wake (07:00): day is clamped to 07:00 and morning collapses.
        let starts = Schedule.profileStarts(on: Self.date(2027, 3, 28, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(starts.map(\.kind) == [.day, .evening, .night])
        #expect(Self.start(.day, starts) == Self.date(2027, 3, 28, 7))
    }

    @Test func dstFallBack() {
        Self.checkDST(
            from: Self.date(2027, 10, 30, 12), to: Self.date(2027, 11, 1, 12),
            completeDays: [Self.date(2027, 10, 31, 12)])
        // Sunrise ≈07:00:32 CET, just after wake: all four profiles survive.
        let starts = Schedule.profileStarts(on: Self.date(2027, 10, 31, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(starts.map(\.kind) == ProfileKind.allCases)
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
        let instant = Self.date(2026, 12, 21, 23)
        let inBerlin = Schedule.target(at: instant, schedule: c, calendar: Self.berlinCal)
        #expect(inBerlin.activeProfile == .night)
        #expect(inBerlin.transitioningTo == nil)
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
        #expect(r2300.transitioningTo == nil)
        #expect(r2300.nextTransitionStart == Self.date(2026, 12, 21, 23, 30))
        let r2345 = Schedule.target(at: Self.date(2026, 12, 21, 23, 45), schedule: c, calendar: Self.berlinCal)
        #expect(r2345.activeProfile == .evening)
        #expect(r2345.transitioningTo == .night)
        let r0020 = Schedule.target(at: Self.date(2026, 12, 22, 0, 20), schedule: c, calendar: Self.berlinCal)
        #expect(r0020.activeProfile == .night)
        #expect(r0020.transitioningTo == nil)
    }

    @Test func nextUpdateWhenStable() {
        let r = Schedule.target(at: Self.date(2026, 12, 21, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(r.transitioningTo == nil)
        #expect(r.nextProfile == .evening)
        #expect(r.nextUpdate == r.nextTransitionStart)
        #expect(abs(Self.minutes(r.nextTransitionStart, from: Self.date(2026, 12, 21, 15, 55))) <= 3)
    }

    @Test func winterStarts() {
        let starts = Schedule.profileStarts(on: Self.date(2026, 12, 21, 12), schedule: Self.config(), calendar: Self.berlinCal)
        #expect(starts.map(\.kind) == ProfileKind.allCases)
        #expect(Self.start(.morning, starts) == Self.date(2026, 12, 21, 7))
        #expect(Self.start(.night, starts) == Self.date(2026, 12, 21, 22))
        #expect(abs(Self.minutes(Self.start(.day, starts), from: Self.date(2026, 12, 21, 8, 16))) <= 3)
        #expect(abs(Self.minutes(Self.start(.evening, starts), from: Self.date(2026, 12, 21, 15, 55))) <= 3)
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
            let starts = Schedule.profileStarts(on: Self.date(2026, 6, d, 12), schedule: c, calendar: cal)
            let nextMorning = Self.date(2026, 6, d + 1, 7)
            #expect(starts.allSatisfy { $0.start < nextMorning })
            all += starts
        }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.start < $1.start })
        let d21 = Schedule.profileStarts(on: Self.date(2026, 6, 21, 12), schedule: c, calendar: cal)
        #expect(d21.map(\.kind) == [.morning, .day])

        let late = Schedule.target(at: Self.date(2026, 6, 21, 23), schedule: c, calendar: cal)
        #expect(late.activeProfile == .day)
        #expect(late.transitioningTo == nil)
        #expect(late.nextProfile == .morning)
        #expect(late.nextTransitionStart == Self.date(2026, 6, 22, 7))

        var t = Self.date(2026, 6, 21, 0)
        while t < Self.date(2026, 6, 23, 0) {
            let r = Schedule.target(at: t, schedule: c, calendar: cal)
            #expect(r.activeProfile == .morning || r.activeProfile == .day)
            #expect(r.transitioningTo == nil || r.transitioningTo == .morning || r.transitioningTo == .day)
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
        #expect(interpolate(a, b, .infinity) == b)
        #expect(interpolate(a, b, -.infinity) == a)
        #expect(interpolate(a, b, .nan) == a)
        let mid = interpolate(a, b, 0.5)
        #expect(abs(mid.deepRed - 0.25) < 1e-9)
        #expect(abs(mid.brightness - 0.75) < 1e-9)
    }
}
