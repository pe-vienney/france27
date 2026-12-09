import SwiftUI
import UserNotifications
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
            // Awaited, not fired off in a Task: in a background refresh the app is suspended as
            // soon as the refresh returns, which dropped the notification before it was posted.
            await NewPollNotifier.notify(about: newSurveys, candidates: store.candidates)
        }
        // Without a delegate, iOS silently drops notifications posted while the app is open,
        // which is exactly when most new polls are found (the app checks as it opens).
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        _store = State(initialValue: store)
    }

    var body: some Scene {
        let store = store
        WindowGroup {
            RootView()
                .environment(store)
                .environment(\.locale, .app)  // French dates and numbers in charts and pickers too
                // No accent color: buttons, links and highlights use the text color, so the
                // candidates' colors are the only color on screen.
                .tint(.primary)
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

/// Shows new-poll notifications as banners even while the app is open.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
