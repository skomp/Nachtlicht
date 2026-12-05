import Foundation
import NachtlichtCore

extension ProfileKind {
    var title: String {
        switch self {
        case .morning: "Morning"
        case .day: "Day"
        case .evening: "Evening"
        case .night: "Night"
        }
    }
}

/// A clock time in the user's locale (24 h or 12 h as they prefer), in the calendar's time zone.
func timeString(_ date: Date, calendar: Calendar, locale: Locale) -> String {
    date.formatted(
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
}

/// The popover's status line.
func statusLine(for status: AppStatus, calendar: Calendar, locale: Locale) -> String {
    switch status {
    case .disabled(let until):
        guard let until else { return "Disabled" }
        return "Disabled until " + timeString(until, calendar: calendar, locale: locale)
    case .exception(let appName):
        return "Paused while \(appName) is in front"
    case .manual:
        return "Manual"
    case .override(let until):
        guard let until else { return "Manual" }
        return "Manual until " + timeString(until, calendar: calendar, locale: locale)
    case .automatic(let target):
        if let to = target.transitioningTo { return "\(target.activeProfile.title) → \(to.title)" }
        return "\(target.activeProfile.title) · \(target.nextProfile.title) at "
            + timeString(target.nextTransitionStart, calendar: calendar, locale: locale)
    }
}

/// The caption under a profile's anchor: its resolved start around `day`, or why it has none.
func startCaption(
    for kind: ProfileKind, starts: [(kind: ProfileKind, start: Date)], on day: Date, calendar: Calendar, locale: Locale
) -> String {
    guard let start = starts.first(where: { $0.kind == kind })?.start else {
        return "Skipped today (starts at the same time as or after the next profile)"
    }
    var text = "Starts at " + timeString(start, calendar: calendar, locale: locale)
    if !calendar.isDate(start, inSameDayAs: day) {
        text += start > day ? " the next day" : " the previous day"
    }
    return text
}

/// The caption under the location fields: today's sunrise and sunset, or the fallback in use.
func locationCaption(location: GeoLocation?, on day: Date, calendar: Calendar, locale: Locale) -> String {
    let fallback = "Using 07:00 / 19:00"
    guard let location else { return fallback + " (no location)" }
    guard let times = Solar.times(on: day, at: location, calendar: calendar) else { return fallback + " (polar day/night)" }
    return "Sunrise " + timeString(times.sunrise, calendar: calendar, locale: locale)
        + ", sunset " + timeString(times.sunset, calendar: calendar, locale: locale)
}
