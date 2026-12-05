import NachtlichtCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var confirmingReset = false

    private var floorPercent: Int { Int((model.state.config.safetyFloor * 100).rounded()) }

    var body: some View {
        TabView {
            Form {
                VStack(alignment: .leading) {
                    Text("Safety floor: \(floorPercent) %")
                    Slider(
                        value: Binding(
                            get: { model.state.config.safetyFloor },
                            set: { model.send(.setSafetyFloor($0)) }),
                        in: SafetyFloor.hardMinimum...SafetyFloor.maximum
                    ) { Text("Safety floor") }
                        .accessibilityLabel("Safety floor")
                        .accessibilityValue("\(floorPercent) percent")
                    Text("The screen is never dimmed below this effective luminance.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Reset all settings", role: .destructive) { confirmingReset = true }
                    .accessibilityLabel("Reset all settings")
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 420, height: 220)
        .confirmationDialog("Reset all settings?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { model.resetAllSettings() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
