import NachtlichtCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            ScheduleSettingsView(model: model)
                .tabItem { Label("Schedule", systemImage: "clock") }
            LocationSettingsView(model: model)
                .tabItem { Label("Location", systemImage: "location") }
            DisplaysSettingsView(model: model)
                .tabItem { Label("Displays", systemImage: "display.2") }
            ExceptionsSettingsView(model: model)
                .tabItem { Label("Exceptions", systemImage: "pause.rectangle") }
            ShortcutsSettingsView(model: model)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            GeneralSettingsView(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 480, height: 560)
    }
}
