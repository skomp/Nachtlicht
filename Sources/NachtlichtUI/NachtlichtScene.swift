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
            Image(systemName: model.state.isDisabled(at: .now) ? "moon.zzz" : "moon.stars")
                .accessibilityLabel("Nachtlicht")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}
