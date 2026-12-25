import SwiftUI

@main
struct MoleUIApp: App {
    @StateObject private var bridge = MoleBridge()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bridge)
        }
        .defaultSize(width: 1320, height: 860)
        .windowStyle(.hiddenTitleBar)
    }
}
