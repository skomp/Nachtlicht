import Foundation
import NachtlichtCore

/// The schedule's adjustment across local day `day`, every `step` seconds from midnight to the next
/// midnight (both included). `fraction` is the elapsed share of the day's real length (23 or 25 h on
/// DST days). Sampling `Schedule.target` keeps the strip exactly in step with the screen: clamped and
/// skipped profiles and cut fades come out as they happen.
func stripSamples(
    on day: Date, schedule: ScheduleConfig, calendar: Calendar, step: TimeInterval = 300
) -> [(fraction: Double, adjustment: DisplayAdjustment)] {
    let start = calendar.startOfDay(for: day)
    let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    let length = end.timeIntervalSince(start)
    var result: [(fraction: Double, adjustment: DisplayAdjustment)] = []
    var offset: TimeInterval = 0
    while offset < length {
        let t = start.addingTimeInterval(offset)
        result.append((offset / length, Schedule.target(at: t, schedule: schedule, calendar: calendar).adjustment))
        offset += step
    }
    result.append((1, Schedule.target(at: end, schedule: schedule, calendar: calendar).adjustment))
    return result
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
