import AppKit
import NachtlichtCore
import NachtlichtPlatform
import SwiftUI

struct GeneralSettingsView: View {
    let model: AppModel
    @State private var confirmingReset = false
    @State private var loginStatus: LaunchAtLogin.Status?
    @State private var loginError: String?

    private var floorPercent: Int { Int((model.state.config.safetyFloor * 100).rounded()) }

    private enum ExpiryChoice: Hashable {
        case nextProfile, oneHour, threeHours, never
        case other(Int)

        init(_ expiry: OverrideExpiry) {
            switch expiry {
            case .nextProfileChange: self = .nextProfile
            case .afterMinutes(60): self = .oneHour
            case .afterMinutes(180): self = .threeHours
            case .afterMinutes(let m): self = .other(m)
            case .never: self = .never
            }
        }

        var expiry: OverrideExpiry {
            switch self {
            case .nextProfile: .nextProfileChange
            case .oneHour: .afterMinutes(60)
            case .threeHours: .afterMinutes(180)
            case .never: .never
            case .other(let m): .afterMinutes(m)
            }
        }
    }

    private var expiryChoice: ExpiryChoice { ExpiryChoice(model.state.config.overrideExpiry) }

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                        set: setLaunchAtLogin)
                )
                .disabled(loginStatus == nil || loginStatus == .unavailable)
                .accessibilityLabel("Launch at login")
                if loginStatus == .requiresApproval {
                    Text("Needs approval in System Settings → General → Login Items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if loginStatus == .unavailable {
                    Text("Launch at login is unavailable for this copy of the app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Picker(
                    "Manual changes last",
                    selection: Binding(
                        get: { expiryChoice },
                        set: { model.send(.setOverrideExpiry($0.expiry)) })
                ) {
                    Text("Until the next profile").tag(ExpiryChoice.nextProfile)
                    Text("1 hour").tag(ExpiryChoice.oneHour)
                    Text("3 hours").tag(ExpiryChoice.threeHours)
                    Text("Until I resume").tag(ExpiryChoice.never)
                    if case .other(let m) = expiryChoice {
                        Text("\(m) minutes").tag(ExpiryChoice.other(m))
                    }
                }
                .accessibilityLabel("Manual changes last")
            }

            Section {
                VStack(alignment: .leading) {
                    Text("Safety floor: \(floorPercent) %")
                    Slider(
                        value: Binding(
                            get: { model.state.config.safetyFloor },
                            set: { model.send(.setSafetyFloor($0)) }),
                        in: SafetyFloor.hardMinimum...SafetyFloor.maximum
                    ) { Text("Safety floor") }
                        .labelsHidden()
                        .accessibilityLabel("Safety floor")
                        .accessibilityValue(spokenPercent(model.state.config.safetyFloor))
                    Text("The screen is never dimmed below this effective luminance.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Reset all settings", role: .destructive) { confirmingReset = true }
                    .accessibilityLabel("Reset all settings")
            }
        }
        .formStyle(.grouped)
        .onAppear { loginStatus = LaunchAtLogin.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = LaunchAtLogin.status
        }
        .confirmationDialog("Reset all settings?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { model.resetAllSettings() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            try LaunchAtLogin.setEnabled(on)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = LaunchAtLogin.status
    }
}
