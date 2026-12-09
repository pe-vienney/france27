import Charts
import SwiftUI

/// A candidate: current average, three-month trend and their latest polls.
struct WatchCandidateView: View {
    @Environment(PollStore.self) private var store
    let candidate: Candidate

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.party)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let standing = store.standing(for: candidate.id) {
                        Text(standing.average.percentText)
                            .font(.system(.title, design: .rounded).monospacedDigit().weight(.bold))
                            .foregroundStyle(candidate.color)
                        WatchChangeText(change: standing.change)
                    } else {
                        Text("Pas assez de sondages récents")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if !recentSeries.isEmpty {
                    Chart(recentSeries) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Moyenne", point.value)
                        )
                        .foregroundStyle(candidate.color)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month)) { _ in
                            AxisValueLabel(format: .dateTime.month(.narrow))
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let percent = value.as(Double.self) {
                                    Text("\(Int(percent))")
                                }
                            }
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 80)
                }

                if !recentPolls.isEmpty {
                    Text("Derniers sondages")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                    ForEach(recentPolls, id: \.poll.id) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(entry.poll.pollster).font(.footnote)
                                Text(entry.poll.fieldworkEnd.shortDayMonthText)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(entry.value.percentText)
                                .font(.footnote.monospacedDigit().weight(.semibold))
                        }
                    }
                }
            }
        }
        .navigationTitle(candidate.shortName)
    }

    /// Average over the last three months.
    private var recentSeries: [AveragePoint] {
        let start = Calendar.current.date(byAdding: .month, value: -3, to: store.asOfDate) ?? .distantPast
        return (store.averageSeries[candidate.id] ?? []).filter { $0.date >= start }
    }

    private var recentPolls: [(poll: Poll, value: Double)] {
        Array(store.polls(including: candidate.id).prefix(5))
    }
}

/// One poll's results (the line-up used in the average).
struct WatchPollView: View {
    @Environment(PollStore.self) private var store
    let poll: Poll

    var body: some View {
        List {
            Section {
                ForEach(rows, id: \.candidate.id) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(row.candidate.shortName)
                                .font(.footnote)
                                .lineLimit(1)
                            Spacer()
                            Text(row.value.percentText)
                                .font(.footnote.monospacedDigit().weight(.semibold))
                        }
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(.quaternary)
                            .frame(height: 4)
                            .overlay(alignment: .leading) {
                                GeometryReader { proxy in
                                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                        .fill(row.candidate.color)
                                        .frame(width: row.value > 0 ? max(3, proxy.size.width * min(row.value / 50, 1)) : 0)  // 0–50 % track
                                }
                            }
                    }
                }
            } header: {
                Text("\(poll.fieldworkEnd.formatted(.dateTime.day().month().year().locale(.app))) · \(poll.sampleSize.countText) pers.")
            } footer: {
                let count = store.scenarios(of: poll).count
                if count > 1 {
                    Text("Hypothèse la plus large sur \(count) testées. Les autres sont sur l'iPhone.")
                }
            }
        }
        .navigationTitle(poll.pollster)
    }

    private var rows: [(candidate: Candidate, value: Double)] {
        poll.sortedResults.compactMap { entry in
            store.candidate(withID: entry.candidateID).map { ($0, entry.value) }
        }
    }

}
