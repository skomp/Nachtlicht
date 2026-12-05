import NachtlichtCore
import SwiftUI

public struct NachtlichtScene: Scene {
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
        } label: {
            let disabled = model.state.isDisabled(at: .now)
            Image(systemName: disabled ? "moon.zzz" : "moon.stars")
                .accessibilityLabel("Nachtlicht")
                .accessibilityValue(disabled ? "Disabled" : "Active")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}
