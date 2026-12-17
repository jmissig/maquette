import SwiftUI

@main struct MyApp: App {
    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    init() { ReviewFrame.runIfRequested() }
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
