import AppKit
import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Testing

@testable import NachtlichtUI

struct DisplayRowOrderTests {
    @Test func onlineFirstThenOfflineSortedByNameThenKey() {
        let known: [DisplayKey: DisplaySettings] = [
            "A": DisplaySettings(name: "Built-in Retina Display", renderer: .overlay),
            "B": DisplaySettings(name: "Old name of B", excluded: true),
            "C": DisplaySettings(name: "Dell 2"),
            "D": DisplaySettings(name: "Dell 10", renderer: .gamma),
            "E": DisplaySettings(name: "Dell 2"),
        ]
        let online = [
            DisplayInfo(key: "B", id: 2, name: "Studio Display", isBuiltIn: false, gammaCapable: false),
            DisplayInfo(key: "F", id: 6, name: "projector", isBuiltIn: false, gammaCapable: true),
            DisplayInfo(key: "A", id: 1, name: "Built-in Retina Display", isBuiltIn: true, gammaCapable: true),
        ]
        let rows = displayRows(known: known, online: online)
        #expect(rows.map(\.key) == ["A", "F", "B", "C", "E", "D"])
        #expect(rows.map(\.online) == [true, true, true, false, false, false])
        // Online rows use the live name; offline rows the remembered one.
        #expect(rows.map(\.name) == ["Built-in Retina Display", "projector", "Studio Display", "Dell 2", "Dell 2", "Dell 10"])
        // The renderer in use comes from `route(for:choice:)`; offline displays have none.
        #expect(rows.map(\.route) == [.overlay, .gamma, .overlay, nil, nil, nil])
        #expect(rows[2].settings.excluded)
        #expect(rows[1].settings == DisplaySettings(name: "projector"))  // not remembered yet: defaults
        #expect(rows[5].settings.renderer == .gamma)
    }

    @Test func noDisplays() {
        #expect(displayRows(known: [:], online: []).isEmpty)
    }
}

struct PickerNameTests {
    private func info(_ key: DisplayKey, _ name: String) -> DisplayInfo {
        DisplayInfo(key: key, id: 1, name: name, isBuiltIn: false, gammaCapable: true)
    }

    @Test func duplicateNamesAreNumberedByKey() {
        let names = pickerNames([
            info("C", "DELL U2723QE"), info("A", "Built-in Retina Display"), info("B", "DELL U2723QE"),
            info("E", "DELL U2723QE"),
        ])
        #expect(names == [
            "A": "Built-in Retina Display", "B": "DELL U2723QE", "C": "DELL U2723QE (2)", "E": "DELL U2723QE (3)",
        ])
    }

    @Test func uniqueNamesAreUnchanged() {
        #expect(pickerNames([info("B", "Studio Display"), info("A", "Built-in")]) == ["A": "Built-in", "B": "Studio Display"])
        #expect(pickerNames([]).isEmpty)
    }
}

struct DisplaySelectionTests {
    private let online: [DisplayKey] = ["A", "B", "C"]

    @Test func onlineSelectionIsKept() {
        let asked = Box(false)
        let r = resolvedDisplaySelection(selected: "B", online: online) {
            asked.value = true
            return "C"
        }
        #expect(r == "B")
        #expect(!asked.value)  // the menu bar display is only looked up when needed
    }

    @Test func offlineOrMissingSelectionFallsBackToMenuBarDisplay() {
        #expect(resolvedDisplaySelection(selected: "Z", online: online) { "C" } == "C")
        #expect(resolvedDisplaySelection(selected: nil, online: online) { "C" } == "C")
    }

    @Test func thenToFirstOnlineDisplay() {
        #expect(resolvedDisplaySelection(selected: "Z", online: online) { nil } == "A")
        #expect(resolvedDisplaySelection(selected: nil, online: online) { "Y" } == "A")  // menu bar display unknown
    }

    @Test func noOnlineDisplays() {
        #expect(resolvedDisplaySelection(selected: "A", online: []) { "A" } == nil)
    }
}

struct ComboValidationTests {
    private let ctrlOptCmd = KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey

    @Test func needsControlOptionOrCommand() {
        let shiftOnly = KeyCombo(keyCode: 0x28, modifiers: KeyCombo.shiftKey)
        let bare = KeyCombo(keyCode: 0x28, modifiers: 0)
        #expect(validateCombo(shiftOnly, existing: Shortcuts.defaults, for: .warmer) == .failure(.needsModifier))
        #expect(validateCombo(bare, existing: Shortcuts.defaults, for: .warmer) == .failure(.needsModifier))
        for m in [KeyCombo.controlKey, KeyCombo.optionKey, KeyCombo.cmdKey | KeyCombo.optionKey] {
            let k = KeyCombo(keyCode: 0x28, modifiers: m | KeyCombo.shiftKey)
            #expect(validateCombo(k, existing: Shortcuts.defaults, for: .warmer) == .success(k))
        }
    }

    /// Ruling M3-13: ⌘ or ⌘⇧ alone would take app shortcuts such as ⌘W or ⌘Q system-wide.
    @Test func commandAloneIsRejected() {
        let cmd = KeyCombo(keyCode: 0x0D, modifiers: KeyCombo.cmdKey)
        let cmdShift = KeyCombo(keyCode: 0x0C, modifiers: KeyCombo.cmdKey | KeyCombo.shiftKey)
        #expect(validateCombo(cmd, existing: Shortcuts.defaults, for: .warmer) == .failure(.commandOnly))
        #expect(validateCombo(cmdShift, existing: Shortcuts.defaults, for: .warmer) == .failure(.commandOnly))
        let cmdCtrl = KeyCombo(keyCode: 0x0D, modifiers: KeyCombo.cmdKey | KeyCombo.controlKey)
        #expect(validateCombo(cmdCtrl, existing: Shortcuts.defaults, for: .warmer) == .success(cmdCtrl))
        #expect(ComboError.commandOnly.message == "Use ⌃ or ⌥ as well — ⌘ alone clashes with app shortcuts")
        #expect(recorderOutcome(keyCode: 0x0C, flags: [.command], existing: Shortcuts.defaults, for: .warmer)
            == .reject(.commandOnly))
    }

    @Test func conflictNamesTheOtherAction() {
        let warmer = Shortcuts.defaults[.warmer]!
        #expect(validateCombo(warmer, existing: Shortcuts.defaults, for: .cooler) == .failure(.conflict(.warmer)))
        let reset = Shortcuts.defaults[.emergencyReset]!
        #expect(validateCombo(reset, existing: Shortcuts.defaults, for: .dimmer) == .failure(.conflict(.emergencyReset)))
        #expect(ComboError.conflict(.warmer).message == "Already used by Warmer")
        #expect(ComboError.needsModifier.message == "Use at least one of ⌃, ⌥ or ⌘")
    }

    @Test func ownBindingAndUnboundAreAccepted() {
        let warmer = Shortcuts.defaults[.warmer]!
        #expect(validateCombo(warmer, existing: Shortcuts.defaults, for: .warmer) == .success(warmer))
        var b = Shortcuts.defaults
        b[.cooler] = nil
        let k = KeyCombo(keyCode: 0x28, modifiers: ctrlOptCmd)
        #expect(validateCombo(k, existing: b, for: .cooler) == .success(k))
    }

    @Test func recorderOutcomes() {
        // Esc cancels, with or without modifiers.
        #expect(recorderOutcome(keyCode: 53, flags: [], existing: Shortcuts.defaults, for: .warmer) == .cancel)
        #expect(recorderOutcome(keyCode: 53, flags: [.command], existing: Shortcuts.defaults, for: .warmer) == .cancel)
        // Caps Lock, Fn and the numeric pad flag are not part of a combo.
        let k = recorderOutcome(
            keyCode: 0x28, flags: [.control, .command, .capsLock, .function, .numericPad],
            existing: Shortcuts.defaults, for: .warmer)
        #expect(k == .commit(KeyCombo(keyCode: 0x28, modifiers: KeyCombo.controlKey | KeyCombo.cmdKey)))
        #expect(recorderOutcome(keyCode: 0x28, flags: [.shift], existing: Shortcuts.defaults, for: .warmer)
            == .reject(.needsModifier))
        #expect(recorderOutcome(keyCode: 0x7C, flags: [.control, .option, .command], existing: Shortcuts.defaults, for: .warmer)
            == .reject(.conflict(.cooler)))
    }

    @Test func carbonModifierMask() {
        #expect(carbonModifiers([.control, .option, .shift, .command])
            == KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.shiftKey | KeyCombo.cmdKey)
        #expect(carbonModifiers([.option]) == KeyCombo.optionKey)
        #expect(carbonModifiers([]) == 0)
    }

    @Test func everyActionHasATitle() {
        #expect(ShortcutAction.allCases.map(\.title) == [
            "Emergency reset", "Enable or disable", "Warmer", "Cooler", "Brighter", "Dimmer", "Toggle deep red",
            "Start next phase",
        ])
    }
}

struct UseCurrentSettingsTests {
    @Test func onScreenNowTextRoundsLikeTheFaders() {
        let a = DisplayAdjustment(kelvin: 2203.6, deepRed: 0.049, brightness: 0.604)
        #expect(onScreenNowText(a) == "On screen now: 2204 K · 60 % · 5 %")
    }

    @Test func sameAtDisplayedPrecisionComparesRoundedValues() {
        let a = DisplayAdjustment(kelvin: 2203.6, deepRed: 0.049, brightness: 0.604)
        var b = a
        b.brightness = 0.596
        #expect(sameAtDisplayedPrecision(a, b))
        b.brightness = 0.594
        #expect(!sameAtDisplayedPrecision(a, b))
        var k = a
        k.kelvin = 2204.4
        #expect(sameAtDisplayedPrecision(a, k))
        k.kelvin = 2204.6
        #expect(!sameAtDisplayedPrecision(a, k))
        var d = a
        d.deepRed = 0.061
        #expect(!sameAtDisplayedPrecision(a, d))
    }
}

struct ScheduleTabTitleTests {
    @Test func marksNowAndPreview() {
        #expect(scheduleTabTitle(.night, now: .night, previewing: nil) == "Night · now")
        #expect(scheduleTabTitle(.day, now: .night, previewing: nil) == "Day")
        #expect(scheduleTabTitle(.day, now: .night, previewing: .day) == "Day · previewing")
    }
}
