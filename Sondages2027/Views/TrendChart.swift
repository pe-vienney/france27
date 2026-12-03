import Charts
import SwiftUI

/// Polling-average lines per candidate, with optional dots for each individual poll.
/// Drag across the chart to inspect values on a given date.
struct TrendChart: View {
    let candidates: [Candidate]
    let series: [String: [AveragePoint]]
    let polls: [Poll]

    @State private var selectedDate: Date?

    var body: some View {
        Chart {
            ForEach(candidates) { candidate in
                ForEach(polls) { poll in
                    if let value = poll.results[candidate.id] {
                        PointMark(
                            x: .value("Date", poll.midpoint),
                            y: .value("Intentions de vote", value)
                        )
                        .foregroundStyle(by: .value("Candidat", candidate.shortName))
                        .symbolSize(14)
                        .opacity(0.3)
                    }
                }
                ForEach(series[candidate.id] ?? []) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Intentions de vote", point.value),
                        series: .value("Candidat", candidate.shortName)
                    )
                    .foregroundStyle(by: .value("Candidat", candidate.shortName))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }

            if let snapshot {
                RuleMark(x: .value("Date", snapshot.date))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .annotation(
                        position: .top,
                        spacing: 4,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        SnapshotPopover(snapshot: snapshot)
                    }
            }
        }
        .chartForegroundStyleScale(domain: candidates.map(\.shortName), range: candidates.map(\.color))
        .chartYScale(domain: 0...yUpperBound)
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
        .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
        .chartXSelection(value: $selectedDate)
    }

    private var yUpperBound: Double {
        let maxValue = series.values.flatMap { $0 }.map(\.value).max() ?? 40
        return (maxValue / 5).rounded(.up) * 5 + 5
    }

    fileprivate struct Snapshot {
        let date: Date
        let values: [(candidate: Candidate, value: Double)]
    }

    /// Average values for each candidate at the point closest to the selected date.
    private var snapshot: Snapshot? {
        guard let selectedDate else { return nil }
        var date: Date?
        let values = candidates.compactMap { candidate -> (candidate: Candidate, value: Double)? in
            guard let point = series[candidate.id]?.min(by: {
                abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
            }) else { return nil }
            date = date ?? point.date
            return (candidate, point.value)
        }
        guard let date, !values.isEmpty else { return nil }
        return Snapshot(date: date, values: values.sorted { $0.value > $1.value })
    }
}

private struct SnapshotPopover: View {
    let snapshot: TrendChart.Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snapshot.date.shortDayMonthYearText)
                .font(.caption.weight(.semibold))
            ForEach(snapshot.values, id: \.candidate.id) { entry in
                HStack(spacing: 6) {
                    Circle().fill(entry.candidate.color).frame(width: 7, height: 7)
                    Text(entry.candidate.shortName)
                    Spacer(minLength: 12)
                    Text(entry.value.percentText).monospacedDigit()
                }
                .font(.caption2)
            }
        }
        .padding(8)
        .frame(width: 170)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
    }
}
