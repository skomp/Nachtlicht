import AppKit
import NachtlichtCore
import SwiftUI

struct PopoverView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    private var manual: DisplayAdjustment { model.state.config.manual }

    /// Brightness actually shown on screen, relative to the same colour at full brightness.
    private var effectiveBrightness: Double {
        let floor = model.state.config.safetyFloor
        let full = DisplayAdjustment(kelvin: manual.kelvin, deepRed: manual.deepRed, brightness: 1)
        let reference = luminance(gains(for: full, floor: floor))
        return reference > 0 ? luminance(gains(for: manual, floor: floor)) / reference : manual.brightness
    }

    var body: some View {
        let disabled = model.state.isDisabled(at: .now)
        let clamped = effectiveBrightness > manual.brightness + 0.0005
        VStack(alignment: .leading, spacing: 12) {
            Text(status(disabled: disabled))
                .font(.headline)

            if disabled {
                Text("Changes apply when enabled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading) {
                Text("≈ \(Int(manual.kelvin.rounded())) K (nominal)")
                Slider(
                    value: Binding(get: { manual.kelvin }, set: { model.send(.setKelvin($0)) }),
                    in: 500...6500
                ) { Text("Color temperature") }
                    .accessibilityLabel("Color temperature")
                    .accessibilityValue("\(Int(manual.kelvin.rounded())) Kelvin, nominal")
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
                    .accessibilityLabel("Brightness")
                    .accessibilityValue(
                        clamped
                            ? "\(percent(manual.brightness)), floor-limited \(percent(effectiveBrightness))"
                            : percent(manual.brightness))
            }

            Toggle(
                "Deep red",
                isOn: Binding(get: { manual.deepRed > 0.5 }, set: { model.send(.setDeepRed($0)) })
            )
            .accessibilityLabel("Deep red")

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

    private func status(disabled: Bool) -> String {
        guard disabled else { return "Manual" }
        if let until = model.state.config.disabledUntil, !model.state.config.disabledIndefinitely {
            return "Disabled until " + until.formatted(date: .omitted, time: .shortened)
        }
        return "Disabled"
    }
}
