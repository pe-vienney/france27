import Charts
import SwiftUI

struct CandidateDetailView: View {
    @Environment(PollStore.self) private var store
    let candidate: Candidate

    var body: some View {
        CardPage {
            // A plain page header, not a card, lined up with the cards' contents.
            header
                .padding(.horizontal, Card<EmptyView>.padding)

            Card(title: "Évolution") {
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
        // The name is already in the header card. The title stays set (VoiceOver, long-press back
        // menu) but isn't shown, and the bar is inline so no empty large-title space is left.
        .navigationTitle(candidate.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {  // the average stays at the top when the name wraps
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name).font(.title2.weight(.bold))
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


    private var candidatePolls: [(poll: Poll, value: Double)] {
        store.polls(including: candidate.id)
    }
}
