import NachtlichtExtended
import NachtlichtUI
import SwiftUI

@main
struct NachtlichtExtendedMain: App {
    /// The process's only model, and with it the only `DisplayServicesBacklight`: that provider's
    /// notification relay is process-global. `AppModel.live` (the standard app's model) is never touched here.
    /// The MagSafe LED helper's client; unavailable (no MagSafe UI) unless the pkg installed the helper.
    @MainActor static let model = AppModel.makeLive(
        ambient: HIDAmbientLightSource(), backlight: hasBuiltInPanel() ? DisplayServicesBacklight() : nil,
        magSafeLED: XPCMagSafeLED())

    @State private var model = NachtlichtExtendedMain.model

    var body: some Scene {
        NachtlichtScene(model: model)
    }
}
