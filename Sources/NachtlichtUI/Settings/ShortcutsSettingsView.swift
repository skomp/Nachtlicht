import AppKit
import NachtlichtCore
import SwiftUI

struct ShortcutsSettingsView: View {
    let model: AppModel
    /// The action whose recorder is recording, if any. At most one records at a time.
    @State private var recording: ShortcutAction?
    /// The last rejected combo's reason, shown under its row until the next recording or commit.
    @State private var rejection: (action: ShortcutAction, error: ComboError)?

    private var shortcuts: [ShortcutAction: KeyCombo] { model.state.config.shortcuts }

    var body: some View {
        Form {
            Section {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    row(action)
                }
            } footer: {
                Text("Click a shortcut (or focus it and press Space), then press the new keys. Esc cancels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // A recreated view starts with `recording == nil`; release a suspension a lost view left behind.
        .onAppear { model.endShortcutRecording() }
        // Hotkeys are suspended while recording; never leave them so.
        .onDisappear { setRecording(nil) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            setRecording(nil)
        }
    }

    @ViewBuilder
    private func row(_ action: ShortcutAction) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(action.title)
                Spacer()
                ShortcutRecorder(
                    action: action, combo: shortcuts[action], isRecording: recording == action,
                    start: { setRecording(recording == action ? nil : action) },
                    cancel: { if recording == action { cancelRecording() } },
                    onKey: { code, flags in handleKey(code, flags, for: action) })
                clearButton(action)
            }
            if let rejection, rejection.action == action {
                Text(rejection.error.message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if model.shortcutConflicts.contains(action) {
                Text("Unavailable — used by the emergency reset")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if model.shortcutFailures.contains(action) {
                Text("Unavailable — another app uses this shortcut")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if action == .emergencyReset && model.emergencyFellBack {
                Text("Your shortcut is unavailable; using ⌃⌥⌘0")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func clearButton(_ action: ShortcutAction) -> some View {
        let button = Button("Clear") {
            if recording == action { setRecording(nil) }
            rejection = nil
            model.send(.setShortcut(action, nil))
        }
        .disabled(action == .emergencyReset || shortcuts[action] == nil)
        .accessibilityLabel("Clear \(action.title) shortcut")
        if action == .emergencyReset {
            button.help("The emergency reset always has a shortcut")
        } else {
            button
        }
    }

    private func cancelRecording() {
        rejection = nil
        setRecording(nil)
    }

    /// Starts or stops recording. Our hotkeys (all but the emergency reset) are suspended while a
    /// recorder records, so that a combo already bound to another action reaches the recorder.
    private func setRecording(_ action: ShortcutAction?) {
        if action != nil { rejection = nil }
        recording = action
        if action == nil {
            model.endShortcutRecording()
        } else {
            model.beginShortcutRecording()
        }
    }

    private func handleKey(_ code: UInt16, _ flags: NSEvent.ModifierFlags, for action: ShortcutAction) {
        guard recording == action else { return }
        switch recorderOutcome(keyCode: code, flags: flags, existing: shortcuts, for: action) {
        case .cancel:
            cancelRecording()
        case .commit(let combo):
            setRecording(nil)  // restores the hotkeys; the new binding re-registers them
            rejection = nil
            model.send(.setShortcut(action, combo))
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: "\(action.title) shortcut is \(combo.displayString)"])
        case .reject(let error):
            rejection = (action, error)  // keep recording; the next press may be valid
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: error.message])
        }
    }
}
