import Charts
import SwiftUI

/// Polling-average lines per candidate, with optional dots for each individual poll and an
/// optional margin-of-error band. Drag across the chart to inspect values on a given date.
struct TrendChart: View {
    @Environment(\.colorScheme) private var colorScheme
    let candidates: [Candidate]
    let series: [String: [AveragePoint]]
    let polls: [Poll]
    /// Sample size used for the margin-of-error band; nil hides the band.
    var marginSampleSize: Int?
    /// Height of the plot alone. The key (or the readout while dragging) adds to it below, so a
    /// taller readout never squeezes or moves the plot.
    var plotHeight: CGFloat = 250

    @State private var selectedDate: Date?

    /// The averages as drawn (and read out): smoothed so the lines bend rather than jump.
    private var drawnSeries: [String: [AveragePoint]] { series.mapValues { PollAverager.smoothed($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            chart
                .frame(height: plotHeight)
            // Edge to edge: cancels the card's padding (see `Card`).
            Divider()
                .padding(.horizontal, -Card<EmptyView>.padding)
            // While dragging across the chart, the key becomes the readout for that date: it sits
            // below the chart, so it never covers the lines, and the chart doesn't move.
            if let snapshot {
                SnapshotReadout(snapshot: snapshot)
            } else {
                legend
            }
        }
    }

    private var chart: some View {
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
                if let marginSampleSize {
                    ForEach(drawnSeries[candidate.id] ?? []) { point in
                        let margin = Self.marginOfError(at: point.value, sampleSize: marginSampleSize)
                        AreaMark(
                            x: .value("Date", point.date),
                            yStart: .value("Bas", max(0, point.value - margin)),
                            yEnd: .value("Haut", point.value + margin),
                            series: .value("Candidat", candidate.shortName)
                        )
                        .foregroundStyle(by: .value("Candidat", candidate.shortName))
                        .interpolationMethod(.monotone)
                        .opacity(0.12)
                    }
                }
                ForEach(drawnSeries[candidate.id] ?? []) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Intentions de vote", point.value),
                        series: .value("Candidat", candidate.shortName)
                    )
                    .foregroundStyle(by: .value("Candidat", candidate.shortName))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .shadow(color: Glow.color(candidate.color, scheme: colorScheme), radius: Glow.radius)
                }
            }

            if let snapshot {
                RuleMark(x: .value("Date", snapshot.date))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                // A dot on each line where the finger is, matching the readout below.
                ForEach(snapshot.values, id: \.candidate.id) { entry in
                    PointMark(
                        x: .value("Date", snapshot.date),
                        y: .value("Intentions de vote", entry.value)
                    )
                    .foregroundStyle(by: .value("Candidat", entry.candidate.shortName))
                    .symbolSize(40)
                    .shadow(color: Glow.color(entry.candidate.color, scheme: colorScheme), radius: Glow.radius)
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
        .chartLegend(.hidden)
        .chartXSelection(value: $selectedDate)
    }

    /// The key, drawn here rather than by Swift Charts so it can sit below the divider.
    private var legend: some View {
        FlowLayout(spacing: 12, lineSpacing: 6) {
            ForEach(candidates) { candidate in
                HStack(spacing: 5) {
                    Circle()
                        .fill(candidate.color)
                        .frame(width: 6, height: 6)  // same size as the timeline dots
                        .glow(candidate.color)
                    Text(candidate.shortName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var yUpperBound: Double {
        let maxValue = drawnSeries.values.flatMap { $0 }.map(\.value).max() ?? 40
        let top = maxValue + (marginSampleSize.map { Self.marginOfError(at: maxValue, sampleSize: $0) } ?? 0)
        return (top / 5).rounded(.up) * 5 + 5
    }

    /// 95 % margin of error, in points, of a poll of `sampleSize` people for a score of `value` %.
    static func marginOfError(at value: Double, sampleSize: Int) -> Double {
        let p = min(max(value / 100, 0), 1)
        return 1.96 * (p * (1 - p) / Double(max(sampleSize, 1))).squareRoot() * 100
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
            guard let point = drawnSeries[candidate.id]?.min(by: {
                abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
            }) else { return nil }
            date = date ?? point.date
            return (candidate, point.value)
        }
        guard let date, !values.isEmpty else { return nil }
        return Snapshot(date: date, values: values.sorted { $0.value > $1.value })
    }
}

/// Values of every candidate on the chart on the selected date, highest first, in two columns.
private struct SnapshotReadout: View {
    let snapshot: TrendChart.Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(snapshot.date.shortDayMonthYearText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(snapshot.values, id: \.candidate.id) { entry in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(entry.candidate.color)
                            .frame(width: 6, height: 6)
                            .glow(entry.candidate.color)
                        Text(entry.candidate.shortName)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(entry.value.percentText)
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    .font(.caption)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Lays its subviews out left to right, wrapping onto new lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(for subviews: Subviews, width maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > maxWidth, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row(indices: [index], width: size.width, height: size.height))
            } else {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width = needed
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows
    }
}
