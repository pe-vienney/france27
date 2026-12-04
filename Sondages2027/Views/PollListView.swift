import SwiftUI

struct PollListView: View {
    @Environment(PollStore.self) private var store
    @State private var searchText = ""

    var body: some View {
        CardPage(title: "Sondages") {
            ForEach(groupedByMonth, id: \.month) { group in
                Card(title: group.month.formatted(.dateTime.month(.wide).year()).localizedCapitalized) {
                    LinkedTimeline(
                        items: group.polls,
                        highlightsFirst: group.month == groupedByMonth.first?.month && searchText.isEmpty,
                        date: { $0.fieldworkEnd.shortDayMonthText }
                    ) { poll in
                        PollRow(poll: poll)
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
        // The date is shown by the timeline above this content.
        VStack(alignment: .leading, spacing: 4) {
            Text(poll.pollster).font(.headline)
            if let sponsor = poll.sponsor {
                Text("pour \(sponsor)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // As many of the top 4 as fit whole on one line: a name never gets cut off.
            ViewThatFits(in: .horizontal) {
                ForEach((1...4).reversed(), id: \.self) { count in
                    Text(topLine(count))
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                }
            }
        }
    }

    private func topLine(_ count: Int) -> String {
        poll.sortedResults.prefix(count).map { entry in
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

    init(poll: Poll) {
        self.poll = poll
        _selectedScenarioID = State(initialValue: poll.id)
    }

    private var scenarios: [Poll] { store.scenarios(of: poll) }
    private var shown: Poll { scenarios.first { $0.id == selectedScenarioID } ?? poll }

    var body: some View {
        CardPage {
            // A plain page header, not a card (like the candidate page): institute and fieldwork dates.
            PageHeader {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(poll.pollster).font(.title2.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text((poll.fieldworkStart..<poll.fieldworkEnd).formatted(.interval.day().month().year()))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            if scenarios.count > 1 {
                scenarioCarousel
            } else {
                resultsCard(for: poll, title: "Résultats")
            }

            Card(title: "Méthodologie") {
                // Institute, dates and line-up are in the page header.
                RowStack {
                    if let sponsor = poll.sponsor {
                        DetailRow("Commanditaire", value: sponsor)
                    }
                    DetailRow("Échantillon", value: "\(poll.sampleSize.formatted()) personnes")
                    DetailRow("Marge d'erreur (≈)", value: "± \(poll.marginOfError.formatted(.number.precision(.fractionLength(1)))) pt")
                    if let url = poll.trustedSourceURL {
                        Link(destination: url) {
                            Label("Notice officielle", systemImage: "doc.text")
                        }
                    }
                }
            }
        }
        .hidingNavigationTitle()
    }

    /// One results card per line-up, side by side: swipe left or right to move between them. The
    /// cards snap into place, all take the height of the tallest, and the neighbours peek in at the
    /// edges. Dots below show the position; `selectedScenarioID` follows the visible card.
    private var scenarioCarousel: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(scenarios) { scenario in
                        resultsCard(for: scenario, title: scenario.scenario ?? "Hypothèse", fillsHeight: true)
                            .containerRelativeFrame(.horizontal)
                            .id(Optional(scenario.id))
                    }
                }
                // Directly on the HStack, so each card is a snap target (on the wrapper below it
                // wouldn't see the cards).
                .scrollTargetLayout()
                .fixedSize(horizontal: false, vertical: true)  // equal heights: the tallest card's
            }
            // Every swipe settles on a card, one card at a time even after a fast flick.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollPosition(id: $selectedScenarioID)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()  // shadows and the neighbouring cards show past the edges

            HStack(spacing: 6) {
                ForEach(scenarios) { scenario in
                    Circle()
                        .fill(scenario.id == shown.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(shown.scenario ?? "Hypothèse") sur \(scenarios.count)")
        }
    }

    private func resultsCard(for scenario: Poll, title: String, fillsHeight: Bool = false) -> some View {
        Card(title: title, fillsHeight: fillsHeight) {
            // A grid rather than a Swift Charts bar chart: names, bars and values stay aligned
            // in their own columns whatever the name length or screen width.
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(rows(of: scenario), id: \.candidate.id) { row in
                    GridRow {
                        Text(row.candidate.shortName)
                            .font(.subheadline)
                            .lineLimit(1)
                        ResultBar(fraction: row.value / 50, color: row.candidate.color)
                        Text(row.value.percentText)
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if scenarios.count > 1, scenario.countsTowardAverage {
                // Only on the line-up used in the average: a footer pinned to the bottom of the
                // card (cards in the carousel share a height), below an edge-to-edge divider.
                Spacer(minLength: 0)
                Divider()
                    .padding(.horizontal, -Card<EmptyView>.padding)
                Text("Cette hypothèse (la plus large) est celle retenue dans la moyenne.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func rows(of scenario: Poll) -> [(candidate: Candidate, value: Double)] {
        scenario.sortedResults.compactMap { entry in
            store.candidate(withID: entry.candidateID).map { ($0, entry.value) }
        }
    }
}

/// Horizontal bar on a fixed 0–50 % track (`fraction` is the score divided by 50), so every poll
/// uses the same scale rather than stretching to its leader. Scores above 50 % fill the track.
private struct ResultBar: View {
    let fraction: Double
    let color: Color

    /// Slightly rounded rather than pill-shaped, so a barely filled bar keeps the same corners as
    /// its track instead of turning into a dot.
    private let shape = RoundedRectangle(cornerRadius: 2.5, style: .continuous)

    var body: some View {
        shape
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    shape
                        .fill(color)
                        .frame(width: fraction > 0 ? max(5, proxy.size.width * min(fraction, 1)) : 0)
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
