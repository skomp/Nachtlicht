import NachtlichtExtended
import NachtlichtUI
import SwiftUI

@main
struct NachtlichtExtendedMain: App {
    @State private var model = AppModel.live

    var body: some Scene {
        NachtlichtScene(model: model)
    }
}
