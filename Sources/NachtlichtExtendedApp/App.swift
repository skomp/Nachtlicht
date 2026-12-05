import NachtlichtExtended
import NachtlichtUI
import SwiftUI

@main
struct NachtlichtExtendedMain: App {
    @State private var model = AppModel.makeLive()

    var body: some Scene {
        NachtlichtScene(model: model)
    }
}
