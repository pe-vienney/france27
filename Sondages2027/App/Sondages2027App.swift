import SwiftUI
import WidgetKit

@main
struct Sondages2027App: App {
    @State private var store: PollStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    init() {
        let store = PollStore()
        store.onUpdate = { newSurveys in
            // The widget downloads the feed itself; this just asks it to do so now.
            WidgetCenter.shared.reloadAllTimelines()
            let candidates = store.candidates
            Task { await NewPollNotifier.notify(about: newSurveys, candidates: candidates) }
        }
        _store = State(initialValue: store)
    }

    var body: some Scene {
        let store = store
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(appearance.colorScheme)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await store.refresh() }
            case .background:
                if NewPollNotifier.isEnabled { BackgroundRefresh.schedule() }
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await MainActor.run { BackgroundRefresh.schedule() }
            await store.refresh(force: true)
        }
    }
}
