import Foundation
import Testing
@testable import Sondages2027

struct PollAveragerTests {
    private let today = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func poll(daysAgo: Double, value: Double, sampleSize: Int = 1_000, candidate: String = "a") -> Poll {
        let date = today.addingTimeInterval(-daysAgo * 86_400)
        return Poll(
            id: UUID().uuidString,
            pollster: "Test",
            sponsor: nil,
            fieldworkStart: date,
            fieldworkEnd: date,
            sampleSize: sampleSize,
            surveyID: nil,
            scenario: nil,
            scenarioIndex: nil,
            isPrimaryScenario: nil,
            sourceURL: nil,
            results: [candidate: value]
        )
    }

    @Test func singlePollReturnsItsValue() {
        let average = PollAverager.average(for: "a", at: today, polls: [poll(daysAgo: 2, value: 31)])
        #expect(average == 31)
    }

    @Test func recentPollsWeighMore() throws {
        let polls = [poll(daysAgo: 20, value: 10), poll(daysAgo: 1, value: 20)]
        let average = try #require(PollAverager.average(for: "a", at: today, polls: polls))
        #expect(average > 15)
    }

    @Test func largerSamplesWeighMore() throws {
        let polls = [poll(daysAgo: 3, value: 10, sampleSize: 500), poll(daysAgo: 3, value: 20, sampleSize: 4_000)]
        let average = try #require(PollAverager.average(for: "a", at: today, polls: polls))
        #expect(average > 15)
    }

    @Test func ignoresPollsOutsideWindowAndInTheFuture() {
        let polls = [poll(daysAgo: 60, value: 10), poll(daysAgo: -5, value: 30)]
        #expect(PollAverager.average(for: "a", at: today, polls: polls) == nil)
    }

    @Test func ignoresPollsThatDidNotTestTheCandidate() {
        let polls = [poll(daysAgo: 1, value: 25, candidate: "b")]
        #expect(PollAverager.average(for: "a", at: today, polls: polls) == nil)
    }

    @Test func seriesEndsExactlyOnEndDate() throws {
        let polls = [poll(daysAgo: 10, value: 20), poll(daysAgo: 1, value: 22)]
        let start = today.addingTimeInterval(-10 * 86_400)
        let series = PollAverager.series(for: "a", polls: polls, from: start, to: today)
        #expect(try #require(series.last).date == today)
    }

    @Test func seriesWidensTheWindowWhenPollsAreSparse() throws {
        // One poll every 40 days: a 28-day window would leave gaps between them.
        let polls = [200.0, 160, 120, 80, 40, 0].map { poll(daysAgo: $0, value: 20) }
        let start = today.addingTimeInterval(-200 * 86_400)
        let series = PollAverager.series(for: "a", polls: polls, from: start, to: today)
        let dates = series.map(\.date)
        let gaps = zip(dates, dates.dropFirst()).map { $1.timeIntervalSince($0) / 86_400 }
        #expect(try #require(gaps.max()) < 3.5)  // 3-day steps (±1 h across a clock change)
    }

    @Test func seriesKeepsTheWindowWhenPollsAreDense() {
        let config = PollAverager.Configuration()
        let midpoints = (0..<10).map { today.addingTimeInterval(-Double($0) * 2 * 86_400) }
        #expect(config.widened(at: today, midpoints: midpoints).windowDays == config.windowDays)
    }

    @Test func standingsAreSortedDescending() {
        let candidates = [
            Candidate(id: "a", name: "A", shortName: "A", party: "P", colorHex: "#000000"),
            Candidate(id: "b", name: "B", shortName: "B", party: "P", colorHex: "#FFFFFF"),
        ]
        let polls = [1.0, 2, 3].flatMap { day in
            [poll(daysAgo: day, value: 10, candidate: "a"), poll(daysAgo: day, value: 30, candidate: "b")]
        }
        let standings = PollAverager.standings(candidates: candidates, polls: polls, asOf: today)
        #expect(standings.map(\.candidate.id) == ["b", "a"])
    }

    @Test func standingsSkipCandidatesWithTooFewPolls() {
        let candidates = [Candidate(id: "a", name: "A", shortName: "A", party: "P", colorHex: "#000000")]
        let polls = [poll(daysAgo: 1, value: 8), poll(daysAgo: 2, value: 9)]
        #expect(PollAverager.standings(candidates: candidates, polls: polls, asOf: today).isEmpty)
    }

    @Test func standingsSkipWithdrawnCandidates() {
        let candidates = [
            Candidate(id: "a", name: "A", shortName: "A", party: "P", colorHex: "#000000", withdrawn: true),
            Candidate(id: "b", name: "B", shortName: "B", party: "P", colorHex: "#FFFFFF"),
        ]
        let polls = [1.0, 2, 3].flatMap { day in
            [poll(daysAgo: day, value: 10, candidate: "a"), poll(daysAgo: day, value: 30, candidate: "b")]
        }
        let standings = PollAverager.standings(candidates: candidates, polls: polls, asOf: today)
        #expect(standings.map(\.candidate.id) == ["b"])
    }
}

struct DatasetTests {
    @Test func bundledDatasetIsConsistent() throws {
        let dataset = try PollStore.loadBundledDataset()
        #expect(!dataset.candidates.isEmpty)
        #expect(!dataset.polls.isEmpty)

        let candidateIDs = Set(dataset.candidates.map(\.id))
        for poll in dataset.polls {
            #expect(Set(poll.results.keys).isSubset(of: candidateIDs), "Unknown candidate in \(poll.id)")
            #expect(poll.fieldworkStart <= poll.fieldworkEnd, "Fieldwork dates reversed in \(poll.id)")
            let total = poll.results.values.reduce(0, +)
            // Pollsters round each figure, so a line-up can add up to slightly more than 100.
            #expect(total <= 102.5, "Results add up to \(total) in \(poll.id)")
        }
    }

    @Test func everySurveyHasExactlyOnePrimaryScenario() throws {
        let dataset = try PollStore.loadBundledDataset()
        let surveys = Dictionary(grouping: dataset.polls, by: \.groupID)
        for (surveyID, scenarios) in surveys {
            #expect(scenarios.filter(\.countsTowardAverage).count == 1, "Survey \(surveyID)")
        }
    }

    @Test func decodesDayOnlyDates() throws {
        let json = """
        {"isSample": false, "notice": null, "updatedAt": "2026-12-01",
         "candidates": [], "polls": []}
        """
        let dataset = try PollDataset.decode(from: Data(json.utf8))
        let components = Calendar.current.dateComponents([.year, .month, .day], from: dataset.updatedAt)
        #expect(components.year == 2026 && components.month == 12 && components.day == 1)
    }

    @Test func parsesWikipediaShapedPayload() throws {
        let json = """
        {"isSample": false, "notice": null, "updatedAt": "2026-12-03",
         "source": {"name": "Wikipédia", "url": "https://fr.wikipedia.org/wiki/X", "license": "CC BY-SA 4.0", "revisionID": 1},
         "candidates": [{"id": "a", "name": "A", "shortName": "A", "party": "P", "colorHex": "#000000"}],
         "polls": [{"id": "s-h1", "surveyID": "s", "pollster": "Ifop", "sponsor": null,
                    "fieldworkStart": "2026-11-27", "fieldworkEnd": "2026-11-30", "sampleSize": 1694,
                    "scenario": "Hypothèse 1", "scenarioIndex": 0, "isPrimaryScenario": true,
                    "sourceURL": null, "results": {"a": 34}}],
         "events": [{"date": "2026-11-21", "text": "Retrait"}]}
        """
        let dataset = try PollDataset.decode(from: Data(json.utf8))
        #expect(dataset.source?.license == "CC BY-SA 4.0")
        #expect(dataset.polls.first?.surveyID == "s")
        #expect(dataset.events?.count == 1)
    }
}

struct DateFormattingTests {
    private let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30))!
    private let french = Locale(identifier: "fr_FR")

    @Test func shortMonthsHaveNoFullStop() {
        #expect(date.shortDayMonthText(locale: french) == "30 nov")
        #expect(date.shortDayMonthYearText(locale: french) == "30 nov 2026")
    }

    @Test func monthsWithoutAbbreviationAreUnchanged() {
        let may = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 3))!
        #expect(may.shortDayMonthText(locale: french) == "3 mai")
    }
}
