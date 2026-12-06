import Testing
import Foundation
@testable import NachtlichtCore

@Suite struct BacklightPinnerTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    @Test func onTargetDoesNothing() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0.85, at: at(0)) == .none)
        #expect(p.observe(level: 0.851, at: at(5)) == .none)
    }

    @Test func driftIsRepinnedAfterSettle() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0.846, at: at(0)) == .none)
        #expect(p.observe(level: 0.846, at: at(0.2)) == .none)
        #expect(p.observe(level: 0.846, at: at(0.4)) == .none)
        #expect(p.observe(level: 0.846, at: at(0.55)) == .set(0.85))
        #expect(p.target == 0.85)
    }

    @Test func keyStepIsAdoptedAfterGlide() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0.79, at: at(0)) == .none)
        #expect(p.observe(level: 0.75, at: at(0.2)) == .none)
        #expect(p.observe(level: 0.6875, at: at(0.45)) == .none)
        #expect(p.observe(level: 0.6875, at: at(0.7)) == .none)
        #expect(p.observe(level: 0.6875, at: at(1.0)) == .adopt(0.6875))
        #expect(p.target == 0.6875)
    }

    /// Ruling R5: a settled level outside FlickerSettings.levelRange is never adopted (e.g. 0 around
    /// display sleep); it is re-pinned.
    @Test func levelOutsideRangeIsRepinnedNotAdopted() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0, at: at(0)) == .none)
        #expect(p.observe(level: 0, at: at(0.55)) == .set(0.85))
        #expect(p.target == 0.85)
        var q = BacklightPinner(target: 0.37)
        #expect(q.observe(level: 0.0625, at: at(0)) == .none)
        #expect(q.observe(level: 0.0625, at: at(0.55)) == .set(0.37))
        #expect(q.target == 0.37)
        #expect(FlickerSettings.levelRange == 0.1...1)
    }

    @Test func isSettlingTracksTheWindow() {
        var p = BacklightPinner(target: 0.85)
        #expect(!p.isSettling)
        _ = p.observe(level: 0.853, at: at(0))
        #expect(p.isSettling)
        #expect(p.observe(level: 0.853, at: at(0.55)) == .set(0.85))
        #expect(!p.isSettling)
        _ = p.observe(level: 0.7875, at: at(1))
        #expect(p.isSettling)
        _ = p.observe(level: 0.85, at: at(1.2))  // back on target closes it
        #expect(!p.isSettling)
    }

    @Test func secondKeyPressDuringSettleRestartsWindow() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0.7875, at: at(0)) == .none)
        #expect(p.observe(level: 0.725, at: at(0.3)) == .none)
        #expect(p.observe(level: 0.725, at: at(0.6)) == .none)
        #expect(p.observe(level: 0.725, at: at(0.85)) == .adopt(0.725))
        #expect(p.target == 0.725)
    }

    private func slowDrift(to end: Double) -> (BacklightPinner, TimeInterval, Double, [PinAction]) {
        var p = BacklightPinner(target: 0.375)
        var level = 0.375
        var time = 0.0
        var actions: [PinAction] = []
        while level > end {
            level -= 0.00051
            time += 0.016
            actions.append(p.observe(level: level, at: at(time)))
        }
        actions.append(p.observe(level: level, at: at(time + 0.6)))
        return (p, time + 0.6, level, actions)
    }

    @Test func largeSlowDriftIsRepinnedNotAdopted() {
        let (p, _, _, actions) = slowDrift(to: 0.331)
        #expect(actions.dropLast().allSatisfy { $0 == .none })
        #expect(actions.last == .set(0.375))
        #expect(p.target == 0.375)
    }

    @Test func slowDriftBeyondKeyThresholdIsRepinned() {
        let (p, _, _, actions) = slowDrift(to: 0.301)
        #expect(actions.dropLast().allSatisfy { $0 == .none })
        #expect(actions.last == .set(0.375))
        #expect(p.target == 0.375)
    }

    @Test func overriddenSetIsRepinnedAgainNotAdopted() {
        var (p, time, level, actions) = slowDrift(to: 0.301)
        #expect(actions.last == .set(0.375))
        // The set was overridden: the drifted level is observed again.
        #expect(p.observe(level: level, at: at(time + 0.1)) == .none)
        #expect(p.observe(level: level, at: at(time + 0.3)) == .none)
        #expect(p.observe(level: level, at: at(time + 0.7)) == .set(0.375))
        #expect(p.target == 0.375)
    }

    @Test func nilReadingIgnored() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: nil, at: at(0)) == .none)
        #expect(p.observe(level: .nan, at: at(1)) == .none)
        #expect(p.observe(level: .infinity, at: at(2)) == .none)
    }

    @Test func retargetClearsOpenWindow() {
        var p = BacklightPinner(target: 0.85)
        #expect(p.observe(level: 0.79, at: at(0)) == .none)
        p.retarget(0.74)
        #expect(p.target == 0.74)
        #expect(p.observe(level: 0.74, at: at(1)) == .none)
        #expect(p.observe(level: 0.738, at: at(2)) == .none)
    }

    @Test func fadeEndsExactlyOnTarget() {
        let v = backlightFade(from: 0.577, to: 0.85)
        #expect(v.count == 30)
        #expect(v.last == 0.85)
        #expect(zip(v, v.dropFirst()).allSatisfy { $0 < $1 })
        #expect(v.first! > 0.577)
        #expect(backlightFade(from: 0.577, to: 0.85, duration: 0) == [0.85])
        #expect(backlightFade(from: 0.85, to: 0.577).last == 0.577)
    }
}
