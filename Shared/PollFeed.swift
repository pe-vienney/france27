import Foundation

/// Where poll data comes from, for the iPhone app, the widget and the watch app alike.
///
/// 1. `polls.json` bundled at build time (always available, the offline fallback).
/// 2. The latest download, cached on disk (each process keeps its own copy).
/// 3. The published feed, refreshed every 3 hours by `.github/workflows/refresh-polls.yml`.
enum PollFeed {
    static let remoteURL = URL(string: "https://raw.githubusercontent.com/pe-vienney/france27/main/Shared/polls.json")!

    /// Best data available without the network: the cached download unless the bundled file is
    /// newer. On a tie (same latest poll, same day) the download wins, since it may carry changes
    /// that don't move those dates, such as new campaign events.
    static func loadLocal(bundle: Bundle = .main) -> PollDataset? {
        let bundled = try? PollDataset.loadBundled(bundle: bundle)
        let cached = loadCache()
        switch (bundled, cached) {
        case let (bundled?, cached?): return bundled.isNewer(than: cached) ? bundled : cached
        case let (bundled?, nil): return bundled
        case let (nil, cached?): return cached
        case (nil, nil): return nil
        }
    }

    /// Downloads the feed, checks it, and caches it (unless `cacheURL` is nil).
    /// Throws if offline or if the file is unusable.
    static func fetchRemote(
        from url: URL = remoteURL,
        cacheURL: URL? = cacheURL,
        session: URLSession = .shared,
        timeout: TimeInterval = 20
    ) async throws -> PollDataset {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let dataset = try PollDataset.decode(from: data)
        try validate(dataset)
        if let cacheURL { try? save(data, to: cacheURL) }
        return dataset
    }

    /// Rejects files that decode but can't be right: a broken scrape, or numbers no real poll has
    /// (the script drops those, so a published file that has them was tampered with). The app
    /// then keeps its last good data. Same limits as `scripts/fetch_wikipedia_polls.py`.
    static func validate(_ dataset: PollDataset, now: Date = .now) throws {
        let candidateIDs = Set(dataset.candidates.map(\.id))
        guard !dataset.polls.isEmpty, !candidateIDs.isEmpty,
              dataset.polls.allSatisfy({ isPlausible($0, candidateIDs: candidateIDs, now: now) })
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    static let lineUpTotalRange: ClosedRange<Double> = 85...115
    static let sampleSizeRange: ClosedRange<Int> = 100...50_000

    private static func isPlausible(_ poll: Poll, candidateIDs: Set<String>, now: Date) -> Bool {
        let total = poll.results.values.reduce(0, +)
        // A day of slack: the script dates polls in Paris time, the phone may be behind it.
        let latestPossibleEnd = now.addingTimeInterval(2 * 24 * 3600)
        return Set(poll.results.keys).isSubset(of: candidateIDs)
            && poll.results.values.allSatisfy { $0.isFinite && (0...100).contains($0) }
            && lineUpTotalRange.contains(total)
            && sampleSizeRange.contains(poll.sampleSize)
            && poll.fieldworkStart <= poll.fieldworkEnd
            && poll.fieldworkEnd <= latestPossibleEnd
    }

    // MARK: - Cache

    static var cacheURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("PollFeed", isDirectory: true).appendingPathComponent("polls.json")
    }

    private static func loadCache() -> PollDataset? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? PollDataset.decode(from: data)
    }

    private static func save(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}

extension PollDataset {
    /// Compares by the most recent poll, then by when the file was generated.
    func isNewer(than other: PollDataset) -> Bool {
        let mine = latestFieldworkEnd ?? .distantPast
        let theirs = other.latestFieldworkEnd ?? .distantPast
        return mine != theirs ? mine > theirs : updatedAt > other.updatedAt
    }

    /// Polls (one per survey, the line-up used in the average) that `older` didn't have.
    func newSurveys(since older: PollDataset) -> [Poll] {
        let known = Set(older.polls.map(\.groupID))
        return primaryPolls
            .filter { !known.contains($0.groupID) }
            .sorted { $0.fieldworkEnd > $1.fieldworkEnd }
    }
}
