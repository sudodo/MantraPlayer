import SwiftUI

@main
struct MantraPlayerApp: App {
    @StateObject private var viewModel = MantraPlayerViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
    }
}
