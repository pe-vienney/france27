import Foundation
import SwiftUI

/// A candidate tested in first-round polls.
struct Candidate: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let party: String
    let colorHex: String
    /// Dropped out of the race: kept for past polls and the chart, but no longer ranked. Missing
    /// from the feed for anyone still running.
    var withdrawn: Bool? = nil

    var color: Color { Color(hex: colorHex) }
    var isWithdrawn: Bool { withdrawn ?? false }
}

/// One published poll (one scenario of first-round voting intentions).
struct Poll: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let pollster: String
    let sponsor: String?
    let fieldworkStart: Date
    let fieldworkEnd: Date
    let sampleSize: Int
    /// Groups the scenarios (candidate line-ups) of one survey.
    let surveyID: String?
    /// Optional label when a pollster tests several candidate line-ups ("Hypothèse 2").
    let scenario: String?
    /// Position of this scenario within its survey.
    let scenarioIndex: Int?
    /// The one scenario per survey used in the polling average (the broadest line-up).
    let isPrimaryScenario: Bool?
    /// Link to the official notice (Commission des sondages) or article.
    let sourceURL: URL?
    /// Candidate id → voting intention in percent (0–100).
    let results: [String: Double]

    var countsTowardAverage: Bool { isPrimaryScenario ?? true }
    var groupID: String { surveyID ?? id }

    /// Middle of the fieldwork period, used to place the poll on a timeline.
    var midpoint: Date {
        fieldworkStart.addingTimeInterval(fieldworkEnd.timeIntervalSince(fieldworkStart) / 2)
    }

    /// 95% margin of error at p = 50%, in percentage points (simple random sample approximation).
    var marginOfError: Double {
        guard sampleSize > 0 else { return 0 }
        return 1.96 * (0.25 / Double(sampleSize)).squareRoot() * 100
    }

    /// Results sorted from highest to lowest; ties in a fixed order (by id), since dictionary order
    /// changes from one launch to the next.
    var sortedResults: [(candidateID: String, value: Double)] {
        results.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }
}

/// The full payload — same shape for the bundled `polls.json` and any remote feed.
struct PollDataset: Codable, Sendable {
    /// `true` while the app runs on fictional development data.
    let isSample: Bool
    let notice: String?
    let source: DataSource?
    let updatedAt: Date
    let candidates: [Candidate]
    let polls: [Poll]
    let events: [CampaignEvent]?

    static let empty = PollDataset(
        isSample: false, notice: nil, source: nil, updatedAt: .distantPast, candidates: [], polls: [], events: nil
    )

    /// Reads the `polls.json` bundled with the app (or the widget extension).
    static func loadBundled(bundle: Bundle = .main) throws -> PollDataset {
        guard let url = bundle.url(forResource: "polls", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(from: Data(contentsOf: url))
    }

    static func decode(from data: Data) throws -> PollDataset {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            // "2026-11-27" — interpreted in the user's time zone so the day displays as written.
            let dayOnly = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
            if let date = try? Date(string, strategy: dayOnly) { return date }
            if let date = try? Date(string, strategy: .iso8601) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Date invalide : \(string)")
        }
        return try decoder.decode(PollDataset.self, from: data)
    }
}

/// Where the data comes from, shown as attribution in the app.
struct DataSource: Codable, Hashable, Sendable {
    let name: String
    let url: URL
    let license: String?
    let revisionID: Int?
}

/// A campaign milestone (declaration, debate, withdrawal…).
struct CampaignEvent: Identifiable, Codable, Hashable, Sendable {
    let date: Date
    let text: String

    var id: String { "\(date.timeIntervalSinceReferenceDate)-\(text)" }
}

extension Color {
    /// Creates a color from a `#RRGGBB` string.
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension Locale {
    /// Every number and date in the apps: a French election, so French formats ("30,5 %",
    /// "1 032", "3 déc") whatever the phone's region.
    static let app = Locale(identifier: "fr_FR")
}

extension Date {
    /// "30 nov" — day and short month, without the abbreviation's full stop.
    var shortDayMonthText: String { shortDayMonthText(locale: .app) }

    /// "30 nov 2026" — day, short month and year, without the abbreviation's full stop.
    var shortDayMonthYearText: String { shortDayMonthYearText(locale: .app) }

    func shortDayMonthText(locale: Locale) -> String {
        formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated)).removingAbbreviationPeriods
    }

    func shortDayMonthYearText(locale: Locale) -> String {
        formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated).year()).removingAbbreviationPeriods
    }
}

extension String {
    /// "30 nov. 2026" → "30 nov 2026". Only removes a full stop that follows a letter,
    /// so numeric dates ("30.11.2026") are left alone.
    var removingAbbreviationPeriods: String {
        replacingOccurrences(of: "(\\p{L})\\.", with: "$1", options: .regularExpression)
    }
}

extension Double {
    /// `32.5` → "32,5 %".
    var percentText: String {
        (self / 100).formatted(.percent.precision(.fractionLength(1)).locale(.app))
    }

    /// `32.4` → "32 %", for tight spaces like widgets.
    var roundedPercentText: String {
        (self / 100).formatted(.percent.precision(.fractionLength(0)).locale(.app))
    }

    /// `1.25` → "+1,3 pt".
    var signedPointsText: String {
        signedText + " pt"
    }

    /// `1.25` → "+1,3".
    var signedText: String {
        formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)).locale(.app))
    }

    /// `17.5` → "17,5", `17` → "17": a poll score without its unit.
    var scoreText: String {
        formatted(.number.precision(.fractionLength(0...1)).locale(.app))
    }

    /// `3.1` → "3,1".
    var oneDecimalText: String {
        formatted(.number.precision(.fractionLength(1)).locale(.app))
    }
}

extension Int {
    /// `1032` → "1 032".
    var countText: String {
        formatted(.number.locale(.app))
    }
}
