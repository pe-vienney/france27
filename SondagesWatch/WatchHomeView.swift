import SwiftUI

/// Watch home: the polling-average ranking, then the latest polls.
struct WatchHomeView: View {
    @Environment(PollStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(store.standings.prefix(10).enumerated()), id: \.element.id) { index, standing in
                        NavigationLink(value: standing.candidate) {
                            WatchStandingRow(rank: index + 1, standing: standing)
                        }
                    }
                } header: {
                    Text("Moyenne au \(store.asOfDate.shortDayMonthText)")
                }

                Section("Derniers sondages") {
                    ForEach(store.polls.prefix(6)) { poll in
                        NavigationLink(value: poll) {
                            WatchPollRow(poll: poll)
                        }
                    }
                }

                Section {
                    Text("Moyenne pondérée des sondages des 28 derniers jours. Source : Wikipédia (CC BY-SA).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("France 27")
            .navigationDestination(for: Candidate.self) { WatchCandidateView(candidate: $0) }
            .navigationDestination(for: Poll.self) { WatchPollView(poll: $0) }
        }
    }
}

struct WatchStandingRow: View {
    let rank: Int
    let standing: Standing

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(standing.candidate.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(standing.candidate.shortName)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                WatchChangeText(change: standing.change)
            }
            Spacer(minLength: 4)
            Text(standing.average.percentText)
                .font(.body.monospacedDigit().weight(.semibold))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(rank). \(standing.candidate.name), \(standing.average.percentText)")
    }
}

struct WatchPollRow: View {
    @Environment(PollStore.self) private var store
    let poll: Poll

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(poll.pollster).font(.headline)
                Spacer()
                Text(poll.fieldworkEnd.shortDayMonthText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(topLine)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var topLine: String {
        poll.sortedResults.prefix(3).map { entry in
            let name = store.candidate(withID: entry.candidateID)?.shortName ?? entry.candidateID
            return "\(name) \(entry.value.formatted(.number.precision(.fractionLength(0...1))))"
        }
        .joined(separator: " · ")
    }
}

/// "+1,2 pt" in green, "−0,5 pt" in red.
struct WatchChangeText: View {
    let change: Double?

    var body: some View {
        if let change {
            let rounded = (change * 10).rounded() / 10
            Text(rounded == 0 ? "stable" : rounded.signedPointsText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(rounded > 0 ? .green : rounded < 0 ? .red : .secondary)
        }
    }
}

#Preview {
    WatchHomeView()
        .environment(PollStore())
}
