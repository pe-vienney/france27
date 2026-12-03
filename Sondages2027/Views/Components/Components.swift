import SwiftUI

/// Rounded container used to group content on the home page.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }
}

/// Leaderboard row: color dot, name, party, average and change.
struct StandingRow: View {
    let standing: Standing

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(standing.candidate.color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(standing.candidate.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(standing.candidate.party)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(standing.average.percentText)
                    .font(.body.monospacedDigit().weight(.semibold))
                if let change = standing.change {
                    ChangeLabel(change: change)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "▲ +1,2 pt" style change indicator.
struct ChangeLabel: View {
    let change: Double

    private var rounded: Double { (change * 10).rounded() / 10 }

    var body: some View {
        Label(rounded == 0 ? "=" : rounded.signedPointsText, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption.monospacedDigit())
            .foregroundStyle(color)
    }

    private var symbol: String {
        rounded > 0 ? "arrow.up.right" : rounded < 0 ? "arrow.down.right" : "arrow.right"
    }

    private var color: Color {
        rounded > 0 ? .green : rounded < 0 ? .red : .secondary
    }
}

/// Vertical timeline: a dot per event on the left, joined by rounded line segments, the date and text on the right.
/// Events are shown in the order given (newest first on the home page); the newest dot is
/// highlighted.
struct CampaignTimeline: View {
    let events: [CampaignEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                TimelineRow(isFirst: index == 0, isLast: index == events.count - 1) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.date.shortDayMonthYearText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(index == 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Text(event.text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct TimelineRow<Content: View>: View {
    let isFirst: Bool
    let isLast: Bool
    @ViewBuilder var content: Content

    /// Re-render when the text size changes so the dot follows the date line.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let railWidth: CGFloat = 10
    /// Space between a dot and the line on each side.
    private let gap: CGFloat = 4

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Color.clear.frame(height: dotTop(size: dotSize))
                dot
                // One rounded segment from just below this dot to just above the next one: it
                // overflows the row by the next row's dot offset (all rows share the same font).
                connector
                    .padding(.top, gap)
                    .padding(.bottom, -(dotTop(size: Self.dotSize(isFirst: false)) - gap))
                    .frame(maxHeight: .infinity)
                    .opacity(isLast ? 0 : 1)
            }
            .frame(width: railWidth)

            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, isLast ? 0 : 18)
        }
        // Lets the rail stretch to the height of the text next to it.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var dotSize: CGFloat { Self.dotSize(isFirst: isFirst) }

    /// The newest event's dot is slightly larger.
    private static func dotSize(isFirst: Bool) -> CGFloat { isFirst ? 8 : 6 }

    /// Top of a dot of the given size, so that its centre sits on the middle of the date's digits:
    /// the caption font's baseline minus half its cap height, measured from the top of the line.
    private func dotTop(size: CGFloat) -> CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        let digitsCenter = font.ascender - font.capHeight / 2
        return max(0, digitsCenter - size / 2)
    }

    private var connector: some View {
        Capsule()
            .fill(.quaternary)
            .frame(width: 2)
    }

    private var dot: some View {
        Circle()
            .fill(isFirst ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiaryLabel)))
            .frame(width: dotSize, height: dotSize)
    }
}
