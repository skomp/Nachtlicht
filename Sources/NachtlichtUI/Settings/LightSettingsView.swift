import Foundation
import NachtlichtCore
import SwiftUI

/// The tab is shown only when the build has at least one provider.
func lightTabVisible(hasAmbient: Bool, hasBacklight: Bool) -> Bool { hasAmbient || hasBacklight }

/// "Now: 9 lux → 62 %"; the lux is a dash when there is no (finite) reading. Lux is clamped to
/// 0...100 000 so a huge sensor value cannot trap the Int conversion.
func lightReadout(lux: Double?, factor: Double) -> String {
    let luxText = lux.flatMap { $0.isFinite ? $0 : nil }.map { "\(Int(min(max($0, 0), 100_000).rounded())) lux" } ?? "—"
    return "Now: \(luxText) → \(Int((factor * 100).rounded())) %"
}

private let sensitivityMinLux = 50.0
private let sensitivityMaxLux = 1000.0

/// Sensitivity slider position (0...1) for a `brightLux`, on a logarithmic scale over 50...1000.
func sensitivitySliderValue(brightLux: Double) -> Double {
    let lux = min(max(brightLux, sensitivityMinLux), sensitivityMaxLux)
    return log(lux / sensitivityMinLux) / log(sensitivityMaxLux / sensitivityMinLux)
}

/// The inverse of `sensitivitySliderValue(brightLux:)`.
func brightLux(sliderValue: Double) -> Double {
    let v = min(max(sliderValue, 0), 1)
    return sensitivityMinLux * pow(sensitivityMaxLux / sensitivityMinLux, v)
}

struct LightSettingsView: View {
    let model: AppModel

    var body: some View {
        let ambient = model.state.config.ambient
        let flicker = model.state.config.flicker
        Form {
            if model.hasAmbient {
                Section("Room light") {
                    Toggle(
                        "Adapt brightness to room light",
                        isOn: Binding(
                            get: { ambient.enabled }, set: { model.send(.setAmbientEnabled($0)) })
                    )
                    .accessibilityLabel("Adapt brightness to room light")

                    VStack(alignment: .leading) {
                        Text("Dark room: \(percent(ambient.darkFactor))")
                        Slider(
                            value: Binding(
                                get: { ambient.darkFactor },
                                set: { model.send(.setAmbientLimits(dark: $0, bright: ambient.brightFactor)) }),
                            in: 0.2...1
                        ) { Text("Dark room") }
                            .labelsHidden()
                            .accessibilityLabel("Dark room")
                            .accessibilityValue("\(Int((ambient.darkFactor * 100).rounded())) percent")
                    }

                    VStack(alignment: .leading) {
                        Text("Bright room: \(percent(ambient.brightFactor))")
                        Slider(
                            value: Binding(
                                get: { ambient.brightFactor },
                                set: { model.send(.setAmbientLimits(dark: ambient.darkFactor, bright: $0)) }),
                            in: ambient.darkFactor...1
                        ) { Text("Bright room") }
                            .labelsHidden()
                            .accessibilityLabel("Bright room")
                            .accessibilityValue("\(Int((ambient.brightFactor * 100).rounded())) percent")
                    }

                    VStack(alignment: .leading) {
                        Text("Sensitivity: full brightness at \(Int(ambient.brightLux.rounded())) lux")
                        Slider(
                            value: Binding(
                                get: { sensitivitySliderValue(brightLux: ambient.brightLux) },
                                set: { model.send(.setAmbientSensitivity(brightLux: brightLux(sliderValue: $0))) }),
                            in: 0...1
                        ) { Text("Sensitivity") }
                            .labelsHidden()
                            .accessibilityLabel("Sensitivity")
                            .accessibilityValue("Full brightness at \(Int(ambient.brightLux.rounded())) lux")
                    }

                    if ambient.enabled {
                        Text(lightReadout(lux: model.lastLux, factor: model.state.ambientFactor))
                            .monospacedDigit()
                            .accessibilityLabel(lightReadout(lux: model.lastLux, factor: model.state.ambientFactor))
                    }

                    Text(
                        "Nachtlicht scales the brightness of the current profile by this amount. The ambient light sensor is read every 1.5 seconds while this is on."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            if model.hasBacklight {
                Section("Flicker reduction") {
                    Toggle(
                        "Keep the backlight at a fixed level",
                        isOn: Binding(
                            get: { flicker.enabled }, set: { model.send(.setFlickerEnabled($0)) })
                    )
                    .accessibilityLabel("Keep the backlight at a fixed level")

                    VStack(alignment: .leading) {
                        Text("Backlight level: \(percent(flicker.backlightLevel))")
                        Slider(
                            value: Binding(
                                get: { flicker.backlightLevel },
                                set: { model.send(.setFlickerLevel($0)) }),
                            in: FlickerSettings.levelRange
                        ) { Text("Backlight level") }
                            .labelsHidden()
                            .accessibilityLabel("Backlight level")
                            .accessibilityValue("\(Int((flicker.backlightLevel * 100).rounded())) percent")
                    }

                    Text(
                        "Nachtlicht holds the built-in display's backlight at this level and dims through the colour tables instead, so the screen should look as bright as before. Choose a level at or above your usual brightness; below it, the screen gets dimmer. The brightness keys move the fixed level. Whether this display flickers at low brightness has not been measured, so this mode makes no promise."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}
