import Foundation

/// What the schedule wants on screen at one instant, and when to ask again.
public struct ScheduleTarget: Equatable, Sendable {
    public var adjustment: DisplayAdjustment
    /// Inside a fade, the profile being left; otherwise the last profile whose start ≤ t.
    public var activeProfile: ProfileKind
    /// The profile being faded into, if the instant is inside a fade.
    public var transitioningTo: ProfileKind?
    /// The next profile whose start is after the instant.
    public var nextProfile: ProfileKind
    /// That profile's start, which is also where its fade begins.
    public var nextTransitionStart: Date
    /// Where that profile's fade ends: `min(s_next + T_next, s_after)`. A `.nextProfileChange`
    /// override expires here, so the screen never snaps back to the profile being left.
    public var nextTransitionEnd: Date
    /// When the target changes next: a 15 s step inside a fade, otherwise the next profile's start.
    public var nextUpdate: Date
    /// Inside a fade, the unclamped share passed to `interpolate(active, transitioningTo, _)`; else 0.
    /// With it the adjustment can be rebuilt from any profile values (the Schedule tab's strip).
    public var fadeFraction: Double
    /// Inside a fade, where it ends: `min(s_P + T_P, s_next)` of the profile faded into; else nil.
    public var currentFadeEnd: Date?

    public init(
        adjustment: DisplayAdjustment, activeProfile: ProfileKind, transitioningTo: ProfileKind?,
        nextProfile: ProfileKind, nextTransitionStart: Date, nextTransitionEnd: Date, nextUpdate: Date,
        fadeFraction: Double = 0, currentFadeEnd: Date? = nil
    ) {
        self.fadeFraction = fadeFraction
        self.currentFadeEnd = currentFadeEnd
        self.adjustment = adjustment
        self.activeProfile = activeProfile
        self.transitioningTo = transitioningTo
        self.nextProfile = nextProfile
        self.nextTransitionStart = nextTransitionStart
        self.nextTransitionEnd = nextTransitionEnd
        self.nextUpdate = nextUpdate
    }
}

/// Interpolates two adjustments: kelvin in mired, deepRed and brightness linearly.
/// `t` is clamped to 0...1, and NaN counts as 0.
public func interpolate(_ a: DisplayAdjustment, _ b: DisplayAdjustment, _ t: Double) -> DisplayAdjustment {
    let t = t.isNaN ? 0 : min(max(t, 0), 1)
    if t == 0 { return a }
    if t == 1 { return b }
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
        let frames = timeline(around: t, schedule: schedule, calendar: calendar)
        // Invariant from `timeline`: frames[0] and frames[1] start ≤ t and the last two frames start > t,
        // so the last start ≤ t has a predecessor and two successors. The clamp below never changes a
        // valid index; it only keeps a release build from crashing if the invariant were ever broken.
        let found = frames.lastIndex { $0.start <= t }
        assert(found.map { $0 >= 1 && $0 < frames.count - 2 } ?? false, "timeline does not bracket t")
        let i = min(max(found ?? 1, 1), frames.count - 3)
        let prev = frames[i - 1]
        let p = frames[i]
        let next = frames[i + 1]
        let after = frames[i + 2]
        let nextFadeEnd = min(
            next.start.addingTimeInterval(Double(schedule[next.kind].transitionMinutes) * 60), after.start)

        // The fade into P starts at s_P and runs over [s_P, e_P], e_P = min(s_P + T_P, s_next).
        let fadeEnd = min(p.start.addingTimeInterval(Double(schedule[p.kind].transitionMinutes) * 60), next.start)
        if t < fadeEnd {
            let fraction = t.timeIntervalSince(p.start) / fadeEnd.timeIntervalSince(p.start)
            return ScheduleTarget(
                adjustment: interpolate(schedule[prev.kind].adjustment, schedule[p.kind].adjustment, fraction),
                activeProfile: prev.kind,
                transitioningTo: p.kind,
                nextProfile: next.kind,
                nextTransitionStart: next.start,
                nextTransitionEnd: nextFadeEnd,
                nextUpdate: min(t.addingTimeInterval(transitionStep), fadeEnd),
                fadeFraction: fraction,
                currentFadeEnd: fadeEnd)
        }
        return ScheduleTarget(
            adjustment: schedule[p.kind].adjustment,
            activeProfile: p.kind,
            transitioningTo: nil,
            nextProfile: next.kind,
            nextTransitionStart: next.start,
            nextTransitionEnd: nextFadeEnd,
            nextUpdate: next.start)
    }

    // MARK: - Timeline

    struct Keyframe {
        var kind: ProfileKind
        var start: Date
    }

    /// Consecutive days' keyframes around `t`: at least two start ≤ t and at least two start > t.
    /// Days are added until that holds. Offsets (±12 h) and Solar instants (which may fall on D±1)
    /// can move a day's starts well away from its calendar date, so no fixed window is assumed.
    /// Every day contributes at least one keyframe and the timeline is strictly increasing, so a
    /// few days always suffice. The cap of 7 days on each side only guarantees termination.
    static func timeline(around t: Date, schedule: ScheduleConfig, calendar: Calendar) -> [Keyframe] {
        let today = calendar.startOfDay(for: t)
        func day(_ k: Int) -> [Keyframe] {
            keyframes(for: shift(today, by: k, calendar), schedule: schedule, calendar: calendar)
        }
        var lower = -1
        var upper = 1
        var frames = (lower...upper).flatMap(day)
        while lower > -7, frames.count < 2 || frames[1].start > t {
            lower -= 1
            frames = day(lower) + frames
        }
        while upper < 7, frames.count < 2 || frames[frames.count - 2].start <= t {
            upper += 1
            frames += day(upper)
        }
        return frames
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
