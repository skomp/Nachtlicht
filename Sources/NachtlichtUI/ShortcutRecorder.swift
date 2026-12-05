import AppKit
import NachtlichtCore
import SwiftUI

extension ShortcutAction {
    var title: String {
        switch self {
        case .emergencyReset: "Emergency reset"
        case .toggleDisable: "Disable or enable"
        case .warmer: "Warmer"
        case .cooler: "Cooler"
        case .brighter: "Brighter"
        case .dimmer: "Dimmer"
        case .toggleDeepRed: "Deep red on or off"
        }
    }
}

/// Why a recorded combo is not saved.
enum ComboError: Error, Equatable {
    /// None of ⌃, ⌥ or ⌘: as a global hotkey it would grab ordinary typing.
    case needsModifier
    /// Another of our actions already uses the combo.
    case conflict(ShortcutAction)

    var message: String {
        switch self {
        case .needsModifier: "Use at least one of ⌃, ⌥ or ⌘"
        case .conflict(let other): "Already used by \(other.title)"
        }
    }
}

/// Accepts `combo` for `action` unless it lacks ⌃, ⌥ and ⌘ or another action is bound to it.
/// The action's own current binding is accepted.
func validateCombo(
    _ combo: KeyCombo, existing: [ShortcutAction: KeyCombo], for action: ShortcutAction
) -> Result<KeyCombo, ComboError> {
    let strong = KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey
    guard combo.modifiers & strong != 0 else { return .failure(.needsModifier) }
    // allCases order, so that the named action is deterministic.
    if let other = ShortcutAction.allCases.first(where: { $0 != action && existing[$0] == combo }) {
        return .failure(.conflict(other))
    }
    return .success(combo)
}

/// The Carbon modifier mask for AppKit modifier flags. Caps Lock, Fn and the numeric pad flag are dropped.
func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    var m: UInt32 = 0
    if flags.contains(.control) { m |= KeyCombo.controlKey }
    if flags.contains(.option) { m |= KeyCombo.optionKey }
    if flags.contains(.shift) { m |= KeyCombo.shiftKey }
    if flags.contains(.command) { m |= KeyCombo.cmdKey }
    return m
}

enum RecorderOutcome: Equatable {
    case cancel
    case commit(KeyCombo)
    case reject(ComboError)
}

/// What one key-down does while recording. Esc (with any modifiers) cancels.
func recorderOutcome(
    keyCode: UInt16, flags: NSEvent.ModifierFlags, existing: [ShortcutAction: KeyCombo], for action: ShortcutAction
) -> RecorderOutcome {
    if keyCode == 53 { return .cancel }  // kVK_Escape
    let combo = KeyCombo(keyCode: UInt32(keyCode), modifiers: carbonModifiers(flags))
    switch validateCombo(combo, existing: existing, for: action) {
    case .success(let c): return .commit(c)
    case .failure(let e): return .reject(e)
    }
}

/// A field that shows a binding and records a new one. Clicking it starts recording; the next key
/// press with ⌃, ⌥ or ⌘ is handed to `onKey`, Esc cancels. The parent owns which recorder records,
/// so at most one does.
struct ShortcutRecorder: View {
    let action: ShortcutAction
    let combo: KeyCombo?
    let isRecording: Bool
    let start: () -> Void
    /// Called for each key-down while recording. The event is always consumed.
    let onKey: (_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> Void
    @State private var monitor = KeyMonitor()

    private var shown: String { combo?.displayString ?? "None" }

    var body: some View {
        Button(action: start) {
            Text(isRecording ? "Type shortcut…" : shown)
                .frame(minWidth: 110)
                .monospacedDigit()
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .accentColor : nil)
        .accessibilityLabel("\(action.title) shortcut")
        .accessibilityValue(isRecording ? "Recording; press the new shortcut, or Escape to cancel" : shown)
        .accessibilityHint("Records a new shortcut")
        .onAppear { sync() }
        .onChange(of: isRecording) { sync() }
        .onDisappear { monitor.stop() }
    }

    private func sync() {
        if isRecording { monitor.start(onKey) } else { monitor.stop() }
    }
}

/// Owns one local key-down monitor. Local monitors see events only while Nachtlicht is active.
@MainActor
final class KeyMonitor {
    private var token: Any?

    func start(_ handler: @escaping (UInt16, NSEvent.ModifierFlags) -> Void) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = event.keyCode
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            MainActor.assumeIsolated { handler(code, flags) }
            return nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }

    isolated deinit { stop() }
}
