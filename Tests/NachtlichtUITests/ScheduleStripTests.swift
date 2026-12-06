import Foundation
import Testing
@testable import NachtlichtCore
@testable import NachtlichtUI

private let berlin: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return c
}()

private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
    berlin.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

private let schedule: ScheduleConfig = {
    var s = NachtlichtConfig.defaults.schedule
    s.location = GeoLocation(latitude: 53.6, longitude: 9.87)
    return s
}()

private func target(_ t: Date) -> ScheduleTarget { Schedule.target(at: t, schedule: schedule, calendar: berlin) }

@Suite struct ScheduleStripTests {
    @Test func samplesCoverTheDayEveryFiveMinutes() {
        let s = stripSamples(on: at(2026, 12, 6, 15), schedule: schedule, calendar: berlin)
        #expect(s.count == 289)
        #expect(s.first?.fraction == 0)
        #expect(s.last?.fraction == 1)
        #expect(s.first?.adjustment == target(at(2026, 12, 6)).adjustment)
        // 22:30 is sample 270.
        #expect(s[270].adjustment == target(at(2026, 12, 6, 22, 30)).adjustment)
        #expect(abs(s[270].fraction - 22.5 / 24) < 1e-9)
    }

    @Test func dstDaysHaveTheirRealLength() {
        let short = stripSamples(on: at(2027, 3, 28, 12), schedule: schedule, calendar: berlin)
        let long = stripSamples(on: at(2026, 10, 25, 12), schedule: schedule, calendar: berlin)
        #expect(short.count == 277)
        #expect(long.count == 301)
        #expect(short.last?.fraction == 1)
        #expect(long.last?.fraction == 1)
        #expect(zip(long, long.dropFirst()).allSatisfy { $0.fraction < $1.fraction })
    }

    @Test func onScreenWhenSteady() {
        let t = target(at(2026, 12, 6, 12))
        #expect(t.transitioningTo == nil)
        #expect(profilesOnScreen(.automatic(t)) == [t.activeProfile])
    }

    @Test func onScreenDuringAFadeIsBothProfiles() {
        let fading = (0..<288).lazy.map { target(at(2026, 12, 6).addingTimeInterval(Double($0) * 300)) }
            .first { $0.transitioningTo != nil }!
        #expect(profilesOnScreen(.automatic(fading)) == [fading.activeProfile, fading.transitioningTo!])
    }

    @Test func nothingOnScreenWhenOverriddenOrOff() {
        #expect(profilesOnScreen(.override(until: nil)).isEmpty)
        #expect(profilesOnScreen(.manual).isEmpty)
        #expect(profilesOnScreen(.disabled(until: nil)).isEmpty)
        #expect(profilesOnScreen(.exception(appName: "Photoshop")).isEmpty)
    }

    @Test func headers() {
        let steady = ScheduleTarget(
            adjustment: .neutral, activeProfile: .evening, transitioningTo: nil, nextProfile: .night,
            nextTransitionStart: .distantFuture, nextTransitionEnd: .distantFuture, nextUpdate: .distantFuture)
        #expect(profileHeader(.evening, target: steady, previewing: nil) == "Evening · active now")
        #expect(profileHeader(.night, target: steady, previewing: nil) == "Night")
        #expect(profileHeader(.night, target: steady, previewing: .night) == "Night · previewing")
        #expect(profileHeader(.evening, target: steady, previewing: .evening) == "Evening · previewing")
        var fade = steady
        fade.transitioningTo = .night
        // No fade states in the headings: the outgoing profile stays "active now" until the fade ends.
        #expect(profileHeader(.evening, target: fade, previewing: nil) == "Evening · active now")
        #expect(profileHeader(.night, target: fade, previewing: nil) == "Night")
    }

    @Test func bannerCopy() {
        #expect(previewBannerText(.night, secondsLeft: 4) == "Previewing Night. Back to the current look in 4 s.")
    }

    @Test func accessibilityLabelListsStarts() {
        let starts: [(kind: ProfileKind, start: Date)] = [(.evening, at(2026, 12, 6, 16, 5)), (.night, at(2026, 12, 6, 22))]
        let label = stripAccessibilityLabel(starts: starts, calendar: berlin, locale: Locale(identifier: "en_GB"))
        #expect(label == "Today's schedule: Evening from 16:05, Night from 22:00")
    }

    @Test func sentenceUnderTheStrip() {
        let gb = Locale(identifier: "en_GB")
        let evening = ScheduleTarget(
            adjustment: .neutral, activeProfile: .evening, transitioningTo: nil, nextProfile: .night,
            nextTransitionStart: at(2026, 12, 6, 20, 30), nextTransitionEnd: .distantFuture, nextUpdate: .distantFuture)
        func line(_ s: AppStatus) -> String { stripSentence(status: s, schedule: evening, calendar: berlin, locale: gb) }
        #expect(line(.automatic(evening)) == "Now: Evening · Night at 20:30")
        #expect(line(.override(until: at(2026, 12, 6, 21, 15))) == "Now: Manual until 21:15. Schedule: Evening.")
        #expect(line(.disabled(until: nil)) == "Now: Disabled. Schedule: Evening.")
        #expect(line(.exception(appName: "Photoshop")) == "Now: Paused while Photoshop is in front. Schedule: Evening.")
        #expect(line(.manual) == "Automatic is off, so the schedule is not applied.")
        var fading = evening
        fading.transitioningTo = .night
        #expect(line(.override(until: nil)) == "Now: Manual. Schedule: Evening.")
        #expect(stripSentence(status: .disabled(until: nil), schedule: fading, calendar: berlin, locale: gb)
            == "Now: Disabled. Schedule: Evening → Night.")
    }

    @Test func timingKeyIgnoresTheLook() {
        let day = at(2026, 12, 6, 15)
        var edited = schedule
        edited.evening.adjustment.brightness = 0.37
        edited.night.adjustment.kelvin = 1900
        #expect(StripTimingKey(day: day, schedule: schedule, calendar: berlin)
            == StripTimingKey(day: day, schedule: edited, calendar: berlin))
        var moved = schedule
        moved.evening.transitionMinutes = 30
        #expect(StripTimingKey(day: day, schedule: schedule, calendar: berlin)
            != StripTimingKey(day: day, schedule: moved, calendar: berlin))
    }

    @Test func colouringCachedTimingMatchesTheSchedule() {
        var edited = schedule
        edited.evening.adjustment = DisplayAdjustment(kelvin: 2200, deepRed: 0.3, brightness: 0.37)
        let timing = stripTiming(on: at(2026, 12, 6, 15), schedule: schedule, calendar: berlin)
        let coloured = timing.map { ($0.fraction, $0.adjustment(in: edited)) }
        let direct = stripSamples(on: at(2026, 12, 6, 15), schedule: edited, calendar: berlin)
        #expect(coloured.count == direct.count)
        #expect(zip(coloured, direct).allSatisfy { $0.0 == $1.fraction && $0.1 == $1.adjustment })
    }
}
