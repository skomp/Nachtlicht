import Foundation

/// What the schedule wants on screen at one instant, and when to ask again.
public struct ScheduleTarget: Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    /// The last profile whose start is at or before the instant.
    public var activeProfile: ProfileKind
    /// The profile being transitioned into, if the instant is inside a transition.
    public var transitioningTo: ProfileKind?
    /// The profile of the next transition that has not started yet.
    public var nextProfile: ProfileKind
    /// When that next transition starts.
    public var nextTransitionStart: Date
    /// When the target changes next: a 15 s step inside a transition, otherwise the next transition start.
    public var nextUpdate: Date

    public init(
        adjustment: DisplayAdjustment, activeProfile: ProfileKind, transitioningTo: ProfileKind?,
        nextProfile: ProfileKind, nextTransitionStart: Date, nextUpdate: Date
    ) {
        self.adjustment = adjustment
        self.activeProfile = activeProfile
        self.transitioningTo = transitioningTo
        self.nextProfile = nextProfile
        self.nextTransitionStart = nextTransitionStart
        self.nextUpdate = nextUpdate
    }
}

/// Interpolates two adjustments: kelvin in mired, deepRed and brightness linearly. `t` is clamped to 0...1.
public func interpolate(_ a: DisplayAdjustment, _ b: DisplayAdjustment, _ t: Double) -> DisplayAdjustment {
    guard t.isFinite, t > 0 else { return a }
    guard t < 1 else { return b }
    let ma = 1e6 / a.kelvin
    let mb = 1e6 / b.kelvin
    return DisplayAdjustment(
        kelvin: 1e6 / (ma + (mb - ma) * t),
        deepRed: a.deepRed + (b.deepRed - a.deepRed) * t,
        brightness: a.brightness + (b.brightness - a.brightness) * t)
}

/// The profile timeline. Pure: the result depends only on the arguments. Rules: docs/decisions/0002-schedule-semantics.md.
public enum Schedule {
    public static let transitionStep: TimeInterval = 15
    public static let fallbackSunrise = TimeOfDay(hour: 7, minute: 0)
    public static let fallbackSunset = TimeOfDay(hour: 19, minute: 0)

    /// Local day `day`'s profile starts after clamping and collapsing, in cyclic order.
    public static func profileStarts(
        on day: Date, schedule: ScheduleConfig, calendar: Calendar
    ) -> [(kind: ProfileKind, start: Date)] {
        let today = calendar.startOfDay(for: day)
        return keyframes(for: today, schedule: schedule, calendar: calendar).map { ($0.kind, $0.start) }
    }

    public static func target(at t: Date, schedule: ScheduleConfig, calendar: Calendar) -> ScheduleTarget {
        let today = calendar.startOfDay(for: t)
        // A day's starts lie within [morning(D), morning(D+1)], and offsets are at most ±12 h,
        // so D−2 has a start at or before t and D+2, D+3 give at least two starts after it.
        var frames: [Keyframe] = []
        for k in -2...3 {
            frames += keyframes(for: shift(today, by: k, calendar), schedule: schedule, calendar: calendar)
        }
        // The timeline is strictly increasing by construction (ADR 0002).
        let i = frames.lastIndex { $0.start <= t } ?? 0
        let active = frames[i]
        let next = frames[min(i + 1, frames.count - 1)]
        let afterNext = frames[min(i + 2, frames.count - 1)]

        let nextStart = transitionStart(into: next, after: active, schedule: schedule)
        if t >= nextStart && t < next.start {
            let fraction = t.timeIntervalSince(nextStart) / next.start.timeIntervalSince(nextStart)
            return ScheduleTarget(
                adjustment: interpolate(schedule[active.kind].adjustment, schedule[next.kind].adjustment, fraction),
                activeProfile: active.kind,
                transitioningTo: next.kind,
                nextProfile: afterNext.kind,
                nextTransitionStart: transitionStart(into: afterNext, after: next, schedule: schedule),
                nextUpdate: min(t.addingTimeInterval(transitionStep), next.start))
        }
        return ScheduleTarget(
            adjustment: schedule[active.kind].adjustment,
            activeProfile: active.kind,
            transitioningTo: nil,
            nextProfile: next.kind,
            nextTransitionStart: nextStart,
            nextUpdate: nextStart)
    }

    // MARK: - Timeline

    struct Keyframe {
        var kind: ProfileKind
        var start: Date
    }

    /// The transition into `p` runs over [max(s_p − T_p, s_prev), s_p].
    static func transitionStart(into p: Keyframe, after prev: Keyframe, schedule: ScheduleConfig) -> Date {
        max(p.start.addingTimeInterval(-Double(schedule[p.kind].transitionMinutes) * 60), prev.start)
    }

    /// Day `day`'s starts: raw anchors, made monotonic, capped at the next day's morning, then collapsed.
    static func keyframes(for day: Date, schedule: ScheduleConfig, calendar: Calendar) -> [Keyframe] {
        let kinds = ProfileKind.allCases
        var starts = kinds.map { resolve(schedule[$0].start, on: day, schedule: schedule, calendar: calendar) }
        for i in 1..<starts.count { starts[i] = max(starts[i], starts[i - 1]) }
        let nextMorning = resolve(
            schedule.morning.start, on: shift(day, by: 1, calendar), schedule: schedule, calendar: calendar)
        for i in 1..<starts.count { starts[i] = min(starts[i], nextMorning) }

        var result: [Keyframe] = []
        for i in starts.indices {
            let following = i + 1 < starts.count ? starts[i + 1] : nextMorning
            if starts[i] != following { result.append(Keyframe(kind: kinds[i], start: starts[i])) }
        }
        return result
    }

    static func resolve(_ anchor: Anchor, on day: Date, schedule: ScheduleConfig, calendar: Calendar) -> Date {
        func minutes(_ m: Int) -> TimeInterval { TimeInterval(m) * 60 }
        switch anchor {
        case .clock(let time):
            return at(time, on: day, calendar)
        case .wake(let offset):
            return at(schedule.wake, on: day, calendar).addingTimeInterval(minutes(offset))
        case .bedtime(let offset):
            let bedtimeFirst = (schedule.bedtime.hour, schedule.bedtime.minute) < (schedule.wake.hour, schedule.wake.minute)
            let bedtimeDay = bedtimeFirst ? shift(day, by: 1, calendar) : day
            return at(schedule.bedtime, on: bedtimeDay, calendar).addingTimeInterval(minutes(offset))
        case .sunrise(let offset):
            return sun(on: day, schedule: schedule, calendar: calendar).sunrise.addingTimeInterval(minutes(offset))
        case .sunset(let offset):
            return sun(on: day, schedule: schedule, calendar: calendar).sunset.addingTimeInterval(minutes(offset))
        }
    }

    /// Solar times as absolute instants (they may fall on D±1), or 07:00/19:00 without a location or in polar regions.
    static func sun(on day: Date, schedule: ScheduleConfig, calendar: Calendar) -> (sunrise: Date, sunset: Date) {
        if let location = schedule.location, let times = Solar.times(on: day, at: location, calendar: calendar) {
            return times
        }
        return (at(fallbackSunrise, on: day, calendar), at(fallbackSunset, on: day, calendar))
    }

    /// `time` on local day `day`; a time skipped by DST resolves to the next existing time.
    static func at(_ time: TimeOfDay, on day: Date, _ calendar: Calendar) -> Date {
        calendar.date(
            bySettingHour: time.hour, minute: time.minute, second: 0, of: day,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
            ?? day.addingTimeInterval(TimeInterval(time.hour * 3600 + time.minute * 60))
    }

    static func shift(_ day: Date, by days: Int, _ calendar: Calendar) -> Date {
        let shifted = calendar.date(byAdding: .day, value: days, to: day) ?? day.addingTimeInterval(TimeInterval(days) * 86400)
        return calendar.startOfDay(for: shifted)
    }
}
