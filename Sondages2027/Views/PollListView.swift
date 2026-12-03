import SwiftUI

struct PollListView: View {
    @Environment(PollStore.self) private var store
    @State private var searchText = ""

    var body: some View {
        List {
            ForEach(groupedByMonth, id: \.month) { group in
                Section(group.month.formatted(.dateTime.month(.wide).year())) {
                    ForEach(group.polls) { poll in
                        NavigationLink(value: poll) {
                            PollRow(poll: poll)
                        }
                    }
                }
            }
        }
        .overlay {
            if filteredPolls.isEmpty, !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .searchable(text: $searchText, prompt: "Institut ou commanditaire")
        .navigationTitle("Sondages")
    }

    private var filteredPolls: [Poll] {
        guard !searchText.isEmpty else { return store.polls }
        return store.polls.filter {
            $0.pollster.localizedStandardContains(searchText)
                || ($0.sponsor?.localizedStandardContains(searchText) ?? false)
        }
    }

    private var groupedByMonth: [(month: Date, polls: [Poll])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filteredPolls) {
            calendar.dateInterval(of: .month, for: $0.fieldworkEnd)?.start ?? $0.fieldworkEnd
        }
        return groups
            .map { (month: $0.key, polls: $0.value) }
            .sorted { $0.month > $1.month }
    }
}

struct PollRow: View {
    @Environment(PollStore.self) private var store
    let poll: Poll

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(poll.pollster).font(.headline)
                Spacer()
                Text(poll.fieldworkEnd.shortDayMonthText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(topLine)
                .font(.caption.monospacedDigit())
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let sponsor = poll.sponsor { parts.append("pour \(sponsor)") }
        parts.append("\(poll.sampleSize.formatted()) personnes")
        let scenarioCount = store.scenarios(of: poll).count
        if scenarioCount > 1 { parts.append("\(scenarioCount) hypothèses") }
        return parts.joined(separator: " · ")
    }

    private var topLine: String {
        poll.sortedResults.prefix(4).map { entry in
            let name = store.candidate(withID: entry.candidateID)?.shortName ?? entry.candidateID
            return "\(name) \(entry.value.formatted(.number.precision(.fractionLength(0...1))))"
        }
        .joined(separator: " · ")
    }
}

struct PollDetailView: View {
    @Environment(PollStore.self) private var store
    let poll: Poll
    @State private var selectedScenarioID: Poll.ID?

    private var scenarios: [Poll] { store.scenarios(of: poll) }
    private var shown: Poll { scenarios.first { $0.id == selectedScenarioID } ?? poll }

    var body: some View {
        List {
            if scenarios.count > 1 {
                Section {
                    Picker("Hypothèse", selection: $selectedScenarioID) {
                        ForEach(scenarios) { scenario in
                            Text(scenario.scenario ?? "Hypothèse").tag(Optional(scenario.id))
                        }
                    }
                } footer: {
                    Text(shown.countsTowardAverage
                         ? "Cette hypothèse (la plus large) est celle retenue dans la moyenne."
                         : "Le sondeur a testé \(scenarios.count) configurations de candidats. Seule la plus large compte dans la moyenne.")
                }
            }

            Section("Résultats — 1er tour") {
                // A grid rather than a Swift Charts bar chart: names, bars and values stay aligned
                // in their own columns whatever the name length or screen width.
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    ForEach(rows, id: \.candidate.id) { row in
                        GridRow {
                            Text(row.candidate.shortName)
                                .font(.subheadline)
                                .lineLimit(1)
                            ResultBar(fraction: row.value / maxValue, color: row.candidate.color)
                            Text(row.value.percentText)
                                .font(.subheadline.monospacedDigit().weight(.medium))
                                .gridColumnAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Méthodologie") {
                LabeledContent("Institut", value: poll.pollster)
                if let sponsor = poll.sponsor {
                    LabeledContent("Commanditaire", value: sponsor)
                }
                LabeledContent("Terrain", value: (poll.fieldworkStart..<poll.fieldworkEnd).formatted(.interval.day().month().year()))
                LabeledContent("Échantillon", value: "\(poll.sampleSize.formatted()) personnes")
                LabeledContent("Marge d'erreur (≈)", value: "± \(poll.marginOfError.formatted(.number.precision(.fractionLength(1)))) pt")
                if let scenario = shown.scenario {
                    LabeledContent("Hypothèse", value: scenario)
                }
                if let url = poll.trustedSourceURL {
                    Link(destination: url) {
                        Label("Notice officielle", systemImage: "doc.text")
                    }
                }
            }
        }
        .navigationTitle(poll.pollster)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { selectedScenarioID = selectedScenarioID ?? poll.id }
    }

    private var maxValue: Double { max(rows.first?.value ?? 1, 1) }

    private var rows: [(candidate: Candidate, value: Double)] {
        shown.sortedResults.compactMap { entry in
            store.candidate(withID: entry.candidateID).map { ($0, entry.value) }
        }
    }
}

/// Horizontal bar filling `fraction` of the available width.
private struct ResultBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(color)
                        .frame(width: fraction > 0 ? max(6, proxy.size.width * min(fraction, 1)) : 0)
                }
            }
            .frame(height: 10)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    NavigationStack {
        PollListView()
    }
    .environment(PollStore())
}
