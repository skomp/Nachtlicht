import AppKit
import NachtlichtCore
import SwiftUI

struct PopoverView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.locale) private var locale

    /// What the sliders show: the effective adjustment (the interpolated schedule value while automatic).
    private var manual: DisplayAdjustment { model.displayedAdjustment }

    /// Brightness actually shown on screen, relative to the same colour at full brightness.
    private var effectiveBrightness: Double {
        let floor = model.state.config.safetyFloor
        let full = DisplayAdjustment(kelvin: manual.kelvin, deepRed: manual.deepRed, brightness: 1)
        let reference = luminance(gains(for: full, floor: floor))
        return reference > 0 ? luminance(gains(for: manual, floor: floor)) / reference : manual.brightness
    }

    var body: some View {
        let disabled = model.isDisabledNow
        let clamped = effectiveBrightness > manual.brightness + 0.0005
        VStack(alignment: .leading, spacing: 12) {
            if model.configRecovered {
                HStack(alignment: .top, spacing: 8) {
                    Text(recoveryNoticeText(backupWritten: model.configBackupWritten))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss") { model.dismissRecoveryNotice() }
                        .accessibilityLabel("Dismiss settings notice")
                }
            }
            let status = model.status
            Text(statusLine(for: status, calendar: model.calendar, locale: locale))
                .font(.headline)

            Toggle(
                "Automatic",
                isOn: Binding(
                    get: { model.state.config.automatic }, set: { model.send(.setAutomatic($0)) })
            )
            .accessibilityLabel("Automatic")

            if case .override = status {
                Button("Resume schedule") { model.send(.resumeSchedule) }
                    .accessibilityLabel("Resume schedule")
            }

            let online = model.onlineDisplays
            if online.count > 1 && !model.state.config.syncDisplays {
                let names = pickerNames(online)
                Picker(
                    "Display",
                    selection: Binding(
                        get: { model.state.selectedDisplay ?? online[0].key },
                        set: { model.send(.selectDisplay($0)) })
                ) {
                    ForEach(online, id: \.key) { d in
                        Text(names[d.key] ?? d.name).tag(d.key)
                    }
                }
                .accessibilityLabel("Display to adjust")
            }

            if disabled {
                Text("Changes apply when enabled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading) {
                Text("Temperature ≈ \(Int(manual.kelvin.rounded())) K (nominal)")
                Slider(
                    value: Binding(get: { manual.kelvin }, set: { model.send(.setKelvin($0)) }),
                    in: 500...6500
                ) { Text("Color temperature") }
                    .labelsHidden()
                    .accessibilityLabel("Color temperature")
                    .accessibilityValue("\(spokenKelvin(manual.kelvin)), nominal")
            }

            VStack(alignment: .leading) {
                Text(
                    clamped
                        ? "Brightness \(percent(manual.brightness)) (floor-limited: \(percent(effectiveBrightness)))"
                        : "Brightness \(percent(manual.brightness))")
                Slider(
                    value: Binding(get: { manual.brightness }, set: { model.send(.setBrightness($0)) }),
                    in: 0...1
                ) { Text("Brightness") }
                    .labelsHidden()
                    .accessibilityLabel("Brightness")
                    .accessibilityValue(spokenBrightness(manual.brightness, effective: effectiveBrightness))
            }

            VStack(alignment: .leading) {
                Text("Deep red \(percent(manual.deepRed))")
                Slider(
                    value: Binding(get: { manual.deepRed }, set: { model.send(.setDeepRed($0)) }),
                    in: 0...1
                ) { Text("Deep red") }
                    .labelsHidden()
                    .accessibilityLabel("Deep red")
                    .accessibilityValue(spokenPercent(manual.deepRed))
            }

            if model.hotKeyAttempted && !model.hotKeyRegistered {
                Text("Emergency shortcut unavailable")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            if disabled {
                Button("Enable") { model.send(.enable) }
                    .accessibilityLabel("Enable Nachtlicht")
            } else {
                Menu("Disable") {
                    Button("15 minutes") { model.send(.disable(.minutes(15))) }
                    Button("1 hour") { model.send(.disable(.minutes(60))) }
                    Button("Until tomorrow") { model.send(.disable(.untilTomorrow)) }
                    Button("Indefinitely") { model.send(.disable(.indefinitely)) }
                }
                .accessibilityLabel("Disable Nachtlicht")
            }

            Button("Settings…") {
                openSettings()
                NSApp.activate()
            }
            .accessibilityLabel("Open settings")
            Button("Quit Nachtlicht") { NSApplication.shared.terminate(nil) }
                .accessibilityLabel("Quit Nachtlicht")
        }
        .padding(14)
        .frame(width: 280)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}

/// The text of the settings-recovery notice; it promises a backup only when one was written.
func recoveryNoticeText(backupWritten: Bool) -> String {
    let base = "Your settings could not be read, so Nachtlicht started with defaults."
    return backupWritten
        ? base + " The old file was kept as config.json.corrupt."
        : base + " The old file could not be kept."
}
