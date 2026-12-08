import Foundation
import Testing
@testable import Sondages2027

struct PollFeedTests {
    @Test func bundledDataPassesValidation() throws {
        try PollFeed.validate(try PollStore.loadBundledDataset())
    }

    @Test func rejectsResultsForUnknownCandidates() throws {
        let json = """
        {"isSample": false, "notice": null, "updatedAt": "2026-12-03",
         "candidates": [{"id": "a", "name": "A", "shortName": "A", "party": "P", "colorHex": "#000000"}],
         "polls": [{"id": "s-h1", "surveyID": "s", "pollster": "Ifop", "sponsor": null,
                    "fieldworkStart": "2026-11-27", "fieldworkEnd": "2026-11-30", "sampleSize": 1000,
                    "scenario": null, "scenarioIndex": 0, "isPrimaryScenario": true,
                    "sourceURL": null, "results": {"a": 30, "ghost": 20}}]}
        """
        let dataset = try PollDataset.decode(from: Data(json.utf8))
        #expect(throws: (any Error).self) { try PollFeed.validate(dataset) }
    }

    @Test func fixturePollIsPlausible() throws {
        try PollFeed.validate(try PollDataset.decode(from: FeedFixture.addingPoll(to: FeedFixture.bundledJSON())))
    }

    /// Each change makes the new poll impossible, so the whole download must be refused.
    @Test(arguments: [
        "score above 100 %", "negative score", "line-up adds up to 200 %", "line-up adds up to 40 %",
        "huge sample", "ends in the future", "starts after it ends",
    ])
    func rejectsImplausiblePolls(_ change: String) throws {
        let json = try FeedFixture.addingPoll(to: FeedFixture.bundledJSON()) { poll in
            var results = poll["results"] as! [String: Double]
            switch change {
            case "score above 100 %": results["marine-le-pen"] = 133
            case "negative score": results["nathalie-arthaud"] = -1
            case "line-up adds up to 200 %": results = results.mapValues { $0 * 2 }
            case "line-up adds up to 40 %": results = results.filter { $0.value < 15 }.mapValues { $0 }
            case "huge sample": poll["sampleSize"] = 10_000_000
            case "ends in the future": poll["fieldworkEnd"] = FeedFixture.day(daysAgo: -30)
            case "starts after it ends": poll["fieldworkStart"] = FeedFixture.day(daysAgo: -1)
            default: Issue.record("Unknown change \(change)")
            }
            poll["results"] = results
        }
        let dataset = try PollDataset.decode(from: json)
        #expect(throws: (any Error).self) { try PollFeed.validate(dataset) }
    }

    @Test func detectsNewSurveysAndNewerData() throws {
        let bundled = try PollStore.loadBundledDataset()
        let withExtraPoll = try PollDataset.decode(from: FeedFixture.addingPoll(to: FeedFixture.bundledJSON()))

        #expect(withExtraPoll.isNewer(than: bundled))
        #expect(!bundled.isNewer(than: withExtraPoll))
        #expect(withExtraPoll.newSurveys(since: bundled).map(\.groupID) == [FeedFixture.newSurveyID])
        #expect(bundled.newSurveys(since: bundled).isEmpty)
    }
}

@MainActor
struct PollStoreRefreshTests {
    @Test func refreshAppliesNewerFeedAndReportsNewPolls() async throws {
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString).json")
        try FeedFixture.addingPoll(to: FeedFixture.bundledJSON()).write(to: feed)
        defer { try? FileManager.default.removeItem(at: feed) }

        let store = PollStore(feedURL: feed)
        store.cacheURL = nil  // don't leave test data in the app's cache
        var reported: [Poll] = []
        store.onUpdate = { reported = $0 }

        let newPolls = await store.refresh(force: true)
        #expect(newPolls.map(\.groupID) == [FeedFixture.newSurveyID])
        #expect(reported.map(\.groupID) == [FeedFixture.newSurveyID])
        #expect(store.polls.first?.groupID == FeedFixture.newSurveyID)
        #expect(store.status == .loaded)

        // Same feed again: nothing new, nothing reported.
        reported = []
        #expect(await store.refresh(force: true).isEmpty)
        #expect(reported.isEmpty)
    }

    /// A background refresh ends (and iOS suspends the app) when `refresh` returns, so the
    /// new-poll notification must be posted before then.
    @Test func refreshWaitsForTheUpdateHandler() async throws {
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString).json")
        try FeedFixture.addingPoll(to: FeedFixture.bundledJSON()).write(to: feed)
        defer { try? FileManager.default.removeItem(at: feed) }

        let store = PollStore(feedURL: feed)
        store.cacheURL = nil
        var finished = false
        store.onUpdate = { _ in
            try? await Task.sleep(for: .milliseconds(200))
            finished = true
        }

        await store.refresh(force: true)
        #expect(finished)
    }

    /// A feed with the same polls but a new campaign event (and the same date) is still applied.
    @Test func refreshAppliesNewCampaignEvents() async throws {
        var root = try #require(try JSONSerialization.jsonObject(with: FeedFixture.bundledJSON()) as? [String: Any])
        var events = root["events"] as? [[String: Any]] ?? []
        events.insert(["date": FeedFixture.day(daysAgo: 0), "text": "Événement de test."], at: 0)
        root["events"] = events
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: root).write(to: feed)
        defer { try? FileManager.default.removeItem(at: feed) }

        let store = PollStore(feedURL: feed)
        store.cacheURL = nil
        #expect(!store.events.contains { $0.text == "Événement de test." })
        let newPolls = await store.refresh(force: true)
        #expect(newPolls.isEmpty)
        #expect(store.events.first?.text == "Événement de test.")
    }

    @Test func unreachableFeedKeepsCurrentData() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).json")
        let store = PollStore(feedURL: missing)
        store.cacheURL = nil
        let before = store.polls.count

        #expect(await store.refresh(force: true).isEmpty)
        #expect(store.polls.count == before)
        if case .failed = store.status {} else { Issue.record("Expected a failed status") }
    }

    @Test func recentRefreshIsSkippedUnlessForced() async throws {
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString).json")
        try FeedFixture.bundledJSON().write(to: feed)
        defer { try? FileManager.default.removeItem(at: feed) }
        let store = PollStore(feedURL: feed)
        store.cacheURL = nil

        _ = await store.refresh(force: true)
        let firstCheck = try #require(store.lastRefresh)
        _ = await store.refresh()  // within 10 minutes: skipped
        #expect(store.lastRefresh == firstCheck)
    }
}

struct NewPollNotifierTests {
    @Test func singlePollNotification() throws {
        let dataset = try PollDataset.decode(from: FeedFixture.addingPoll(to: FeedFixture.bundledJSON()))
        let poll = try #require(dataset.primaryPolls.first { $0.groupID == FeedFixture.newSurveyID })
        let text = NewPollNotifier.content(for: [poll], candidates: dataset.candidates)
        #expect(text.title == "Nouveau sondage TestInstitut")
        #expect(text.body.hasPrefix("Le Pen "))
        #expect(text.body.components(separatedBy: " · ").count == 3)
    }

    @Test func severalPollsAreSummarised() throws {
        let dataset = try PollStore.loadBundledDataset()
        let polls = Array(dataset.primaryPolls.prefix(4))
        let text = NewPollNotifier.content(for: polls, candidates: dataset.candidates)
        #expect(text.title == "4 nouveaux sondages")
        #expect(text.body.components(separatedBy: "\n").count == 3)
    }
}

/// Builds feed files from the bundled data.
enum FeedFixture {
    static let newSurveyID = "testinstitut-2027-03-01"

    static func bundledJSON() throws -> Data {
        let url = try #require(Bundle.main.url(forResource: "polls", withExtension: "json"))
        return try Data(contentsOf: url)
    }

    /// Adds one survey, ending today (newer than everything else), with Le Pen ahead.
    /// `modify` can alter the new poll, to make it implausible.
    static func addingPoll(to json: Data, modify: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        var polls = try #require(root["polls"] as? [[String: Any]])
        var poll: [String: Any] = [
            "id": "\(newSurveyID)-h1", "surveyID": newSurveyID, "pollster": "TestInstitut",
            "fieldworkStart": day(daysAgo: 3), "fieldworkEnd": day(daysAgo: 0), "sampleSize": 1500,
            "scenarioIndex": 0, "isPrimaryScenario": true,
            "results": [
                "marine-le-pen": 33.0, "jean-luc-melenchon": 18.0, "david-lisnard": 12.0, "edouard-philippe": 11.0,
                "raphael-glucksmann": 9.0, "gabriel-attal": 7.0, "bruno-retailleau": 6.0, "nathalie-arthaud": 1.0,
            ],
        ]
        modify(&poll)
        polls.insert(poll, at: 0)
        root["polls"] = polls
        root["updatedAt"] = day(daysAgo: 0)
        return try JSONSerialization.data(withJSONObject: root)
    }

    /// "2026-12-03" for today, in the time zone the app decodes dates in.
    static func day(daysAgo: Int) -> String {
        Date.now.addingTimeInterval(Double(-daysAgo) * 24 * 3600)
            .formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }
}
