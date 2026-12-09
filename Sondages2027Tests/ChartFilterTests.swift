import Foundation
import Testing
@testable import Sondages2027

struct ChartFilterTests {
    @Test func filtersSurviveSaving() throws {
        var filters = ChartFilters()
        filters.pollsters = ["Ifop", "Elabe"]
        filters.candidateIDs = ["marine-le-pen", "david-lisnard"]
        filters.showIndividualPolls = true  // off by default

        let restored = try #require(ChartFilters(rawValue: filters.rawValue))
        #expect(restored == filters)
        #expect(restored.isFiltered)
        // Saving is deterministic, so @AppStorage doesn't see spurious changes.
        #expect(restored.rawValue == filters.rawValue)
        #expect(filters != ChartFilters())
    }

    @Test func defaultFiltersShowEverything() throws {
        let restored = try #require(ChartFilters(rawValue: ChartFilters().rawValue))
        #expect(restored.candidateIDs == nil)
        #expect(restored.pollsters.isEmpty)
        #expect(!restored.isFiltered)
    }

    @MainActor
    @Test func averageCanBeRecomputedForOneInstitute() throws {
        let store = PollStore()
        let institute = try #require(store.pollsters.first?.name)
        let all = store.averageSeries(pollsters: [])
        let filtered = store.averageSeries(pollsters: [institute])

        #expect(all == store.averageSeries)
        let leader = try #require(store.standings.first?.candidate.id)
        #expect(!(filtered[leader] ?? []).isEmpty)
        #expect(filtered[leader] != all[leader])
        // Second call is served from the cache and returns the same curves.
        #expect(store.averageSeries(pollsters: [institute]) == filtered)
    }
}
