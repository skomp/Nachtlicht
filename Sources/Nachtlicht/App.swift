import NachtlichtUI
import SwiftUI

@main
struct NachtlichtMain: App {
    @State private var model = AppModel.makeLive()

    var body: some Scene {
        NachtlichtScene(model: model)
    }
}
