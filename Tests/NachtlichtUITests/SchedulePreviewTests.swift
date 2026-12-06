import Foundation
import Testing
@testable import NachtlichtCore
@testable import NachtlichtUI

/// The Schedule settings preview: 6 s after the last slider change, then back to the real state.
@MainActor
struct SchedulePreviewTests {
    private func rig(_ edit: (inout NachtlichtConfig) -> Void = { _ in }) throws -> ExtendedControllerTests.Rig {
        try ExtendedControllerTests().rig(edit)
    }

    private func profileGains(_ r: ExtendedControllerTests.Rig, _ kind: ProfileKind) -> ChannelGains {
        gains(for: r.model.state.config.schedule[kind].adjustment, floor: r.model.state.config.safetyFloor)
    }

    @Test func previewShowsProfileOnScreen() throws {
        let r = try rig { $0.flicker.enabled = false }
        let before = r.out.applied.last
        r.model.previewProfile(.evening)
        #expect(r.model.state.preview == .evening)
        #expect(r.out.applied.last == profileGains(r, .evening))
        #expect(r.out.applied.last != before)
    }

    /// A drag sends `.setProfile` and `previewProfile` on every tick; a tick must not cut the fade-in short.
    @Test func sliderDragKeepsFadingIn() throws {
        let r = try ExtendedControllerTests().rig(animationDuration: 0.6)
        r.model.previewProfile(.evening)
        var p = r.model.state.config.schedule.evening
        p.adjustment.brightness = 0.37
        r.model.send(.setProfile(.evening, p))
        r.model.previewProfile(.evening)
        #expect(r.model.state.preview == .evening)
        #expect(r.out.applied.last != profileGains(r, .evening))
    }

    @Test func previewEndsSixSecondsAfterLastChange() throws {
        let r = try rig()
        let before = r.out.applied.last
        r.model.previewProfile(.evening)
        r.scheduler.advance(by: 4)
        r.model.previewProfile(.evening)
        r.scheduler.advance(by: 4)
        #expect(r.model.state.preview == .evening)
        r.scheduler.advance(by: 2.1)
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
        #expect(r.out.applied.last == before)
    }

    @Test func switchingProfileRestartsPreview() throws {
        let r = try rig()
        r.model.previewProfile(.evening)
        r.scheduler.advance(by: 3)
        r.model.previewProfile(.night)
        #expect(r.model.state.preview == .night)
        #expect(r.out.applied.last == profileGains(r, .night))
        r.scheduler.advance(by: 5.9)
        #expect(r.model.state.preview == .night)
        r.scheduler.advance(by: 0.2)
        #expect(r.model.state.preview == nil)
    }

    @Test func emergencyResetCancelsPreviewTimer() throws {
        let r = try rig()
        r.model.previewProfile(.night)
        r.model.send(.emergencyReset)
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
    }

    @Test func prepareForExitEndsPreview() throws {
        let r = try rig()
        r.model.previewProfile(.night)
        r.model.prepareForExit()
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
    }

    @Test func endPreviewEndsAtOnceAndIsIdempotent() throws {
        let r = try rig()
        let before = r.out.applied.last
        r.model.previewProfile(.evening)
        r.model.endPreview()
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
        #expect(r.out.applied.last == before)
        let applies = r.out.plans.count
        r.model.endPreview()
        #expect(r.out.plans.count == applies)
    }

    @Test func previewWhileDisabledDoesNotPin() throws {
        let r = try ExtendedControllerTests().pinnedRig()
        r.model.send(.disable(.indefinitely))
        r.scheduler.advance(by: 2)
        #expect(!r.model.pinActive)
        let level = r.backlight?.current
        r.model.previewProfile(.night)
        r.scheduler.advance(by: 2)
        #expect(!r.model.pinActive)
        #expect(r.backlight?.current == level)
        #expect(r.model.isDisabledNow)
    }
}
