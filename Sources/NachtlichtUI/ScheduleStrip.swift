import Foundation
import NachtlichtCore

/// One strip sample's timing: which profiles make up the schedule's value then, independent of their
/// values. Colour edits (temperature, brightness, deep red) reuse it; only anchors, fades, bedtime,
/// wake, location and the day change it.
struct StripTimingSample: Equatable {
    var fraction: Double
    var active: ProfileKind
    var fadingTo: ProfileKind?
    var fadeFraction: Double

    func adjustment(in schedule: ScheduleConfig) -> DisplayAdjustment {
        guard let to = fadingTo else { return schedule[active].adjustment }
        return interpolate(schedule[active].adjustment, schedule[to].adjustment, fadeFraction)
    }
}

/// What the timing depends on: the local day and the schedule without the profiles' looks.
struct StripTimingKey: Equatable {
    var dayStart: Date
    var schedule: ScheduleConfig

    init(day: Date, schedule: ScheduleConfig, calendar: Calendar) {
        dayStart = calendar.startOfDay(for: day)
        var s = schedule
        for kind in ProfileKind.allCases { s[kind].adjustment = .neutral }
        self.schedule = s
    }
}

/// Local day `day` every `step` seconds from midnight to the next midnight (both included).
/// `fraction` is the elapsed share of the day's real length (23 or 25 h on DST days). Sampling
/// `Schedule.target` keeps the strip exactly in step with the screen: clamped and skipped profiles
/// and cut fades come out as they happen. About 20–30 ms, so the view caches it (`StripTimingCache`).
func stripTiming(
    on day: Date, schedule: ScheduleConfig, calendar: Calendar, step: TimeInterval = 300
) -> [StripTimingSample] {
    let start = calendar.startOfDay(for: day)
    let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    let length = end.timeIntervalSince(start)
    func sample(_ offset: TimeInterval) -> StripTimingSample {
        let t = Schedule.target(at: start.addingTimeInterval(offset), schedule: schedule, calendar: calendar)
        return StripTimingSample(
            fraction: offset / length, active: t.activeProfile, fadingTo: t.transitioningTo,
            fadeFraction: t.fadeFraction)
    }
    var result: [StripTimingSample] = []
    var offset: TimeInterval = 0
    while offset < length {
        result.append(sample(offset))
        offset += step
    }
    var last = sample(length)
    last.fraction = 1
    result.append(last)
    return result
}

/// The schedule's adjustment across local day `day` (uncached; the reference for the cached path).
func stripSamples(
    on day: Date, schedule: ScheduleConfig, calendar: Calendar, step: TimeInterval = 300
) -> [(fraction: Double, adjustment: DisplayAdjustment)] {
    stripTiming(on: day, schedule: schedule, calendar: calendar, step: step)
        .map { ($0.fraction, $0.adjustment(in: schedule)) }
}

/// One entry: the strip redraws on every slider tick, but its timing changes only with the day or
/// the schedule's anchors and fades.
@MainActor
enum StripTimingCache {
    private static var entry: (key: StripTimingKey, timing: [StripTimingSample])?

    static func timing(on day: Date, schedule: ScheduleConfig, calendar: Calendar) -> [StripTimingSample] {
        let key = StripTimingKey(day: day, schedule: schedule, calendar: calendar)
        if let entry, entry.key == key { return entry.timing }
        let timing = stripTiming(on: day, schedule: schedule, calendar: calendar)
        entry = (key, timing)
        return timing
    }
}

/// The profiles whose values are on screen: the schedule's active profile and the one it fades into.
/// Empty unless the schedule itself is showing (not manual, overridden, disabled or paused).
func profilesOnScreen(_ status: AppStatus) -> Set<ProfileKind> {
    guard case .automatic(let target) = status else { return [] }
    return Set([target.activeProfile] + (target.transitioningTo.map { [$0] } ?? []))
}

/// A profile section's title with its state today. A preview wins.
func profileHeader(_ kind: ProfileKind, target: ScheduleTarget, previewing: ProfileKind?) -> String {
    if previewing == kind { return "\(kind.title) · previewing" }
    if target.transitioningTo == kind { return "\(kind.title) · fading in" }
    if target.activeProfile == kind {
        return target.transitioningTo == nil ? "\(kind.title) · active now" : "\(kind.title) · fading out"
    }
    return kind.title
}

func previewBannerText(_ kind: ProfileKind, secondsLeft: Int) -> String {
    "Previewing \(kind.title). Back to the current look in \(secondsLeft) s."
}

/// The strip's VoiceOver label: today's profile starts in order.
func stripAccessibilityLabel(
    starts: [(kind: ProfileKind, start: Date)], calendar: Calendar, locale: Locale
) -> String {
    "Today's schedule: "
        + starts.map { "\($0.kind.title) from \(timeString($0.start, calendar: calendar, locale: locale))" }
        .joined(separator: ", ")
}

/// The sentence under the strip: what is on screen now and, when something else is in front of the
/// schedule (a manual adjustment, a disable, an exception app), which profile the schedule is at.
func stripSentence(status: AppStatus, schedule target: ScheduleTarget, calendar: Calendar, locale: Locale) -> String {
    let now = "Now: " + statusLine(for: status, calendar: calendar, locale: locale)
    switch status {
    case .automatic:
        return now
    case .manual:
        return "Automatic is off, so the schedule is not applied."
    case .override, .disabled, .exception:
        let profile = target.transitioningTo.map { "\(target.activeProfile.title) → \($0.title)" }
            ?? target.activeProfile.title
        return "\(now). Schedule: \(profile)."
    }
}
