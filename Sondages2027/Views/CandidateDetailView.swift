import Charts
import SwiftUI

struct CandidateDetailView: View {
    @Environment(PollStore.self) private var store
    /// Same setting as the home chart: the margin-of-error switch in its filters.
    @AppStorage("chartFilters") private var filters = ChartFilters()
    /// Same period as the home chart.
    @AppStorage(TimeRange.storageKey) private var range = TimeRange.threeMonths
    let candidate: Candidate

    var body: some View {
        CardPage {
            // A plain page header, not a card, lined up with the cards' contents.
            PageHeader { header }

            Card {
                ChartHeader(title: "Évolution", range: $range)
                chart
                    .frame(height: 240)
            }

            Card(title: "Sondages · \(candidatePolls.count)") {
                LinkedTimeline(
                    items: candidatePolls.map(\.poll),
                    highlightsFirst: true,
                    date: { $0.fieldworkEnd.shortDayMonthYearText },
                    accessory: { poll in
                        AnyView(
                            Text(poll.results[candidate.id]?.percentText ?? "")
                                .font(.body.monospacedDigit().weight(.semibold))
                        )
                    }
                ) { poll in
                    Text(poll.pollster).font(.subheadline.weight(.medium))
                }
            }
        }
        .hidingNavigationTitle()
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {  // the average stays at the top when the name wraps
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name).font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text(candidate.party).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if let standing {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(standing.average.percentText)
                        .font(.title2.monospacedDigit().weight(.bold))
                    if let change = standing.change {
                        ChangeLabel(change: change)
                    }
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(chartPolls, id: \.poll.id) { entry in
                PointMark(
                    x: .value("Date", entry.poll.midpoint),
                    y: .value("Intentions de vote", entry.value)
                )
                .foregroundStyle(candidate.color.opacity(0.35))
                .symbolSize(20)
            }
            if filters.showMarginOfError {
                ForEach(averageLine) { point in
                    let margin = TrendChart.marginOfError(at: point.value, sampleSize: medianSampleSize)
                    AreaMark(
                        x: .value("Date", point.date),
                        yStart: .value("Bas", max(0, point.value - margin)),
                        yEnd: .value("Haut", point.value + margin)
                    )
                    .foregroundStyle(candidate.color.opacity(0.12))
                    .interpolationMethod(.monotone)
                }
            }
            ForEach(averageLine) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Moyenne", point.value)
                )
                .foregroundStyle(candidate.color)
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text("\(Int(percent)) %")
                    }
                }
            }
        }
    }

    private var standing: Standing? { store.standing(for: candidate.id) }

    /// The average as drawn: smoothed, like the home chart.
    private var averageLine: [AveragePoint] {
        let series = (store.averageSeries[candidate.id] ?? []).filter { $0.date >= lowerBound }
        let span = (series.last?.date ?? .now).timeIntervalSince(series.first?.date ?? .now) / 86_400
        return PollAverager.smoothed(series, radius: PollAverager.smoothingRadius(spanDays: span))
    }

    /// Typical sample size of the polls that tested the candidate, for the margin-of-error band
    /// (the home chart uses the median of its polls the same way).
    private var medianSampleSize: Int {
        let sizes = chartPolls.map(\.poll.sampleSize).sorted()
        return sizes.isEmpty ? 1000 : sizes[sizes.count / 2]
    }


    private var candidatePolls: [(poll: Poll, value: Double)] {
        store.polls(including: candidate.id)
    }

    /// Start of the chosen period, counted back from the latest poll (as on the home chart).
    private var lowerBound: Date { range.lowerBound(endingAt: store.asOfDate) }

    /// The polls in the chosen period, for the chart (the list below keeps every poll).
    private var chartPolls: [(poll: Poll, value: Double)] {
        candidatePolls.filter { $0.poll.midpoint >= lowerBound }
    }
}
