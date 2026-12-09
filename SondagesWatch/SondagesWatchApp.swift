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
                .environment(\.locale, .app)
                .tint(.primary)  // no accent color, as on the iPhone
        }
        .onChange(of: scenePhase) { _, phase in
            // Checks the published feed when the app opens (at most every 10 minutes).
            if phase == .active { Task { await store.refresh() } }
        }
    }
}
