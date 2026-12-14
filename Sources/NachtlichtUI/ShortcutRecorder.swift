import AppKit
import NachtlichtCore
import SwiftUI

extension ShortcutAction {
    var title: String {
        switch self {
        case .emergencyReset: "Emergency reset"
        case .toggleDisable: "Enable or disable"
        case .warmer: "Warmer"
        case .cooler: "Cooler"
        case .brighter: "Brighter"
        case .dimmer: "Dimmer"
        case .toggleDeepRed: "Toggle deep red"
        case .startNextPhase: "Start next phase"
        }
    }
}

/// Why a recorded combo is not saved.
enum ComboError: Error, Equatable {
    /// None of ⌃, ⌥ or ⌘: as a global hotkey it would grab ordinary typing.
    case needsModifier
    /// ⌘ or ⌘⇧ alone: as a global hotkey it would take app shortcuts such as ⌘W or ⌘Q.
    case commandOnly
    /// Another of our actions already uses the combo.
    case conflict(ShortcutAction)

    var message: String {
        switch self {
        case .needsModifier: "Use at least one of ⌃, ⌥ or ⌘"
        case .commandOnly: "Use ⌃ or ⌥ as well — ⌘ alone clashes with app shortcuts"
        case .conflict(let other): "Already used by \(other.title)"
        }
    }
}

/// Accepts `combo` for `action` unless it lacks ⌃, ⌥ and ⌘, has ⌘ without ⌃ or ⌥ (Ruling M3-13), or
/// another action is bound to it.
/// The action's own current binding is accepted.
func validateCombo(
    _ combo: KeyCombo, existing: [ShortcutAction: KeyCombo], for action: ShortcutAction
) -> Result<KeyCombo, ComboError> {
    let strong = KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey
    guard combo.modifiers & strong != 0 else { return .failure(.needsModifier) }
    guard combo.modifiers & (KeyCombo.controlKey | KeyCombo.optionKey) != 0 else { return .failure(.commandOnly) }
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

/// A field that shows a binding and records a new one. Clicking it starts recording; each key press
/// in its own window is handed to `onKey`. A key press in another window (the popover, say) or the
/// window resigning key calls `cancel`. The parent owns which recorder records, so at most one does.
struct ShortcutRecorder: View {
    let action: ShortcutAction
    let combo: KeyCombo?
    let isRecording: Bool
    let start: () -> Void
    let cancel: @MainActor () -> Void
    /// Called for each key-down while recording. The event is always consumed.
    let onKey: @MainActor (_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> Void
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
        .background(WindowReader { monitor.hostWindow = $0 })
        .onAppear { sync() }
        .onChange(of: isRecording) { sync() }
        .onDisappear { monitor.stop() }
    }

    private func sync() {
        if isRecording { monitor.start(onKey: onKey, onCancel: cancel) } else { monitor.stop() }
    }
}

/// Reports the NSWindow that hosts the view.
private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let v = ReaderView()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onWindow = onWindow
        onWindow(view.window)
    }

    final class ReaderView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }
}

/// Owns one local key-down monitor, tied to the recorder's window. Local monitors see events only
/// while Nachtlicht is active.
@MainActor
final class KeyMonitor {
    private var token: Any?
    private var resignToken: (any NSObjectProtocol)?
    weak var hostWindow: NSWindow?

    func start(
        onKey: @escaping @MainActor (UInt16, NSEvent.ModifierFlags) -> Void, onCancel: @escaping @MainActor () -> Void
    ) {
        stop()
        // Without a known window there is nothing to tie recording to: refuse rather than capture keys.
        guard let host = hostWindow else {
            onCancel()
            return
        }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak host] event in
            guard let host, event.window === host else {
                // A key for another window (the popover): stop recording and let the key through.
                MainActor.assumeIsolated { onCancel() }
                return event
            }
            let code = event.keyCode
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            MainActor.assumeIsolated { onKey(code, flags) }
            return nil
        }
        resignToken = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: host, queue: .main
        ) { _ in
            MainActor.assumeIsolated { onCancel() }
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
        if let resignToken { NotificationCenter.default.removeObserver(resignToken) }
        resignToken = nil
    }

    isolated deinit { stop() }
}
