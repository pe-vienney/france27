import SwiftUI
import WidgetKit

@main
struct Sondages2027WidgetBundle: WidgetBundle {
    var body: some Widget {
        StandingsWidget()
    }
}

/// Top of the first-round polling average, on the Home Screen (all sizes) and the Lock Screen.
struct StandingsWidget: Widget {
    let kind = "StandingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StandingsProvider()) { entry in
            StandingsWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Moyenne des sondages")
        .description("Les candidats en tête de la moyenne des sondages du 1er tour.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
            .accessoryInline, .accessoryCircular, .accessoryRectangular,
        ])
    }
}

struct StandingsEntry: TimelineEntry {
    let date: Date
    /// Date the average is computed for (end of the latest poll's fieldwork).
    let asOf: Date
    let standings: [Standing]
    let isSample: Bool

    static let empty = StandingsEntry(date: .now, asOf: .now, standings: [], isSample: false)

    init(date: Date, asOf: Date, standings: [Standing], isSample: Bool) {
        self.date = date
        self.asOf = asOf
        self.standings = standings
        self.isSample = isSample
    }

    init(dataset: PollDataset) {
        self.init(
            date: .now,
            asOf: dataset.latestFieldworkEnd ?? .now,
            standings: dataset.currentStandings(),
            isSample: dataset.isSample
        )
    }

    /// Best data available without the network (last download or bundled file).
    static func load() -> StandingsEntry? {
        PollFeed.loadLocal().map(StandingsEntry.init(dataset:))
    }
}

struct StandingsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StandingsEntry {
        .load() ?? .empty
    }

    func getSnapshot(in context: Context, completion: @escaping (StandingsEntry) -> Void) {
        completion(.load() ?? .empty)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StandingsEntry>) -> Void) {
        // Download the published feed (refreshed every 3 hours from Wikipedia); if that fails, use
        // the last download or the bundled data. The app also asks for a reload when it sees new polls.
        let reply = SendableBox(completion)
        Task {
            let local = PollFeed.loadLocal()
            let remote = try? await PollFeed.fetchRemote(timeout: 15)
            let best: PollDataset? = switch (remote, local) {
            case let (remote?, local?): local.isNewer(than: remote) ? local : remote
            case let (remote?, nil): remote
            case let (nil, local): local
            }
            let entry = best.map(StandingsEntry.init(dataset:)) ?? .empty
            reply.value(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3 * 60 * 60))))
        }
    }
}

/// WidgetKit's completion handlers aren't `Sendable`, but calling them from a task is fine.
private struct SendableBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// Reads the widget family from the environment and hands it to the layout.
struct StandingsWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StandingsEntry

    var body: some View {
        StandingsWidgetView(entry: entry, family: family)
    }
}

#Preview("Petit", as: .systemSmall) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Moyen", as: .systemMedium) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Grand", as: .systemLarge) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Très grand", as: .systemExtraLarge) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Écran verrouillé — rectangle", as: .accessoryRectangular) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Écran verrouillé — cercle", as: .accessoryCircular) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}

#Preview("Écran verrouillé — ligne", as: .accessoryInline) {
    StandingsWidget()
} timeline: {
    StandingsEntry.load() ?? .empty
}
