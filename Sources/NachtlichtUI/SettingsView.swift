import NachtlichtCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            ScheduleSettingsView(model: model)
                .tabItem { Label("Schedule", systemImage: "clock") }
            LocationSettingsView(model: model)
                .tabItem { Label("Location", systemImage: "location") }
            DisplaysSettingsView(model: model)
                .tabItem { Label("Displays", systemImage: "display.2") }
            if lightTabVisible(hasAmbient: model.hasAmbient, hasBacklight: model.hasBacklight) {
                LightSettingsView(model: model)
                    .tabItem { Label("Ambient & Backlight", systemImage: "sun.max") }
            }
            ExceptionsSettingsView(model: model)
                .tabItem { Label("Exceptions", systemImage: "pause.rectangle") }
            ShortcutsSettingsView(model: model)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        // Wide enough for all seven tabs of the Extended build; at 480 pt the last tab went into
        // an overflow menu that does not respond on macOS 27.
        .frame(width: 620, height: 560)
        // A preview must never outlive the window that started it.
        .onDisappear { model.endPreview() }
        // The MagSafe switches appear only while the helper answers.
        .onAppear { model.refreshMagSafeLEDAvailability() }
    }
}
