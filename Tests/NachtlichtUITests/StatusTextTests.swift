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
}
