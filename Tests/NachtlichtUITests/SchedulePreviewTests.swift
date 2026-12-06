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

/// Live edits for the profile on screen, and the preview's end time for the banner.
@MainActor
struct LiveProfileEditTests {
    /// Automatic in Berlin at noon on 21 Dec: Day is on screen, steady.
    private func automaticRig() throws -> ExtendedControllerTests.Rig {
        let r = try ExtendedControllerTests().rig {
            $0.automatic = true
            $0.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        }
        #expect(profilesOnScreen(r.model.status) == [.day])
        return r
    }

    /// What the Schedule tab's sliders do: save the edit, then decide preview or live.
    private func edit(_ r: ExtendedControllerTests.Rig, _ kind: ProfileKind, brightness: Double) {
        var p = r.model.state.config.schedule[kind]
        p.adjustment.brightness = brightness
        r.model.send(.setProfile(kind, p))
        r.model.editedProfileLook(kind)
    }

    @Test func editingOnScreenProfileIsLive() throws {
        let r = try automaticRig()
        edit(r, .day, brightness: 0.74)
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
        #expect(r.model.previewEndsAt == nil)
        let day = r.model.state.config.schedule.day.adjustment
        #expect(r.out.applied.last == gains(for: day, floor: r.model.state.config.safetyFloor))
    }

    @Test func editingOnScreenProfileEndsOtherPreview() throws {
        let r = try automaticRig()
        edit(r, .night, brightness: 0.37)
        #expect(r.model.state.preview == .night)
        edit(r, .day, brightness: 0.74)
        #expect(r.model.state.preview == nil)
        #expect(!r.model.previewTimerArmed)
    }

    @Test func editingUnderOverrideStillPreviews() throws {
        let r = try automaticRig()
        r.model.send(.setBrightness(0.1))
        #expect(profilesOnScreen(r.model.status).isEmpty)
        edit(r, .day, brightness: 0.74)
        #expect(r.model.state.preview == .day)
        r.scheduler.advance(by: 6.1)
        #expect(r.model.state.preview == nil)
        guard case .override = r.model.status else {
            Issue.record("the manual adjustment should still be in force")
            return
        }
    }

    @Test func previewEndsAtFollowsPreview() throws {
        let r = try automaticRig()
        let t0 = r.clock.value
        edit(r, .night, brightness: 0.37)
        #expect(r.model.previewEndsAt == t0.addingTimeInterval(6))
        r.scheduler.advance(by: 2)
        edit(r, .night, brightness: 0.4)
        #expect(r.model.previewEndsAt == t0.addingTimeInterval(8))
        r.scheduler.advance(by: 6.1)
        #expect(r.model.previewEndsAt == nil)
        edit(r, .night, brightness: 0.37)
        r.model.send(.emergencyReset)
        #expect(r.model.previewEndsAt == nil)
        r.model.send(.enable)
        edit(r, .night, brightness: 0.37)
        r.model.prepareForExit()
        #expect(r.model.previewEndsAt == nil)
    }
}

@MainActor
struct LiveEditFadeTests {
    /// Night previewed, then a drag on the on-screen Day: the jump back must keep fading on the next tick.
    @Test func dragOnScreenProfileAfterPreviewKeepsFading() throws {
        let r = try ExtendedControllerTests().rig(animationDuration: 0.6) {
            $0.automatic = true
            $0.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        }
        func edit(_ kind: ProfileKind, _ b: Double) {
            var p = r.model.state.config.schedule[kind]
            p.adjustment.brightness = b
            r.model.send(.setProfile(kind, p))
            r.model.editedProfileLook(kind)
        }
        edit(.night, 0.37)
        edit(.day, 0.74)
        edit(.day, 0.73)
        #expect(r.model.state.preview == nil)
        let day = r.model.state.config.schedule.day.adjustment
        #expect(r.out.applied.last != gains(for: day, floor: r.model.state.config.safetyFloor))
    }
}
