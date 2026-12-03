import SwiftUI

@main
struct SondagesWatchApp: App {
    @State private var store = PollStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        let store = store
        WindowGroup {
            WatchHomeView()
                .environment(store)
        }
        .onChange(of: scenePhase) { _, phase in
            // Checks the published feed when the app opens (at most every 10 minutes).
            if phase == .active { Task { await store.refresh() } }
        }
    }
}
