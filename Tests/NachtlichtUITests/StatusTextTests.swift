import Foundation
import NachtlichtCore
import Testing

@testable import NachtlichtUI

struct StatusTextTests {
    let locale = Locale(identifier: "en_GB")
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    // 2026-06-01 15:53:00 UTC (non-round minute)
    let t = Date(timeIntervalSince1970: 1_780_329_180)

    func target(active: ProfileKind, to: ProfileKind?, next: ProfileKind) -> ScheduleTarget {
        ScheduleTarget(
            adjustment: DisplayAdjustment(kelvin: 4321, deepRed: 0.1, brightness: 0.7),
            activeProfile: active, transitioningTo: to, nextProfile: next,
            nextTransitionStart: t, nextTransitionEnd: t, nextUpdate: t)
    }

    @Test func earlyStartTexts() {
        let fading = AppStatus.earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: true, until: t))
        let holding = AppStatus.earlyStart(EarlyStartStatus(profile: .morning, fromProfile: .night, fading: false, until: t))
        let sched = target(active: .night, to: nil, next: .morning)
        #expect(popoverHeaderLine(for: fading, target: sched, calendar: calendar, locale: locale) == "Night → Morning")
        #expect(popoverHeaderLine(for: holding, target: sched, calendar: calendar, locale: locale) == "Morning")
        #expect(statusLine(for: fading, calendar: calendar, locale: locale) == "Night → Morning · started early")
        #expect(statusLine(for: holding, calendar: calendar, locale: locale) == "Morning · started early")
        #expect(earlyStartLine(.morning) == "Morning started early")
        #expect(profilesOnScreen(holding) == [.morning])
        #expect(stripSentence(status: holding, schedule: sched, calendar: calendar, locale: locale)
            == "Now: Morning · started early. Schedule: Night.")
        #expect(pausedCardLine(holding, calendar: calendar, locale: locale) == "Morning started early")
        #expect(pausedCardLine(.override(until: t), calendar: calendar, locale: locale) == "Paused until 15:53")
        #expect(pausedCardLine(.automatic(sched), calendar: calendar, locale: locale) == nil)
        #expect(holding.offersResume && AppStatus.override(until: nil).offersResume && !AppStatus.automatic(sched).offersResume)
        #expect(offersSaveToPhase(status: holding, keepable: DisplayAdjustment(kelvin: 2730, deepRed: 0, brightness: 0.74),
            phase: DisplayAdjustment(kelvin: 4500, deepRed: 0, brightness: 0.9)) == false)
    }

    @Test func exception() {
        #expect(statusLine(for: .exception(appName: "Photoshop"), calendar: calendar, locale: locale)
            == "Paused while Photoshop is in front")
    }

    @Test func automaticSteady() {
        let s = statusLine(for: .automatic(target(active: .day, to: nil, next: .evening)), calendar: calendar, locale: locale)
        #expect(s == "Day · Evening at 15:53")
    }

    @Test func automaticFading() {
        let s = statusLine(for: .automatic(target(active: .evening, to: .night, next: .morning)), calendar: calendar, locale: locale)
        #expect(s == "Evening → Night")
    }

    @Test func overrideWithAndWithoutTime() {
        #expect(statusLine(for: .override(until: t), calendar: calendar, locale: locale) == "Manual until 15:53")
        #expect(statusLine(for: .override(until: nil), calendar: calendar, locale: locale) == "Manual")
    }

    @Test func manualAndDisabled() {
        #expect(statusLine(for: .manual, calendar: calendar, locale: locale) == "Manual")
        #expect(statusLine(for: .disabled(until: t), calendar: calendar, locale: locale) == "Disabled until 15:53")
        #expect(statusLine(for: .disabled(until: nil), calendar: calendar, locale: locale) == "Disabled")
    }

    @Test func captionResolved() {
        let day = calendar.startOfDay(for: t)
        let starts: [(kind: ProfileKind, start: Date)] = [(.day, t)]
        #expect(startCaption(for: .day, starts: starts, on: day, calendar: calendar, locale: locale) == "Starts at 15:53")
    }

    @Test func captionOtherDay() {
        let day = calendar.startOfDay(for: t)
        let next = t.addingTimeInterval(86_400)
        #expect(
            startCaption(for: .night, starts: [(.night, next)], on: day, calendar: calendar, locale: locale)
                == "Starts at 15:53 the next day")
        let prev = t.addingTimeInterval(-86_400)
        #expect(
            startCaption(for: .night, starts: [(.night, prev)], on: day, calendar: calendar, locale: locale)
                == "Starts at 15:53 the previous day")
    }

    @Test func captionSkipped() {
        let day = calendar.startOfDay(for: t)
        #expect(
            startCaption(for: .morning, starts: [(.day, t)], on: day, calendar: calendar, locale: locale)
                == "Skipped today (starts at the same time as or after the next profile)")
    }

    @Test func locationCaptions() {
        let day = calendar.startOfDay(for: t)
        #expect(
            locationCaption(location: nil, on: day, calendar: calendar, locale: locale)
                == "Using 07:00 / 19:00 (no location)")
        #expect(
            locationCaption(location: GeoLocation(latitude: 89.5, longitude: 10), on: day, calendar: calendar, locale: locale)
                == "Using 07:00 / 19:00 (polar day/night)")
        let c = locationCaption(location: GeoLocation(latitude: 51.5, longitude: -0.12), on: day, calendar: calendar, locale: locale)
        #expect(c.hasPrefix("Sunrise ") && c.contains(", sunset "))
    }

    // MARK: - Popover (Control Center layout)

    /// 22:15 UTC on the day of `t`.
    var at2215: Date { calendar.startOfDay(for: t).addingTimeInterval(22 * 3600 + 15 * 60) }

    @Test func headerLineWhenOff() {
        let steady = target(active: .night, to: nil, next: .morning)
        #expect(popoverHeaderLine(for: .disabled(until: nil), target: steady, calendar: calendar, locale: locale) == "Off")
        #expect(popoverHeaderLine(for: .disabled(until: at2215), target: steady, calendar: calendar, locale: locale)
            == "Off until 22:15")
    }

    @Test func headerLineShowsThePhase() {
        let steady = target(active: .night, to: nil, next: .morning)
        let fading = target(active: .day, to: .evening, next: .night)
        #expect(popoverHeaderLine(for: .automatic(steady), target: steady, calendar: calendar, locale: locale) == "Night")
        #expect(popoverHeaderLine(for: .automatic(fading), target: fading, calendar: calendar, locale: locale)
            == "Day → Evening")
        #expect(popoverHeaderLine(for: .override(until: at2215), target: steady, calendar: calendar, locale: locale)
            == "Night")
        #expect(popoverHeaderLine(for: .override(until: nil), target: fading, calendar: calendar, locale: locale)
            == "Day → Evening")
    }

    @Test func headerLineExceptionAndManual() {
        let steady = target(active: .night, to: nil, next: .morning)
        #expect(popoverHeaderLine(for: .exception(appName: "Photoshop"), target: steady, calendar: calendar, locale: locale)
            == "Paused while Photoshop is in front")
        #expect(popoverHeaderLine(for: .manual, target: steady, calendar: calendar, locale: locale) == "Manual")
    }

    @Test func pausedLineWithAndWithoutExpiry() {
        #expect(pausedLine(until: at2215, calendar: calendar, locale: locale) == "Paused until 22:15")
        #expect(pausedLine(until: nil, calendar: calendar, locale: locale) == "Paused by your changes")
    }

    /// The card's second line without an override: what comes next, or why there is no schedule.
    /// It always has text, so the card keeps its height and the sliders below never move.
    @Test func scheduleCardLineWithoutOverride() {
        var next = target(active: .day, to: nil, next: .evening)
        next.nextTransitionStart = at2215
        #expect(scheduleCardLine(automatic: true, target: next, calendar: calendar, locale: locale) == "Evening at 22:15")
        #expect(scheduleCardLine(automatic: false, target: next, calendar: calendar, locale: locale)
            == "The sliders stay as you set them")
    }

    @Test func brightnessValueText() {
        #expect(sliderValueText(brightness: 0.75, effective: 0.75) == "75 %")
        #expect(sliderValueText(brightness: 0.75, effective: 0.7504) == "75 %")
        #expect(sliderValueText(brightness: 0.30, effective: 0.45) == "30 % · floor 45 %")
    }

    @Test func kelvinAndDeepRedValueTexts() {
        #expect(kelvinValueText(3300.4, locale: Locale(identifier: "de_DE")) == "3.300 K")
        #expect(kelvinValueText(3300, locale: locale) == "3,300 K")
        #expect(kelvinValueText(500, locale: locale) == "500 K")
        #expect(deepRedValueText(0.06) == "Deep red 6 %")
    }

    @Test func saveToPhaseOnlyDuringAnOverrideThatDiffers() {
        let phase = DisplayAdjustment(kelvin: 3300, deepRed: 0.06, brightness: 0.75)
        var mine = phase
        mine.kelvin = 2900
        var sameShown = phase
        sameShown.kelvin = 3300.3
        sameShown.brightness = 0.7504
        let steady = target(active: .night, to: nil, next: .morning)
        #expect(offersSaveToPhase(status: .override(until: t), keepable: mine, phase: phase))
        #expect(offersSaveToPhase(status: .override(until: nil), keepable: mine, phase: phase))
        #expect(!offersSaveToPhase(status: .override(until: t), keepable: sameShown, phase: phase))
        #expect(!offersSaveToPhase(status: .override(until: t), keepable: nil, phase: phase))
        #expect(!offersSaveToPhase(status: .automatic(steady), keepable: mine, phase: phase))
        #expect(!offersSaveToPhase(status: .manual, keepable: mine, phase: phase))
        #expect(!offersSaveToPhase(status: .disabled(until: nil), keepable: mine, phase: phase))
        #expect(!offersSaveToPhase(status: .exception(appName: "Photoshop"), keepable: mine, phase: phase))
    }

    /// The Save row also appears when only the MagSafe LED differs from the phase's (spec goal 3).
    @Test func saveOfferedWhenOnlyTheLEDDiffers() {
        let phase = DisplayAdjustment(kelvin: 3300, deepRed: 0.2, brightness: 0.75)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let o = AppStatus.override(until: t)
        #expect(offersSaveToPhase(status: o, keepable: phase, phase: phase, keepableLEDOff: true, phaseLEDOff: false))
        #expect(offersSaveToPhase(status: o, keepable: phase, phase: phase, keepableLEDOff: false, phaseLEDOff: true))
        #expect(!offersSaveToPhase(status: o, keepable: phase, phase: phase, keepableLEDOff: true, phaseLEDOff: true))
        // No LED value of its own (or no helper): only the screen values count.
        #expect(!offersSaveToPhase(status: o, keepable: phase, phase: phase, keepableLEDOff: nil, phaseLEDOff: true))
        #expect(!offersSaveToPhase(status: o, keepable: nil, phase: phase, keepableLEDOff: true, phaseLEDOff: false))
        #expect(!offersSaveToPhase(status: .manual, keepable: phase, phase: phase, keepableLEDOff: true, phaseLEDOff: false))
        // Settings' "Use current settings" uses the same comparison in any mode.
        #expect(keepableDiffers(keepable: phase, phase: phase, keepableLEDOff: true, phaseLEDOff: false))
        #expect(!keepableDiffers(keepable: phase, phase: phase, keepableLEDOff: nil, phaseLEDOff: true))
        #expect(!keepableDiffers(keepable: nil, phase: phase, keepableLEDOff: true, phaseLEDOff: false))
    }

    @Test func keyboardSettingsURLIsTheOwnerConfirmedPage() {
        #expect(keyboardSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
    }
}
