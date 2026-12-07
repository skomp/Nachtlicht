import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Testing

@testable import NachtlichtUI

/// Records what the model sends; availability is set by the test.
@MainActor
final class FakeMagSafeLED: MagSafeLEDControl {
    var isAvailable = true
    var sent: [Bool] = []
    var refreshes = 0
    func refreshAvailability() { refreshes += 1 }
    func setOff(_ off: Bool) { sent.append(off) }
}

@MainActor
struct MagSafeLEDModelTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    static func at(_ h: Int, _ m: Int, day: Int = 21) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    struct Rig {
        let model: AppModel
        let led: FakeMagSafeLED?
        let clock: Box<Date>
    }

    /// Automatic mode, default schedule (Night 22:00 with a 45-minute fade, Morning 07:00), Berlin.
    func rig(at t: Date = at(12, 0), withLED: Bool = true, _ edit: (inout NachtlichtConfig) -> Void = { _ in })
        throws -> Rig
    {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-led-\(UUID().uuidString)")
        TempDirs.shared.add(dir)
        let store = ConfigStore(directory: dir)
        var config = NachtlichtConfig.defaults
        config.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        edit(&config)
        try store.save(config)
        let clock = Box(t)
        let led = withLED ? FakeMagSafeLED() : nil
        let model = AppModel(
            store: store, output: FakeOutput(), clock: { clock.value }, calendar: Self.calendar, startDisabled: false,
            animationDuration: 0, magSafeLED: led)
        model.scheduler = FakeScheduler(clock: clock)
        model.start()
        return Rig(model: model, led: led, clock: clock)
    }

    @Test func noControlMeansUnavailable() throws {
        let r = try rig(withLED: false)
        #expect(!r.model.magSafeLEDAvailable)
        r.model.refreshMagSafeLEDAvailability()  // no crash, nothing to ask
    }

    @Test func availabilityFollowsTheControl() throws {
        let r = try rig()
        #expect(r.led?.refreshes == 1)  // pinged at launch
        #expect(r.model.magSafeLEDAvailable)
        r.led?.isAvailable = false
        #expect(!r.model.magSafeLEDAvailable)
        r.model.refreshMagSafeLEDAvailability()
        #expect(r.led?.refreshes == 2)
    }

    @Test func startSendsTheWantedState() throws {
        #expect(try rig().led?.sent == [false])
        #expect(try rig(at: Self.at(23, 30)).led?.sent == [true])
    }

    @Test func sendsOnlyChanges() throws {
        let r = try rig()
        r.model.send(.evaluate)
        r.model.send(.setKelvin(3000))
        #expect(r.led?.sent == [false])
    }

    @Test func profileChangeSendsOffAndBack() throws {
        let r = try rig(at: Self.at(21, 30))
        r.clock.value = Self.at(22, 0)
        r.model.send(.evaluate)
        #expect(r.led?.sent == [false, true])
        r.clock.value = Self.at(7, 15, day: 22)
        r.model.send(.evaluate)
        #expect(r.led?.sent == [false, true])
        r.clock.value = Self.at(7, 30, day: 22)
        r.model.send(.evaluate)
        #expect(r.led?.sent == [false, true, false])
    }

    @Test func disableHandsBackAndEnableTurnsOffAgain() throws {
        let r = try rig(at: Self.at(23, 30))
        r.model.send(.disable(.indefinitely))
        r.model.send(.enable)
        #expect(r.led?.sent == [true, false, true])
    }

    @Test func popoverSwitchSendsAndShows() throws {
        let r = try rig()
        #expect(!r.model.displayedMagSafeLEDOff)
        r.model.send(.setMagSafeLEDOff(true))
        #expect(r.model.displayedMagSafeLEDOff)
        #expect(r.led?.sent == [false, true])
        // While disabled the switch shows what would apply, and the helper gets "system".
        r.model.send(.disable(.indefinitely))
        #expect(r.model.displayedMagSafeLEDOff)
        #expect(r.led?.sent == [false, true, false])
    }

    @Test func quitHandsBackOnceAndThenSendsNothing() throws {
        let r = try rig(at: Self.at(23, 30))
        r.model.prepareForExit()
        r.model.prepareForExit()
        #expect(r.led?.sent == [true, false])
        r.model.send(.evaluate)
        #expect(r.led?.sent == [true, false])
    }

    /// A slider-only override follows the schedule's LED, so the evaluation timer must wake at the start
    /// of the Night fade, not only when the override expires at its end.
    @Test func sliderOverrideStillWakesForTheLED() throws {
        let r = try rig(at: Self.at(21, 30))
        r.model.send(.setKelvin(3000))
        #expect(r.model.scheduledEvaluation == Self.at(22, 0))
    }
}
