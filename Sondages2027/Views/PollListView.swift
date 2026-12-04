import SwiftUI

struct PollListView: View {
    @Environment(PollStore.self) private var store
    @State private var searchText = ""
    /// Institute to show, nil for all.
    @State private var pollster: String?

    var body: some View {
        CardPage(title: "Sondages") {
            ForEach(groupedByMonth, id: \.month) { group in
                Card(title: group.month.formatted(.dateTime.month(.wide).year()).localizedCapitalized) {
                    LinkedTimeline(
                        items: group.polls,
                        highlightsFirst: group.month == groupedByMonth.first?.month && searchText.isEmpty && pollster == nil,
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
        .modifier(FilterNextToSearch { pollsterMenu })
    }

    /// Institute filter: "Tous les instituts" or one institute, with its number of polls.
    private var pollsterMenu: some View {
        Menu {
            Picker("Institut", selection: $pollster) {
                Text("Tous les instituts").tag(String?.none)
                ForEach(store.pollsters, id: \.name) { entry in
                    Text("\(entry.name) (\(entry.count))").tag(Optional(entry.name))
                }
            }
        } label: {
            // Filled while filtering, like the home chart's filters button.
            Label(
                pollster ?? "Institut",
                systemImage: pollster == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
            )
        }
    }

    private var filteredPolls: [Poll] {
        store.polls.filter { poll in
            (pollster == nil || poll.pollster == pollster)
                && (searchText.isEmpty
                    || poll.pollster.localizedStandardContains(searchText)
                    || (poll.sponsor?.localizedStandardContains(searchText) ?? false))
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
                    topLine(count)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                }
            }
        }
    }

    /// The first `count` results; the top two (the would-be second round) in bold.
    private func topLine(_ count: Int) -> Text {
        let entries = poll.sortedResults.prefix(count).enumerated().map { index, entry -> Text in
            let name = store.candidate(withID: entry.candidateID)?.shortName ?? entry.candidateID
            let text = Text("\(name) \(entry.value.formatted(.number.precision(.fractionLength(0...1))))")
            return index < 2 ? text.bold() : text.foregroundStyle(.secondary)
        }
        return entries.dropFirst().reduce(entries.first ?? Text("")) { line, entry in
            Text("\(line)\(Text(" · ").foregroundStyle(.secondary))\(entry)")
        }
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
                let rows = rows(of: scenario)
                ForEach(Array(rows.enumerated()), id: \.element.candidate.id) { index, row in
                    // The top two would go through to the second round: bold, the rest muted,
                    // with a line under the second.
                    let qualifies = index < 2
                    GridRow {
                        Text(row.candidate.shortName)
                            .font(.subheadline.weight(qualifies ? .semibold : .regular))
                            .foregroundStyle(qualifies ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                        ResultBar(fraction: row.value / 50, color: row.candidate.color)
                        Text(row.value.percentText)
                            .font(.subheadline.monospacedDigit().weight(qualifies ? .bold : .medium))
                            .foregroundStyle(qualifies ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(qualifies ? "Qualifié pour le second tour" : "")
                    if index == 1, rows.count > 2 {
                        Divider()
                    }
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
                        .glow(color)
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

/// Puts the filter button in the bottom bar right next to the search button (iOS 26 places search
/// there): sharing its capsule when folded, as a separate button when unfolded (regular width).
/// Older systems keep it in the top bar.
private struct FilterNextToSearch<Filter: View>: ViewModifier {
    @ViewBuilder let filter: () -> Filter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .bottomBar) { filter() }
                if horizontalSizeClass == .regular {
                    ToolbarSpacer(.fixed, placement: .bottomBar)
                }
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .primaryAction) { filter() }
            }
        }
    }
}
