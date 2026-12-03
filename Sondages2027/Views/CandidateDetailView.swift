import Charts
import SwiftUI

struct CandidateDetailView: View {
    @Environment(PollStore.self) private var store
    let candidate: Candidate

    var body: some View {
        List {
            Section {
                header
            }

            Section("Évolution") {
                chart
                    .frame(height: 240)
                    .padding(.vertical, 8)
            }

            Section("Sondages (\(candidatePolls.count))") {
                ForEach(candidatePolls, id: \.poll.id) { entry in
                    NavigationLink(value: entry.poll) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.poll.pollster).font(.subheadline.weight(.medium))
                                Text(entry.poll.fieldworkEnd.shortDayMonthYearText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(entry.value.percentText)
                                .font(.body.monospacedDigit().weight(.semibold))
                        }
                    }
                }
            }
        }
        .navigationTitle(candidate.shortName)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Circle()
                .fill(candidate.color.gradient)
                .frame(width: 52, height: 52)
                .overlay {
                    Text(initials).font(.headline).foregroundStyle(.white)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name).font(.title3.weight(.semibold))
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
                    if let rank {
                        Text("\(rank)\(rank == 1 ? "er" : "e")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        Chart {
            ForEach(candidatePolls, id: \.poll.id) { entry in
                PointMark(
                    x: .value("Date", entry.poll.midpoint),
                    y: .value("Intentions de vote", entry.value)
                )
                .foregroundStyle(candidate.color.opacity(0.35))
                .symbolSize(20)
            }
            ForEach(store.averageSeries[candidate.id] ?? []) { point in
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

    private var rank: Int? {
        store.standings.firstIndex { $0.candidate.id == candidate.id }.map { $0 + 1 }
    }

    private var initials: String {
        candidate.name
            .split(separator: " ")
            .compactMap(\.first)
            .prefix(2)
            .map(String.init)
            .joined()
    }

    private var candidatePolls: [(poll: Poll, value: Double)] {
        store.polls(including: candidate.id)
    }
}
