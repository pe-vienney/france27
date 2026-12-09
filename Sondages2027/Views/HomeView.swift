import SwiftUI

enum TimeRange: String, CaseIterable, Identifiable {
    case threeMonths, sixMonths, all

    /// Saved with `@AppStorage`, shared by the home chart and the candidates' charts.
    static let storageKey = "chartRange"

    var id: Self { self }

    var title: String {
        switch self {
        case .threeMonths: "3 mois"
        case .sixMonths: "6 mois"
        case .all: "Tout"
        }
    }

    func lowerBound(endingAt end: Date) -> Date {
        switch self {
        case .threeMonths: Calendar.current.date(byAdding: .month, value: -3, to: end) ?? .distantPast
        case .sixMonths: Calendar.current.date(byAdding: .month, value: -6, to: end) ?? .distantPast
        case .all: .distantPast
        }
    }
}

/// The home page: trend chart, ranking, link to every poll, campaign events and source.
///
/// The layout comes from the size class and the width this view is given, not from the device:
/// - **Narrow (folded iPhone Duo, any iPhone):** one column.
/// - **Wide (unfolded iPhone Duo, iPad, landscape):** a taller chart and the ranking laid out as a
///   grid (2 columns on iPhone Duo, 3 on a wide iPad).
struct HomeView: View {
    @Environment(PollStore.self) private var store

    @AppStorage(TimeRange.storageKey) private var range = TimeRange.threeMonths
    @AppStorage("chartFilters") private var filters = ChartFilters()
    @State private var showingFilters = false
    @State private var availableWidth: CGFloat = 0
    @State private var availableHeight: CGFloat = 0
    @State private var sidebarInset: CGFloat = 0
    /// Width of the ranking card's contents, for its number of columns.
    @State private var rankingWidth: CGFloat = 0

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Apple's iPhone Duo guidance: compact width on the outer display, regular width on the inner
    /// display. The width check also gives landscape iPhones the dashboard.
    private var isWide: Bool { horizontalSizeClass == .regular || availableWidth >= 700 }

    /// Unfolded iPhone Duo (or iPad) held upright: the filters and settings buttons go
    /// together to the top left. Elsewhere they stay where the system puts them.
    private var settingsOnLeading: Bool { horizontalSizeClass == .regular && availableHeight > availableWidth }

    var body: some View {
        ScrollView {
            Group {
                if isWide {
                    VStack(spacing: AppLayout.cardSpacing) {
                        notices
                        chartCard(height: 420)
                        pollsCard
                        rankingCard
                        eventsCard
                    }
                    .frame(maxWidth: 1100)
                } else {
                    VStack(spacing: AppLayout.cardSpacing) {
                        notices
                        chartCard(height: 300)
                        pollsCard
                        rankingCard
                        eventsCard
                    }
                }
            }
            .padding(.vertical)
            .padding(.horizontal, AppLayout.horizontalMargin(
                isWide: isWide,
                size: CGSize(width: availableWidth, height: availableHeight)
            ))
            .frame(maxWidth: .infinity)
            .refreshWheelBehindContent()
        }
        // Balances the toolbar sidebar outside the scroll view, so the scroll area itself (and
        // with it the content and the pull-to-refresh wheel) is centred on the screen.
        .balancingSidebar(sidebarInset, enabled: isWide)
        .measuringSidebarInset { sidebarInset = $0 }
        .background { AppBackground() }
        .onGeometryChange(for: CGSize.self) { $0.size } action: {
            availableWidth = $0.width
            availableHeight = $0.height
        }
        .hidingNavigationTitle()
        .refreshable { await store.refresh(force: true) }
        .toolbar {
            ToolbarItem(placement: settingsOnLeading ? .topBarLeading : .primaryAction) {
                // Filled when the chart is filtered, so it shows at a glance.
                Button {
                    showingFilters = true
                } label: {
                    Label(
                        "Filtres",
                        systemImage: filters.isFiltered
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease"
                    )
                }
            }
            ToolbarItem(placement: settingsOnLeading ? .topBarLeading : .primaryAction) {
                NavigationLink(value: Route.settings) {
                    Label("Réglages", systemImage: "gearshape")
                }
            }
        }
        .sheet(isPresented: $showingFilters) {
            ChartFilterView(filters: $filters)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var notices: some View {
        if store.dataset.isSample {
            Card { SampleDataNotice() }
        }
        if case .failed = store.status {
            // Offline or feed unreachable: the app keeps working with the last data it has.
            Label(
                "Données au \(store.asOfDate.shortDayMonthText) (non actualisées)",
                systemImage: "wifi.slash"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chartCard(height: CGFloat) -> some View {
        // Titles above the cards, not in them; the period menu goes with the chart's.
        CardSection("Évolution") { PeriodMenu(range: $range) } content: {
            if shownCandidates.isEmpty {
                ContentUnavailableView {
                    Label("Aucun candidat sélectionné", systemImage: "person.crop.circle.badge.questionmark")
                } actions: {
                    Button("Choisir des candidats") { showingFilters = true }
                }
                .frame(height: height)
            } else {
                TrendChart(
                    candidates: shownCandidates,
                    series: filteredSeries,
                    polls: filters.showIndividualPolls ? filteredPolls : [],
                    marginSampleSize: filters.showMarginOfError ? medianSampleSize : nil,
                    plotHeight: height - 50  // the key below the divider adds roughly this back
                )
            }
        }
    }

    private var rankingCard: some View {
        CardSection("Moyenne au \(store.asOfDate.formatted(.dateTime.day().month(.wide).locale(.app)))") {
            // Rows of candidates: one per row when narrow; unfolded, as many columns as fit (2 on
            // iPhone Duo, 3 on a wide iPad). Dividers run edge to edge between rows.
            let columns = rankingColumns
            let rows = stride(from: 0, to: store.standings.count, by: columns).map {
                Array(store.standings[$0..<min($0 + columns, store.standings.count)])
            }
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    if index > 0 {
                        Divider()
                            .padding(.horizontal, -Card<EmptyView>.padding)
                    }
                    // Half the column gap on each side of the vertical dividers between columns.
                    HStack(alignment: .top, spacing: rankingColumnSpacing / 2) {
                        ForEach(0..<columns, id: \.self) { column in
                            if column > 0 {
                                // Full height, and through the card's padding at its top and
                                // bottom, so it meets the row dividers and the card's edges.
                                let overhang = Card<EmptyView>.padding - rankingRowPadding
                                Divider()
                                    .padding(.top, index == 0 ? -overhang : 0)
                                    .padding(.bottom, index == rows.count - 1 ? -overhang : 0)
                            }
                            if column < rows[index].count {
                                rankingRow(rows[index][column])
                                    .frame(maxWidth: .infinity)
                            } else {
                                // Keeps the last row's cells as wide as the others.
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)  // dividers as tall as the row
                }
            }
            // The first and last rows' own padding would add to the card's: the card's padding
            // alone starts and ends it, like on the sides.
            .padding(.vertical, -rankingRowPadding)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rankingWidth = $0 }
        }
    }

    private let rankingColumnSpacing: CGFloat = 24

    private var rankingColumns: Int {
        guard isWide else { return 1 }
        return max(1, Int((rankingWidth + rankingColumnSpacing) / (250 + rankingColumnSpacing)))
    }

    private let rankingRowPadding: CGFloat = 10

    private func rankingRow(_ standing: Standing) -> some View {
        NavigationLink(value: Route.candidate(standing.candidate.id)) {
            HStack(spacing: 8) {
                StandingRow(standing: standing)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, rankingRowPadding)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The 3 latest polls on a timeline (each opens its page), then a row to the full list.
    private var pollsCard: some View {
        CardSection("Derniers sondages") {
            LinkedTimeline(
                items: Array(store.polls.prefix(3)),
                highlightsFirst: true,
                continuesBelow: store.polls.count > 3,
                date: { $0.fieldworkEnd.shortDayMonthText }
            ) { poll in
                PollRow(poll: poll)
            }
            Divider()
                .padding(.horizontal, -Card<EmptyView>.padding)
            NavigationLink(value: Route.polls) {
                HStack {
                    Text("Tous les sondages")
                    Spacer()
                    Text("\(store.polls.count)")
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var eventsCard: some View {
        if !store.events.isEmpty {
            CardSection("Campagne") {
                // Collapsed: the latest events in the chart's period. Expanded: every event.
                CampaignTimeline(events: store.events, collapsedCount: max(recentEvents.count, 1))
            }
        }
    }

    /// Small print at the bottom of the page, outside the cards: where the data comes from and how
    /// the average is calculated.
    // MARK: - Filtering

    private var lowerBound: Date { range.lowerBound(endingAt: store.asOfDate) }

    private var recentEvents: [CampaignEvent] {
        Array(store.events.filter { $0.date >= lowerBound }.prefix(isWide ? 8 : 5))
    }

    /// Candidates drawn on the chart: the user's choice, or the top of the ranking by default.
    /// Ranked candidates come first (in ranking order) so colours and legend stay stable.
    private var shownCandidates: [Candidate] {
        let ranked = store.standings.map(\.candidate)
        guard let chosen = filters.candidateIDs else {
            return Array(ranked.prefix(ChartFilters.automaticCandidateCount))
        }
        let rankedIDs = Set(ranked.map(\.id))
        let others = store.candidates.filter { chosen.contains($0.id) && !rankedIDs.contains($0.id) }
        return ranked.filter { chosen.contains($0.id) } + others
    }

    private var filteredSeries: [String: [AveragePoint]] {
        store.averageSeries(pollsters: filters.pollsters)
            .mapValues { $0.filter { $0.date >= lowerBound } }
    }

    /// Typical sample size of the polls in the chart's period and institutes, for the margin of
    /// error band.
    private var medianSampleSize: Int {
        let sizes = filteredPolls.map(\.sampleSize).sorted()
        return sizes.isEmpty ? 1000 : sizes[sizes.count / 2]
    }

    private var filteredPolls: [Poll] {
        store.polls.filter { poll in
            poll.midpoint >= lowerBound && (filters.pollsters.isEmpty || filters.pollsters.contains(poll.pollster))
        }
    }
}

struct SampleDataNotice: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Données d'exemple")
                    .font(.subheadline.weight(.semibold))
                Text("Ces chiffres sont fictifs, générés pour le développement. Branchez une vraie source avant toute publication.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

#Preview("Folded") {
    NavigationStack { HomeView() }
        .environment(PollStore())
}

#Preview("Unfolded", traits: .landscapeLeft) {
    NavigationStack { HomeView() }
        .environment(PollStore())
}
