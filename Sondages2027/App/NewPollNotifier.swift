import Foundation
import UserNotifications

/// Local notifications when a refresh brings new polls. Off until the user turns them on
/// (bell button on the home page).
@MainActor
enum NewPollNotifier {
    /// `@AppStorage` key for the user's choice.
    static let enabledKey = "notifyNewPolls"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Asks for permission. Returns whether notifications are allowed.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func notify(about newSurveys: [Poll], candidates: [Candidate]) async {
        guard isEnabled, !newSurveys.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let text = content(for: newSurveys, candidates: candidates)
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.threadIdentifier = "new-polls"
        let identifier = "new-polls-" + newSurveys.map(\.groupID).joined(separator: ",")
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    /// "Nouveau sondage Ifop" / "Le Pen 34 % · Mélenchon 17 % · Lisnard 15 %".
    nonisolated static func content(for newSurveys: [Poll], candidates: [Candidate]) -> (title: String, body: String) {
        let names = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0.shortName) })
        func topThree(_ poll: Poll) -> String {
            poll.sortedResults.prefix(3)
                .map { "\(names[$0.candidateID] ?? $0.candidateID) \($0.value.roundedPercentText)" }
                .joined(separator: " · ")
        }
        if newSurveys.count == 1, let poll = newSurveys.first {
            return ("Nouveau sondage \(poll.pollster)", topThree(poll))
        }
        let lines = newSurveys.prefix(3).map { "\($0.pollster) : \(topThree($0))" }
        return ("\(newSurveys.count) nouveaux sondages", lines.joined(separator: "\n"))
    }
}
