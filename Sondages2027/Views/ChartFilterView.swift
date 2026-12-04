import SwiftUI

/// What the home page's trend chart shows. Saved between launches (`@AppStorage`).
struct ChartFilters: Equatable, RawRepresentable {
    /// Institutes whose polls are used. Empty = all institutes.
    var pollsters: Set<String> = []
    /// Candidates drawn on the chart. `nil` = automatic (the top of the current ranking).
    var candidateIDs: Set<Candidate.ID>?
    var showIndividualPolls = true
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
    private struct Stored: Codable {
        var pollsters: [String]
        var candidateIDs: [String]?
        var showIndividualPolls: Bool
        var showMarginOfError: Bool?
    }

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        pollsters = Set(stored.pollsters)
        candidateIDs = stored.candidateIDs.map(Set.init)
        showIndividualPolls = stored.showIndividualPolls
        showMarginOfError = stored.showMarginOfError ?? true
    }

    var rawValue: String {
        let stored = Stored(
            pollsters: pollsters.sorted(),
            candidateIDs: candidateIDs?.sorted(),
            showIndividualPolls: showIndividualPolls,
            showMarginOfError: showMarginOfError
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
        CardPage {
            Card {
                RowStack {
                    Toggle("Afficher chaque sondage", isOn: $filters.showIndividualPolls)
                    Toggle("Afficher la marge d'erreur", isOn: $filters.showMarginOfError)
                }
                footnote("La bande autour de chaque courbe est la marge d'erreur à 95 % d'un sondage de taille habituelle (médiane des sondages retenus).")
            }

            Card(title: "Instituts") {
                RowStack {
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
                footnote("Les courbes de moyenne sont recalculées avec les seuls sondages des instituts choisis.")
            }

            Card(title: "Candidats") {
                HStack {
                    Button("Top \(ChartFilters.automaticCandidateCount)") { filters.candidateIDs = nil }
                    Button("Tous") { filters.candidateIDs = Set(rankedCandidates.map(\.id)) }
                    Button("Aucun") { filters.candidateIDs = [] }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                RowStack {
                    ForEach(rankedCandidates) { candidate in
                        candidateRow(candidate)
                    }
                }
                footnote("Par défaut, le graphique montre les \(ChartFilters.automaticCandidateCount) premiers de la moyenne.")
            }

            if !otherCandidates.isEmpty {
                Card(title: "Autres candidats testés") {
                    RowStack {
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
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Rows

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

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
                    .glow(candidate.color)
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
