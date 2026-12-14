import NachtlichtCore
import Testing

@testable import NachtlichtPlatform

@Suite struct HotKeyPlanTests {
    private let cmd = KeyCombo.cmdKey
    private let defaultReset = Shortcuts.defaults[.emergencyReset]!

    @Test func defaultsPlanEmergencyFirstThenAllCasesOrder() {
        let plan = HotKeyPlan.make(Shortcuts.defaults)
        // Every action with a default; Start next phase has none.
        #expect(plan.attempts.map(\.action) == ShortcutAction.allCases.filter { $0 != .startNextPhase })
        #expect(plan.attempts.first?.action == .emergencyReset)
        #expect(plan.preFailed.isEmpty)
        #expect(!plan.emergencyFellBack)
    }

    @Test func emptyModifierIsRejected() {
        var b = Shortcuts.defaults
        b[.warmer] = KeyCombo(keyCode: 0x00, modifiers: 0)
        let plan = HotKeyPlan.make(b)
        #expect(plan.preFailed == [.warmer])
        #expect(!plan.attempts.contains { $0.action == .warmer })
    }

    @Test func shiftOnlyIsRejected() {
        var b = Shortcuts.defaults
        b[.cooler] = KeyCombo(keyCode: 0x00, modifiers: KeyCombo.shiftKey)
        #expect(HotKeyPlan.make(b).preFailed == [.cooler])
    }

    @Test func duplicateComboFailsLaterAction() {
        var b = Shortcuts.defaults
        b[.dimmer] = b[.brighter]
        let plan = HotKeyPlan.make(b)
        #expect(plan.preFailed == [.dimmer])
        #expect(plan.conflictsWithEmergency.isEmpty)
        #expect(plan.attempts.contains { $0.action == .brighter })
    }

    @Test func duplicateOfResetLosesToReset() {
        var b = Shortcuts.defaults
        b[.toggleDisable] = b[.emergencyReset]
        let plan = HotKeyPlan.make(b)
        #expect(plan.preFailed == [.toggleDisable])
        #expect(plan.conflictsWithEmergency == [.toggleDisable])
        #expect(plan.attempts.first?.action == .emergencyReset)
    }

    /// M-4: the reset falls back to ⌃⌥⌘0, which another action holds. That action is pre-failed because
    /// of the reset, not because another app uses the combo.
    @Test func actionOnFallbackComboConflictsWithEmergency() {
        var b = Shortcuts.defaults
        b[.emergencyReset] = KeyCombo(keyCode: 0x00, modifiers: KeyCombo.shiftKey)  // unusable
        b[.warmer] = defaultReset
        let plan = HotKeyPlan.make(b)
        #expect(plan.emergencyFellBack)
        #expect(plan.attempts.first?.combo == defaultReset)
        #expect(plan.preFailed == [.warmer])
        #expect(plan.conflictsWithEmergency == [.warmer])
        #expect(!plan.attempts.contains { $0.action == .warmer })
    }

    @Test func missingResetUsesDefault() {
        var b = Shortcuts.defaults
        b[.emergencyReset] = nil
        let plan = HotKeyPlan.make(b)
        #expect(plan.attempts.first?.action == .emergencyReset)
        #expect(plan.attempts.first?.combo == defaultReset)
        #expect(plan.emergencyFellBack)
    }

    @Test func invalidResetFallsBackToDefault() {
        var b = Shortcuts.defaults
        b[.emergencyReset] = KeyCombo(keyCode: 0x00, modifiers: KeyCombo.shiftKey)
        let plan = HotKeyPlan.make(b)
        #expect(plan.attempts.first?.combo == defaultReset)
        #expect(plan.emergencyFellBack)
        #expect(!plan.preFailed.contains(.emergencyReset))
    }

    @Test func customValidResetKeptWithoutFallback() {
        var b = Shortcuts.defaults
        let custom = KeyCombo(keyCode: 0x12, modifiers: cmd)
        b[.emergencyReset] = custom
        let plan = HotKeyPlan.make(b)
        #expect(plan.attempts.first?.combo == custom)
        #expect(plan.retryCombo == defaultReset)
        #expect(!plan.emergencyFellBack)
    }

    @Test func removedActionsAreNotRegistered() {
        let plan = HotKeyPlan.make([.emergencyReset: defaultReset])
        #expect(plan.attempts.map(\.action) == [.emergencyReset])
    }
}
