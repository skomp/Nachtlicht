import Foundation
import NachtlichtCore
import Testing

@testable import NachtlichtUI

struct AnchorSwitchTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    @Test func keepsOffsetBetweenOffsetTypes() {
        let a = anchor(switchingTo: .sunset, from: .sunrise(offsetMinutes: -35), resolvedStart: nil, calendar: calendar)
        #expect(a == .sunset(offsetMinutes: -35))
    }

    @Test func fromTimeStartsAtZeroOffset() {
        let a = anchor(switchingTo: .wake, from: .clock(TimeOfDay(hour: 9, minute: 7)), resolvedStart: nil, calendar: calendar)
        #expect(a == .wake(offsetMinutes: 0))
    }

    @Test func toTimeRoundsResolvedStartToFiveMinutes() {
        // 15:53 UTC rounds to 15:55
        let t = Date(timeIntervalSince1970: 1_780_329_180)
        let a = anchor(switchingTo: .time, from: .sunset(offsetMinutes: 12), resolvedStart: t, calendar: calendar)
        #expect(a == .clock(TimeOfDay(hour: 15, minute: 55)))
        // 15:52 rounds down to 15:50
        let b = anchor(switchingTo: .time, from: .sunset(offsetMinutes: 12), resolvedStart: t.addingTimeInterval(-60), calendar: calendar)
        #expect(b == .clock(TimeOfDay(hour: 15, minute: 50)))
    }

    @Test func roundingNeverLeavesTheDay() {
        let t = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 23, minute: 58))!
        let a = anchor(switchingTo: .time, from: .wake(offsetMinutes: 0), resolvedStart: t, calendar: calendar)
        #expect(a == .clock(TimeOfDay(hour: 23, minute: 55)))
    }
}
