import Foundation

extension PollDataset {
    /// One scenario per survey: the one used in the polling average.
    var primaryPolls: [Poll] { polls.filter(\.countsTowardAverage) }

    /// End of the most recent survey's fieldwork — the date the current average is computed for.
    var latestFieldworkEnd: Date? { primaryPolls.map(\.fieldworkEnd).max() }

    /// Current first-round standings (used by the app's ranking and the widget).
    func currentStandings() -> [Standing] {
        PollAverager.standings(candidates: candidates, polls: primaryPolls, asOf: latestFieldworkEnd ?? .now)
    }
}

/// A point on a candidate's polling-average curve.
struct AveragePoint: Identifiable, Hashable, Sendable {
    let candidateID: String
    let date: Date
    let value: Double

    var id: String { "\(candidateID)-\(date.timeIntervalSinceReferenceDate)" }
}

/// A candidate's current average and its change over a comparison period.
struct Standing: Identifiable, Hashable, Sendable {
    let candidate: Candidate
    let average: Double
    /// Change in points versus `comparisonDays` earlier, if there was enough data then.
    let change: Double?

    var id: String { candidate.id }
}

/// Weighted rolling polling average.
///
/// Each poll inside the window counts with weight `0.5^(age / halfLife) × √(n / referenceSampleSize)`:
/// recent polls and larger samples count more. Polls after the evaluation date are ignored.
///
/// Possible improvements: house-effect correction per pollster, de-duplication when a pollster
/// publishes several scenarios, capping each pollster's total weight.
enum PollAverager {
    struct Configuration: Sendable {
        var windowDays: Double = 28
        var halfLifeDays: Double = 10
        var referenceSampleSize: Double = 1_000
        /// Minimum number of polls inside the window for a candidate to be ranked, so someone
        /// tested once (e.g. in a single hypothetical line-up) doesn't appear in the standings.
        var minimumPollsForStanding = 3
    }

    /// Number of polls inside the window ending at `date` that tested the candidate.
    static func pollCount(
        for candidateID: String,
        at date: Date,
        polls: [Poll],
        configuration: Configuration = .init()
    ) -> Int {
        polls.filter { poll in
            let ageDays = date.timeIntervalSince(poll.midpoint) / 86_400
            return poll.results[candidateID] != nil && ageDays >= 0 && ageDays <= configuration.windowDays
        }
        .count
    }

    static func average(
        for candidateID: String,
        at date: Date,
        polls: [Poll],
        configuration: Configuration = .init()
    ) -> Double? {
        var weightedSum = 0.0
        var totalWeight = 0.0
        for poll in polls {
            guard let value = poll.results[candidateID] else { continue }
            let ageDays = date.timeIntervalSince(poll.midpoint) / 86_400
            guard ageDays >= 0, ageDays <= configuration.windowDays else { continue }
            let recency = pow(0.5, ageDays / configuration.halfLifeDays)
            let size = (Double(poll.sampleSize) / configuration.referenceSampleSize).squareRoot()
            let weight = recency * size
            weightedSum += value * weight
            totalWeight += weight
        }
        return totalWeight > 0 ? weightedSum / totalWeight : nil
    }

    static func series(
        for candidateID: String,
        polls: [Poll],
        from start: Date,
        to end: Date,
        stepDays: Int = 3,
        configuration: Configuration = .init()
    ) -> [AveragePoint] {
        var points: [AveragePoint] = []
        var date = start
        while date < end {
            if let value = average(for: candidateID, at: date, polls: polls, configuration: configuration) {
                points.append(AveragePoint(candidateID: candidateID, date: date, value: value))
            }
            guard let next = Calendar.current.date(byAdding: .day, value: stepDays, to: date) else { break }
            date = next
        }
        // Always finish exactly on `end` so the curve matches the current standings.
        if let value = average(for: candidateID, at: end, polls: polls, configuration: configuration) {
            points.append(AveragePoint(candidateID: candidateID, date: end, value: value))
        }
        return points
    }

    /// The series smoothed for drawing: each point becomes a Gaussian-weighted average of its
    /// neighbours (up to `radius` points either side, ±9 days with the default 3-day step), so a
    /// new poll bends the curve instead of making it jump. The window narrows towards both ends,
    /// so the first and last points are unchanged: the curve still ends on the current average.
    static func smoothed(_ points: [AveragePoint], radius: Int = 3) -> [AveragePoint] {
        guard points.count > 2, radius > 0 else { return points }
        let sigma = Double(radius) / 2
        return points.indices.map { index in
            let reach = min(radius, index, points.count - 1 - index)
            guard reach > 0 else { return points[index] }
            var sum = 0.0, weights = 0.0
            for offset in -reach...reach {
                let weight = exp(-Double(offset * offset) / (2 * sigma * sigma))
                sum += points[index + offset].value * weight
                weights += weight
            }
            let point = points[index]
            return AveragePoint(candidateID: point.candidateID, date: point.date, value: sum / weights)
        }
    }

    static func standings(
        candidates: [Candidate],
        polls: [Poll],
        asOf date: Date,
        comparisonDays: Int = 30,
        configuration: Configuration = .init()
    ) -> [Standing] {
        let earlier = Calendar.current.date(byAdding: .day, value: -comparisonDays, to: date) ?? date
        return candidates
            .compactMap { candidate -> Standing? in
                guard pollCount(for: candidate.id, at: date, polls: polls, configuration: configuration)
                        >= configuration.minimumPollsForStanding,
                      let current = average(for: candidate.id, at: date, polls: polls, configuration: configuration) else {
                    return nil
                }
                let previous = average(for: candidate.id, at: earlier, polls: polls, configuration: configuration)
                return Standing(candidate: candidate, average: current, change: previous.map { current - $0 })
            }
            .sorted { $0.average > $1.average }
    }
}
