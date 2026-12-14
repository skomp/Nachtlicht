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
    case .earlyStart(let e):
        return earlyStartPhase(e) + " · started early"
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

// MARK: - Popover (Control Center layout)

/// The line under the popover's title: "Off" or "Off until 22:15" while off, the exception app or
/// "Manual" when the schedule is not in charge, otherwise the schedule's phase ("Night",
/// "Day → Evening"). During an override the phase stays; the Follow schedule row says it is paused.
func popoverHeaderLine(for status: AppStatus, target: ScheduleTarget, calendar: Calendar, locale: Locale) -> String {
    switch status {
    case .disabled(let until):
        guard let until else { return "Off" }
        return "Off until " + timeString(until, calendar: calendar, locale: locale)
    case .exception, .manual:
        return statusLine(for: status, calendar: calendar, locale: locale)
    case .earlyStart(let e):
        return earlyStartPhase(e)
    case .override, .automatic:
        let phase = (status.automaticTarget ?? target)
        if let to = phase.transitioningTo { return "\(phase.activeProfile.title) → \(to.title)" }
        return phase.activeProfile.title
    }
}

/// An early start's phase: "Night → Morning" during its fade, then "Morning".
private func earlyStartPhase(_ e: EarlyStartStatus) -> String {
    e.fading ? "\(e.fromProfile.title) → \(e.profile.title)" : e.profile.title
}

/// The second line of the Follow schedule row while a phase was started early.
func earlyStartLine(_ profile: ProfileKind) -> String { "\(profile.title) started early" }

/// The second line of the Follow schedule row during an override.
func pausedLine(until: Date?, calendar: Calendar, locale: Locale) -> String {
    guard let until else { return "Paused by your changes" }
    return "Paused until " + timeString(until, calendar: calendar, locale: locale)
}

/// The Follow schedule card's second line when no override runs: the next profile and its start, or,
/// with the schedule off, that the sliders hold. The card always shows a second line so that it keeps
/// its height when "Paused until …" appears, and the sliders below it never move under the pointer.
func scheduleCardLine(automatic: Bool, target: ScheduleTarget, calendar: Calendar, locale: Locale) -> String {
    guard automatic else { return "The sliders stay as you set them" }
    return "\(target.nextProfile.title) at " + timeString(target.nextTransitionStart, calendar: calendar, locale: locale)
}

/// A fraction as a whole percent, "75 %".
func percentText(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

/// The brightness slider's value text; when the safety floor lifts the result, both values.
func sliderValueText(brightness: Double, effective: Double) -> String {
    let set = percentText(brightness)
    return effective > brightness + 0.0005 ? "\(set) · floor \(percentText(effective))" : set
}

/// The temperature slider's value text, grouped as the locale groups numbers ("3.300 K", "3,300 K").
func kelvinValueText(_ kelvin: Double, locale: Locale) -> String {
    Int(kelvin.rounded()).formatted(.number.locale(locale)) + " K"
}

/// The deep red slider's value text; the slider's icon alone does not say what it is.
func deepRedValueText(_ deepRed: Double) -> String { "Deep red " + percentText(deepRed) }

/// Whether the popover offers "Save to <phase>": only during an override (as Resume), and only when
/// the hand-made values differ from the phase's at the precision the sliders show, or the MagSafe LED
/// value the override sets differs from the phase's. Pass `keepableLEDOff` nil when the helper is not
/// available (no MagSafe UI), so only the screen values count.
func offersSaveToPhase(
    status: AppStatus, keepable: DisplayAdjustment?, phase: DisplayAdjustment,
    keepableLEDOff: Bool? = nil, phaseLEDOff: Bool = false
) -> Bool {
    guard case .override = status else { return false }
    return keepableDiffers(keepable: keepable, phase: phase, keepableLEDOff: keepableLEDOff, phaseLEDOff: phaseLEDOff)
}

/// Whether saving would change the phase: false with nothing keepable; true when the LED value differs
/// (`keepableLEDOff` nil counts as no LED value) or the look differs at the precision the sliders show.
/// Also enables Settings' "Use current settings".
func keepableDiffers(
    keepable: DisplayAdjustment?, phase: DisplayAdjustment, keepableLEDOff: Bool?, phaseLEDOff: Bool
) -> Bool {
    guard let keepable else { return false }
    if let keepableLEDOff, keepableLEDOff != phaseLEDOff { return true }
    return !sameAtDisplayedPrecision(keepable, phase)
}

/// System Settings › Keyboard, which holds "Keyboard brightness" and "Turn keyboard backlight off after
/// inactivity" (owner confirmed). Nachtlicht never controls the keyboard light itself.
let keyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!

private extension AppStatus {
    var automaticTarget: ScheduleTarget? {
        if case .automatic(let t) = self { return t }
        return nil
    }
}

extension AppStatus {
    /// Whether something the user did is in front of the schedule and Resume would end it: an override
    /// or an early start.
    var offersResume: Bool {
        switch self {
        case .override, .earlyStart: true
        case .disabled, .exception, .manual, .automatic: false
        }
    }
}

/// The Follow schedule card's orange line with Resume: "Paused until …" during an override, "<Phase>
/// started early" during an early start; nil otherwise.
func pausedCardLine(_ status: AppStatus, calendar: Calendar, locale: Locale) -> String? {
    switch status {
    case .override(let until): pausedLine(until: until, calendar: calendar, locale: locale)
    case .earlyStart(let e): earlyStartLine(e.profile)
    case .disabled, .exception, .manual, .automatic: nil
    }
}
