import Foundation

public enum ShortcutAction: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case emergencyReset, toggleDisable, warmer, cooler, brighter, dimmer, toggleDeepRed
    /// Unbound by default (not in `Shortcuts.defaults`).
    case startNextPhase
}

/// A Carbon virtual key code and Carbon modifier mask. Core is Foundation-only, so the constants are numeric.
public struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public static let cmdKey: UInt32 = 0x100
    public static let shiftKey: UInt32 = 0x200
    public static let optionKey: UInt32 = 0x800
    public static let controlKey: UInt32 = 0x1000

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Modifiers in the order ⌃⌥⇧⌘, then the key glyph. Unknown key codes show as "Key <code>".
    public var displayString: String {
        var s = ""
        if modifiers & Self.controlKey != 0 { s += "⌃" }
        if modifiers & Self.optionKey != 0 { s += "⌥" }
        if modifiers & Self.shiftKey != 0 { s += "⇧" }
        if modifiers & Self.cmdKey != 0 { s += "⌘" }
        if let glyph = Self.glyphs[keyCode] { return s + glyph }
        return s.isEmpty ? "Key \(keyCode)" : "\(s) Key \(keyCode)"
    }

    // ANSI layout virtual key codes (Carbon HIToolbox/Events.h).
    private static let glyphs: [UInt32: String] = [
        0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F", 0x05: "G", 0x04: "H", 0x22: "I",
        0x26: "J", 0x28: "K", 0x25: "L", 0x2E: "M", 0x2D: "N", 0x1F: "O", 0x23: "P", 0x0C: "Q", 0x0F: "R",
        0x01: "S", 0x11: "T", 0x20: "U", 0x09: "V", 0x0D: "W", 0x07: "X", 0x10: "Y", 0x06: "Z",
        0x1D: "0", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9",
        0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑",
    ]
}

public enum Shortcuts {
    public static let warmerStepMired = 25.0
    public static let brightnessStep = 0.05

    private static let ctrlOptCmd = KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey

    public static let defaults: [ShortcutAction: KeyCombo] = [
        .emergencyReset: KeyCombo(keyCode: 0x1D, modifiers: ctrlOptCmd),
        .toggleDisable: KeyCombo(keyCode: 0x23, modifiers: ctrlOptCmd),
        .warmer: KeyCombo(keyCode: 0x7B, modifiers: ctrlOptCmd),
        .cooler: KeyCombo(keyCode: 0x7C, modifiers: ctrlOptCmd),
        .brighter: KeyCombo(keyCode: 0x7E, modifiers: ctrlOptCmd),
        .dimmer: KeyCombo(keyCode: 0x7D, modifiers: ctrlOptCmd),
        .toggleDeepRed: KeyCombo(keyCode: 0x02, modifiers: ctrlOptCmd),
    ]
}
