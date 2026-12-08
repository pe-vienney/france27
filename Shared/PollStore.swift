import Foundation
import Observation

/// Loads polls and pre-computes the averages the views display.
///
/// Starts from the best local data (the last download, or the bundled `Shared/polls.json`), then
/// `refresh()` fetches the published feed (see `PollFeed`), refreshed every 3 hours from Wikipedia.
@MainActor
@Observable
final class PollStore {
    enum Status: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// Published feed to refresh from; `nil` disables network refreshes.
    var feedURL: URL?
    /// Where downloads are saved for the next launch; `nil` keeps them in memory only (tests).
    var cacheURL: URL? = PollFeed.cacheURL

    /// Called on the main actor whenever newer data is applied, with the surveys that are new.
    /// `refresh` waits for it, so work it starts (posting a notification) finishes before a
    /// background refresh tells iOS it's done and the app is suspended.
    @ObservationIgnored var onUpdate: (@MainActor ([Poll]) async -> Void)?

    private(set) var status: Status = .idle
    /// When the feed was last checked successfully.
    private(set) var lastRefresh: Date?
    @ObservationIgnored private var isRefreshing = false
    private(set) var dataset: PollDataset = .empty
    /// One entry per survey (its primary scenario), newest first. Used for averages and lists.
    private(set) var polls: [Poll] = []
    /// Every scenario of every survey, keyed by survey.
    private(set) var scenariosBySurvey: [String: [Poll]] = [:]
    private(set) var standings: [Standing] = []
    private(set) var averageSeries: [String: [AveragePoint]] = [:]
    /// Date the current standings are computed for (end of the latest poll's fieldwork).
    private(set) var asOfDate: Date = .now
    /// Polling institutes and how many surveys each has published, most active first.
    private(set) var pollsters: [(name: String, count: Int)] = []

    /// Averages recomputed for a subset of institutes, keyed by the sorted institute names.
    @ObservationIgnored private var seriesCache: [String: [String: [AveragePoint]]] = [:]

    init(feedURL: URL? = PollFeed.remoteURL) {
        self.feedURL = feedURL
        if let local = PollFeed.loadLocal() {
            apply(local)
        } else {
            status = .failed("Impossible de lire les données embarquées.")
        }
    }

    var candidates: [Candidate] { dataset.candidates }

    func candidate(withID id: String) -> Candidate? {
        dataset.candidates.first { $0.id == id }
    }

    var events: [CampaignEvent] { dataset.events ?? [] }

    /// All candidate line-ups tested in the same survey as `poll`, in table order.
    func scenarios(of poll: Poll) -> [Poll] {
        scenariosBySurvey[poll.groupID] ?? [poll]
    }

    /// For each survey that tested the candidate: the primary scenario if it includes them,
    /// otherwise the first scenario that does. Newest first.
    func polls(including candidateID: String) -> [(poll: Poll, value: Double)] {
        polls.compactMap { primary in
            let scenarios = scenarios(of: primary)
            let match = scenarios.first { $0.countsTowardAverage && $0.results[candidateID] != nil }
                ?? scenarios.first { $0.results[candidateID] != nil }
            return match.flatMap { poll in poll.results[candidateID].map { (poll, $0) } }
        }
    }

    /// Polling-average curves using only the given institutes' polls (all institutes if empty).
    /// Results are cached, so this is cheap to call from a view's body.
    func averageSeries(pollsters selected: Set<String>) -> [String: [AveragePoint]] {
        guard !selected.isEmpty, selected.count < pollsters.count else { return averageSeries }
        let key = selected.sorted().joined(separator: "|")
        if let cached = seriesCache[key] { return cached }

        let polls = dataset.primaryPolls.filter { selected.contains($0.pollster) }
        let start = polls.map(\.midpoint).min() ?? asOfDate
        let series = Dictionary(uniqueKeysWithValues: dataset.candidates.map { candidate in
            (candidate.id, PollAverager.series(for: candidate.id, polls: polls, from: start, to: asOfDate))
        })
        seriesCache[key] = series
        return series
    }

    func standing(for candidateID: String) -> Standing? {
        standings.first { $0.candidate.id == candidateID }
    }

    /// Checks the published feed and applies it if it is newer. Returns the new surveys.
    /// Skipped if a check succeeded less than 10 minutes ago, unless `force` is set
    /// (pull-to-refresh, background refresh).
    @discardableResult
    func refresh(force: Bool = false) async -> [Poll] {
        guard let feedURL, !isRefreshing else { return [] }
        if !force, let lastRefresh, Date.now.timeIntervalSince(lastRefresh) < 10 * 60 { return [] }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let remote = try await PollFeed.fetchRemote(from: feedURL, cacheURL: cacheURL)
            lastRefresh = .now
            status = .loaded
            guard !dataset.isNewer(than: remote) else { return [] }
            let newSurveys = remote.newSurveys(since: dataset)
            apply(remote)
            await onUpdate?(newSurveys)
            return newSurveys
        } catch {
            status = .failed(error.localizedDescription)
            return []
        }
    }

    nonisolated static func loadBundledDataset(bundle: Bundle = .main) throws -> PollDataset {
        try PollDataset.loadBundled(bundle: bundle)
    }

    private func apply(_ dataset: PollDataset) {
        self.dataset = dataset
        scenariosBySurvey = Dictionary(grouping: dataset.polls, by: \.groupID)
            .mapValues { $0.sorted { ($0.scenarioIndex ?? 0) < ($1.scenarioIndex ?? 0) } }
        let primaries = dataset.primaryPolls
        polls = primaries.sorted { ($0.fieldworkEnd, $0.id) > ($1.fieldworkEnd, $1.id) }

        let start = primaries.map(\.midpoint).min() ?? .now
        let end = dataset.latestFieldworkEnd ?? .now
        asOfDate = end
        standings = dataset.currentStandings()
        averageSeries = Dictionary(uniqueKeysWithValues: dataset.candidates.map { candidate in
            (candidate.id, PollAverager.series(for: candidate.id, polls: primaries, from: start, to: end))
        })
        pollsters = Dictionary(grouping: primaries, by: \.pollster)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
        seriesCache = [:]
    }
}
