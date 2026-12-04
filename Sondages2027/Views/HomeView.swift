import SwiftUI

enum TimeRange: String, CaseIterable, Identifiable {
    case threeMonths, sixMonths, all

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

    @State private var range: TimeRange = .threeMonths
    @AppStorage("chartFilters") private var filters = ChartFilters()
    @State private var showingFilters = false
    @State private var availableWidth: CGFloat = 0
    @State private var availableHeight: CGFloat = 0
    @State private var sidebarInset: CGFloat = 0
    @AppStorage(NewPollNotifier.enabledKey) private var notifyNewPolls = false
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var showingNotificationsDenied = false
    @Environment(\.openURL) private var openURL

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Apple's iPhone Duo guidance: compact width on the outer display, regular width on the inner
    /// display. The width check also gives landscape iPhones the dashboard.
    private var isWide: Bool { horizontalSizeClass == .regular || availableWidth >= 700 }

    /// Unfolded iPhone Duo (or iPad) held upright: the filters, alerts and appearance buttons go
    /// together to the top left. Elsewhere they stay where the system puts them.
    private var settingsOnLeading: Bool { horizontalSizeClass == .regular && availableHeight > availableWidth }

    var body: some View {
        ScrollView {
            Group {
                if isWide {
                    VStack(spacing: AppLayout.cardSpacing) {
                        pageTitle
                        notices
                        chartCard(height: 420)
                        pollsCard
                        rankingCard
                        eventsCard
                        pageFooter
                    }
                    .frame(maxWidth: 1100)
                } else {
                    VStack(spacing: AppLayout.cardSpacing) {
                        pageTitle
                        notices
                        chartCard(height: 300)
                        pollsCard
                        rankingCard
                        eventsCard
                        pageFooter
                    }
                }
            }
            .padding(.vertical)
            .padding(.horizontal, isWide ? AppLayout.wideMargin : AppLayout.compactMargin)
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
                Button {
                    Task { await toggleNotifications() }
                } label: {
                    Label(
                        notifyNewPolls ? "Désactiver les alertes" : "M'alerter des nouveaux sondages",
                        systemImage: notifyNewPolls ? "bell.fill" : "bell"
                    )
                }
            }
            ToolbarItem(placement: settingsOnLeading ? .topBarLeading : .primaryAction) {
                Menu {
                    Picker("Apparence", selection: $appearance) {
                        ForEach(Appearance.allCases) { option in
                            Label(option.title, systemImage: option.systemImage).tag(option)
                        }
                    }
                } label: {
                    Label("Apparence", systemImage: appearance.systemImage)
                }
            }
        }
        .alert("Notifications désactivées", isPresented: $showingNotificationsDenied) {
            Button("Réglages") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Autorisez les notifications de France 27 dans Réglages pour être prévenu des nouveaux sondages.")
        }
        .sheet(isPresented: $showingFilters) {
            ChartFilterView(filters: $filters)
        }
    }

    // MARK: - Sections

    /// See `PageTitle`: lines up with the cards' contents, folded and unfolded.
    private var pageTitle: some View { PageTitle("Présidentielle 2027") }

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

    private func toggleNotifications() async {
        if notifyNewPolls {
            notifyNewPolls = false
        } else if await NewPollNotifier.requestPermission() {
            notifyNewPolls = true
            BackgroundRefresh.schedule()
        } else {
            showingNotificationsDenied = true
        }
    }

    private func chartCard(height: CGFloat) -> some View {
        Card(title: "Évolution") {
            Picker("Période", selection: $range) {
                ForEach(TimeRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if filters.isFiltered {
                HStack(alignment: .firstTextBaseline) {
                    Text(filterSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("Réinitialiser") {
                        // Clears institutes and candidates; keeps the display switches.
                        let (showPolls, showMargin) = (filters.showIndividualPolls, filters.showMarginOfError)
                        filters = ChartFilters()
                        filters.showIndividualPolls = showPolls
                        filters.showMarginOfError = showMargin
                    }
                    .font(.caption.weight(.medium))
                }
            }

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
        Card(title: "Moyenne au \(store.asOfDate.formatted(.dateTime.day().month(.wide)))") {
            if isWide {
                // Unfolded: as many columns as fit (2 on iPhone Duo, 3 on a wide iPad).
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 24)], alignment: .leading, spacing: 0) {
                    ForEach(store.standings) { standing in
                        rankingRow(standing)
                            .overlay(alignment: .top) { Divider() }
                    }
                }
                .padding(.bottom, -rankingRowPadding)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.standings.enumerated()), id: \.element.id) { index, standing in
                        if index > 0 { Divider() }
                        rankingRow(standing)
                    }
                }
                // The last row's own padding would add to the card's: the card's padding alone
                // ends it, like on the sides.
                .padding(.bottom, -rankingRowPadding)
            }
        }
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
        Card(title: "Derniers sondages") {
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
            Card(title: "Campagne") {
                // Collapsed: the latest events in the chart's period. Expanded: every event.
                CampaignTimeline(events: store.events, collapsedCount: max(recentEvents.count, 1))
            }
        }
    }

    /// Small print at the bottom of the page, outside the cards: where the data comes from and how
    /// the average is calculated.
    private var pageFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let source = store.dataset.source {
                let line = [
                    "Source : \(source.name)",
                    source.license,
                    "mis à jour le \(store.dataset.updatedAt.shortDayMonthYearText)",
                ]
                .compactMap { $0 }
                .joined(separator: " · ")
                if let url = source.trustedURL {
                    Link(line, destination: url)
                        .foregroundStyle(.secondary)
                } else {
                    Text(line)
                }
                Text("Chaque sondage renvoie à sa notice officielle déposée auprès de la Commission des sondages.")
            }
            Text("Moyenne pondérée des sondages des 28 derniers jours (candidats testés dans au moins 3 sondages). Variation sur 30 jours.")
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Card<EmptyView>.padding)
        .padding(.top, 4)
    }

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

    /// "Ifop, Elabe · 5 candidats"
    private var filterSummary: String {
        var parts: [String] = []
        if !filters.pollsters.isEmpty {
            parts.append(filters.pollsters.sorted().joined(separator: ", "))
        }
        if filters.candidateIDs != nil {
            let count = shownCandidates.count
            parts.append(count == 1 ? "1 candidat" : "\(count) candidats")
        }
        return parts.joined(separator: " · ")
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
