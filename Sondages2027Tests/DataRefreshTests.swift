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

    /// Adds one survey, newer than everything else, with Le Pen ahead.
    static func addingPoll(to json: Data) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        var polls = try #require(root["polls"] as? [[String: Any]])
        polls.insert([
            "id": "\(newSurveyID)-h1", "surveyID": newSurveyID, "pollster": "TestInstitut",
            "fieldworkStart": "2027-02-27", "fieldworkEnd": "2027-03-01", "sampleSize": 1500,
            "scenarioIndex": 0, "isPrimaryScenario": true,
            "results": ["marine-le-pen": 33.0, "jean-luc-melenchon": 18.0, "david-lisnard": 12.0, "raphael-glucksmann": 9.0],
        ], at: 0)
        root["polls"] = polls
        root["updatedAt"] = "2027-03-02"
        return try JSONSerialization.data(withJSONObject: root)
    }
}
