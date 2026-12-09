import Charts
import SwiftUI

/// Polling-average lines per candidate, with optional dots for each individual poll and an
/// optional margin-of-error band. Drag across the chart to inspect values on a given date.
struct TrendChart: View {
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
    private var drawnSeries: [String: [AveragePoint]] {
        let dates = series.values.flatMap { $0 }.map(\.date)
        let span = (dates.max() ?? .now).timeIntervalSince(dates.min() ?? .now) / 86_400
        let radius = PollAverager.smoothingRadius(spanDays: span)
        // Only the candidates drawn: smoothing every candidate's curve on each redraw (several
        // times per drag step) is wasted work.
        return Dictionary(uniqueKeysWithValues: candidates.map { candidate in
            (candidate.id, PollAverager.smoothed(series[candidate.id] ?? [], radius: radius))
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            chart
                .frame(height: plotHeight)
            // Edge to edge: cancels the card's padding (see `Card`).
            Divider()
                .padding(.horizontal, -Card<EmptyView>.padding)
            // The key is the readout for the latest date; while dragging across the chart it reads
            // out the date under the finger instead, in the same layout, so nothing jumps. It sits
            // below the chart, so it never covers the lines.
            if let snapshot = snapshot ?? latestSnapshot {
                SnapshotReadout(snapshot: snapshot, isSelection: selectedDate != nil)
            }
        }
    }

    private var chart: some View {
        let drawnSeries = drawnSeries
        return Chart {
            ForEach(candidates) { candidate in
                ForEach(polls) { poll in
                    if let value = poll.results[candidate.id] {
                        PointMark(
                            x: .value("Date", poll.midpoint),
                            y: .value("Intentions de vote", value)
                        )
                        .foregroundStyle(by: .value("Candidat", candidate.shortName))
                        .symbolSize(6)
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
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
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
                }
            }
        }
        .chartForegroundStyleScale(domain: candidates.map(\.shortName), range: candidates.map(\.color))
        .chartYScale(domain: 0...yUpperBound)
        .quietChartAxes(dates: drawnSeries.values.flatMap { $0 }.map(\.date))
        .chartLegend(.hidden)
        .chartXSelection(value: $selectedDate)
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
        selectedDate.flatMap(snapshot(near:))
    }

    /// The latest averages: the key when nothing is selected.
    private var latestSnapshot: Snapshot? { snapshot(near: .distantFuture) }

    private func snapshot(near selectedDate: Date) -> Snapshot? {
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

extension View {
    /// Axes shared by the trend charts, kept out of the way of the lines: faint horizontal lines
    /// every `yStride` points (10 by default), labelled on the left, and month names along the bottom with no vertical
    /// lines. A month that starts too close to the right edge for its name to fit is left
    /// unlabelled rather than cut off.
    func quietChartAxes(dates: [Date], yStride: Double = 10) -> some View {
        chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: yStride)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text(percent.roundedPercentText)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: Self.monthStarts(in: dates)) { value in
                AxisValueLabel(collisionResolution: .greedy) {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(.dateTime.month(.abbreviated).locale(.app)).removingAbbreviationPeriods)
                    }
                }
            }
        }
    }

    /// First day of each month inside the dates' span, except one in the last 8 % of it.
    private static func monthStarts(in dates: [Date]) -> [Date] {
        guard let first = dates.min(), let last = dates.max(), last > first else { return [] }
        let calendar = Calendar.current
        let cutoff = last.addingTimeInterval(-last.timeIntervalSince(first) * 0.08)
        var starts: [Date] = []
        var month = calendar.dateInterval(of: .month, for: first)?.end ?? first
        while month <= cutoff {
            starts.append(month)
            month = calendar.date(byAdding: .month, value: 1, to: month) ?? last
        }
        return starts
    }
}

/// Values of every candidate on the chart on one date, highest first, in two columns: the key
/// (latest date) or the readout for the date selected on the chart.
private struct SnapshotReadout: View {
    let snapshot: TrendChart.Snapshot
    /// A date picked on the chart: its date is highlighted.
    var isSelection = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(snapshot.date.shortDayMonthYearText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelection ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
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

/// The chart's period dropdown ("3 mois ⌃⌄").
struct PeriodMenu: View {
    @Binding var range: TimeRange

    var body: some View {
        Menu {
            Picker("Période", selection: $range) {
                ForEach(TimeRange.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(range.title)
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
            }
            .font(.subheadline.weight(.medium))
        }
        .accessibilityLabel("Période : \(range.title)")
    }
}
