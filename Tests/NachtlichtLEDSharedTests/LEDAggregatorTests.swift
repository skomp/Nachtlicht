import Testing
@testable import NachtlichtLEDShared

@Suite struct LEDAggregatorTests {
    @Test func onlyOffAndSystemExist() {
        #expect(LEDValue.off.rawValue == 0x01)
        #expect(LEDValue.system.rawValue == 0x00)
        #expect(LEDValue(rawValue: 0x03) == nil)
    }

    @Test func startsAtSystemWithNothingToWrite() {
        let a = LEDAggregator()
        #expect(a.wanted == .system)
        #expect(a.pendingWrite == nil)
        #expect(!a.reappliesAfterPowerChange)
    }

    @Test func offWhileAnyConnectionWantsOff() {
        var a = LEDAggregator()
        a.set(1, off: true)
        a.set(2, off: false)
        #expect(a.wanted == .off)
        #expect(a.pendingWrite == .off)
        a.didWrite(.off)
        #expect(a.pendingWrite == nil)
        #expect(a.reappliesAfterPowerChange)
        a.set(1, off: false)
        #expect(a.wanted == .system)
        #expect(a.pendingWrite == .system)
        #expect(!a.reappliesAfterPowerChange)
    }

    @Test func invalidatedConnectionHandsBack() {
        var a = LEDAggregator()
        a.set(1, off: true)
        a.didWrite(.off)
        a.remove(1)
        #expect(a.wanted == .system)
        #expect(a.pendingWrite == .system)
    }

    @Test func anotherConnectionKeepsItOff() {
        var a = LEDAggregator()
        a.set(1, off: true)
        a.set(2, off: true)
        a.didWrite(.off)
        a.remove(1)
        #expect(a.wanted == .off)
        #expect(a.pendingWrite == nil)
    }

    @Test func failedWriteStaysPending() {
        var a = LEDAggregator()
        a.set(1, off: true)
        // No didWrite: the write failed.
        #expect(a.pendingWrite == .off)
    }

    @Test func reapplyDelays() {
        #expect(LEDAggregator.reapplyDelays == [0, 1, 5])
    }
}
