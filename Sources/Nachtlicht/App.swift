import NachtlichtUI
import SwiftUI

@main
struct NachtlichtMain: App {
    @State private var model = AppModel.live

    var body: some Scene {
        NachtlichtScene(model: model)
    }
}
