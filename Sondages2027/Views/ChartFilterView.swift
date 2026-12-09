import SwiftUI

/// What the home page's trend chart shows. Saved between launches (`@AppStorage`).
struct ChartFilters: Equatable, RawRepresentable {
    /// Institutes whose polls are used. Empty = all institutes.
    var pollsters: Set<String> = []
    /// Candidates drawn on the chart. `nil` = automatic (the top of the current ranking).
    var candidateIDs: Set<Candidate.ID>?
    /// Off by default: every poll as a dot is detail. The margin band stays, since it says how
    /// far apart two lines must be to mean anything.
    var showIndividualPolls = false
    var showMarginOfError = true

    static let automaticCandidateCount = 7

    var isFiltered: Bool { !pollsters.isEmpty || candidateIDs != nil }

    init() {}

    // Compare fields, not `rawValue` (the default for RawRepresentable types), so equality
    // never depends on how the JSON happens to be written.
    static func == (lhs: ChartFilters, rhs: ChartFilters) -> Bool {
        lhs.pollsters == rhs.pollsters
            && lhs.candidateIDs == rhs.candidateIDs
            && lhs.showIndividualPolls == rhs.showIndividualPolls
            && lhs.showMarginOfError == rhs.showMarginOfError
    }

    // Stored as JSON in a String so it works with @AppStorage. (A separate Codable struct avoids
    // the infinite recursion you get when a RawRepresentable type is also Codable.)
    // The display switches are saved as `pollDots` and `marginBand`: older versions saved them
    // under other names, which are ignored, so everyone starts from the current defaults once
    // while keeping their institutes and candidates.
    private struct Stored: Codable {
        var pollsters: [String]
        var candidateIDs: [String]?
        var pollDots: Bool?
        var marginBand: Bool?
    }

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        pollsters = Set(stored.pollsters)
        candidateIDs = stored.candidateIDs.map(Set.init)
        showIndividualPolls = stored.pollDots ?? false
        showMarginOfError = stored.marginBand ?? true
    }

    var rawValue: String {
        let stored = Stored(
            pollsters: pollsters.sorted(),
            candidateIDs: candidateIDs?.sorted(),
            pollDots: showIndividualPolls,
            marginBand: showMarginOfError
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(stored) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Sheet for choosing which institutes and candidates the trend chart shows.
struct ChartFilterView: View {
    @Environment(PollStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: ChartFilters

    var body: some View {
        CardPage(isSheet: true) {
            Card(raised: false) {
                RowStack(endsCard: true, startsCard: true) {
                    Toggle("Afficher chaque sondage", isOn: $filters.showIndividualPolls)
                        .tint(nil)  // the system's own "on" color, not the app's text-color tint
                    Toggle("Afficher la marge d'erreur", isOn: $filters.showMarginOfError)
                        .tint(nil)
                }
            }

            Card(title: "Instituts", raised: false) {
                RowStack(endsCard: true) {
                    checkRow(
                        title: "Tous les instituts",
                        detail: "\(store.polls.count) sondages",
                        isOn: filters.pollsters.isEmpty
                    ) {
                        filters.pollsters = []
                    }
                    ForEach(store.pollsters, id: \.name) { pollster in
                        checkRow(
                            title: pollster.name,
                            detail: pollster.count == 1 ? "1 sondage" : "\(pollster.count) sondages",
                            isOn: filters.pollsters.contains(pollster.name)
                        ) {
                            togglePollster(pollster.name)
                        }
                    }
                }
            }

            Card(title: "Candidats", raised: false) {
                HStack {
                    Button("Top \(ChartFilters.automaticCandidateCount)") { filters.candidateIDs = nil }
                    Button("Tous") { filters.candidateIDs = Set(rankedCandidates.map(\.id)) }
                    Button("Aucun") { filters.candidateIDs = [] }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                RowStack(endsCard: true) {
                    ForEach(rankedCandidates) { candidate in
                        candidateRow(candidate)
                    }
                }
            }

            if !otherCandidates.isEmpty {
                Card(title: "Autres candidats testés", raised: false) {
                    RowStack(endsCard: true) {
                        ForEach(otherCandidates) { candidate in
                            candidateRow(candidate)
                        }
                    }
                }
            }
        }
        // A custom header rather than a navigation bar: on the folded iPhone Duo the system bar is
        // laid out around the side strip, which pulled the title off centre and the OK button in.
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        ZStack {
            Text("Filtres")
                .font(.headline)
            HStack {
                Button("Reset") {
                    filters = ChartFilters()
                }
                .disabled(filters == ChartFilters())
                Spacer()
                Button("OK") { dismiss() }
                    .fontWeight(.semibold)
            }
            .headerButtonStyle()
        }
        .padding(.horizontal)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Rows

    private func checkRow(title: String, detail: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(isOn ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func candidateRow(_ candidate: Candidate) -> some View {
        let isOn = selectedCandidateIDs.contains(candidate.id)
        return Button {
            toggleCandidate(candidate.id)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(candidate.color)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(candidate.name)
                        .foregroundStyle(Color.primary)
                    Text(candidate.party)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                Spacer()
                if let standing = store.standing(for: candidate.id) {
                    Text(standing.average.percentText)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                }
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .imageScale(.large)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Selection

    /// Candidates in the current ranking, in ranking order.
    private var rankedCandidates: [Candidate] { store.standings.map(\.candidate) }

    /// Everyone else who has an average at some point (earlier hypotheses, withdrawn candidates…).
    private var otherCandidates: [Candidate] {
        let ranked = Set(rankedCandidates.map(\.id))
        return store.candidates
            .filter { !ranked.contains($0.id) && !(store.averageSeries[$0.id] ?? []).isEmpty }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var selectedCandidateIDs: Set<Candidate.ID> {
        filters.candidateIDs ?? Set(rankedCandidates.prefix(ChartFilters.automaticCandidateCount).map(\.id))
    }

    private func toggleCandidate(_ id: Candidate.ID) {
        var selection = selectedCandidateIDs
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        filters.candidateIDs = selection
    }

    private func togglePollster(_ name: String) {
        if filters.pollsters.contains(name) {
            filters.pollsters.remove(name)
        } else {
            filters.pollsters.insert(name)
        }
        // Every institute selected is the same as "all".
        if filters.pollsters.count == store.pollsters.count { filters.pollsters = [] }
    }
}

private extension View {
    /// Glass buttons, like the system's own sheet toolbar. A bordered button's fill is drawn
    /// differently over the glass of a half-height sheet than over a full-height one, so it
    /// showed black at half height and turned grey once the sheet was pulled up.
    @ViewBuilder func headerButtonStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }
}
