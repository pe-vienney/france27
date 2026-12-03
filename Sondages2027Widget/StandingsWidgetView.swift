import SwiftUI
import WidgetKit

/// Layout for every widget family. Takes the family as a parameter (rather than reading the
/// environment) so it can also be rendered outside WidgetKit, e.g. in snapshot tests.
struct StandingsWidgetView: View {
    let entry: StandingsEntry
    let family: WidgetFamily

    var body: some View {
        if entry.standings.isEmpty {
            Text("Aucun sondage récent")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            switch family {
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .systemSmall: small
            case .systemMedium: list(count: 4, showsBars: true)
            case .systemLarge: list(count: 12, showsBars: true, showsFooter: true)
            case .systemExtraLarge: extraLarge
            default: small
            }
        }
    }

    private var top: [Standing] { entry.standings }
    private var maxValue: Double { max(top.first?.average ?? 1, 1) }
    private var asOfText: String { entry.asOf.shortDayMonthText }

    // MARK: - Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(compact: true)
            Spacer(minLength: 0)
            // Every name shown in full: use the largest font at which all rows fit, the same for
            // all rows (so sizes never look mismatched). With very large accessibility text sizes,
            // long names finally shrink a little rather than being cut.
            ViewThatFits(in: .horizontal) {
                smallRows(.footnote)
                smallRows(.caption)
                smallRows(.caption2)
                smallRows(.caption2, lastResort: true)
            }
        }
    }

    private func smallRows(_ font: Font, lastResort: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(top.prefix(4)) { standing in
                HStack(spacing: 5) {
                    ColorDot(color: standing.candidate.color)
                    Text(standing.candidate.shortName)
                        .font(font.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(lastResort ? 0.7 : 1)
                        .fixedSize(horizontal: !lastResort, vertical: false)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(standing.average.roundedPercentText)
                        .font(font.monospacedDigit().weight(.semibold))
                        .fixedSize()
                }
            }
        }
    }

    private func list(count: Int, showsBars: Bool, showsFooter: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(compact: false)
            if !showsFooter { Spacer(minLength: 0) }
            rankingGrid(Array(top.prefix(count)), showsBars: showsBars)
            if showsFooter {
                Spacer(minLength: 0)
                Text("Moyenne pondérée des sondages des 28 derniers jours · Source : Wikipédia")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var extraLarge: some View {
        let shown = Array(top.prefix(16))
        let half = (shown.count + 1) / 2
        return VStack(alignment: .leading, spacing: 12) {
            header(compact: false)
            HStack(alignment: .top, spacing: 28) {
                rankingGrid(Array(shown.prefix(half)), showsBars: true)
                rankingGrid(Array(shown.dropFirst(half)), showsBars: true, rankOffset: half)
            }
            Spacer(minLength: 0)
            Text("Moyenne pondérée des sondages des 28 derniers jours · Source : Wikipédia")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func header(compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(compact ? "France 27" : "France 27 · Présidentielle, 1er tour")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tint)
                .lineLimit(1)
                .widgetAccentable()
            Spacer(minLength: 4)
            Text(asOfText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func rankingGrid(_ standings: [Standing], showsBars: Bool, rankOffset: Int = 0) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(Array(standings.enumerated()), id: \.element.id) { index, standing in
                GridRow {
                    Text("\(index + 1 + rankOffset)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    ColorDot(color: standing.candidate.color)
                    Text(standing.candidate.shortName)
                        .font(.subheadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if showsBars {
                        WidgetBar(fraction: standing.average / maxValue, color: standing.candidate.color)
                    }
                    Text(standing.average.percentText)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .gridColumnAlignment(.trailing)
                    ChangeText(change: standing.change)
                        .gridColumnAlignment(.trailing)
                }
            }
        }
    }

    // MARK: - Lock Screen

    private var inline: some View {
        Text(top.prefix(2)
            .map { "\($0.candidate.shortName) \($0.average.roundedPercentText)" }
            .joined(separator: " · "))
    }

    private var circular: some View {
        let leader = top[0]
        return Gauge(value: min(leader.average, 50), in: 0...50) {
            Text(leader.candidate.shortName)
        } currentValueLabel: {
            Text(leader.average.formatted(.number.precision(.fractionLength(0))))
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(top.prefix(3).enumerated()), id: \.element.id) { index, standing in
                HStack(spacing: 4) {
                    Text("\(index + 1).")
                        .foregroundStyle(.secondary)
                    Text(standing.candidate.shortName)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(standing.average.roundedPercentText)
                        .fontWeight(.semibold)
                        .widgetAccentable()
                }
                .font(.system(size: 14).monospacedDigit())
            }
        }
    }
}

// MARK: - Pieces

private struct ColorDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .widgetAccentable()
    }
}

private struct WidgetBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(color)
                        .frame(width: fraction > 0 ? max(4, proxy.size.width * min(fraction, 1)) : 0)
                        .widgetAccentable()
                }
            }
            .frame(height: 6)
            .frame(minWidth: 40, maxWidth: .infinity)
    }
}

private struct ChangeText: View {
    let change: Double?

    var body: some View {
        if let change {
            let rounded = (change * 10).rounded() / 10
            Text(rounded == 0 ? "=" : rounded.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(rounded > 0 ? .green : rounded < 0 ? .red : .secondary)
        } else {
            Text("")
        }
    }
}
