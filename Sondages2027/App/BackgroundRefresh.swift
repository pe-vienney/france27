import BackgroundTasks
import Foundation

/// Lets iOS wake the app every few hours to check for new polls (and notify, if enabled).
/// iOS decides the actual timing based on how the app is used; `earliestBeginDate` is a floor.
enum BackgroundRefresh {
    /// Must match `BGTaskSchedulerPermittedIdentifiers` in `Sondages2027/Info.plist`.
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "france27") + ".refresh" }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = .now.addingTimeInterval(3 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
