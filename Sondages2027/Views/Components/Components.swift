import SwiftUI

/// Rounded container used to group content on the home page.
struct Card<Content: View>: View {
    var title: String?
    /// Stretch to the height offered (e.g. to match the tallest card in a row) instead of hugging
    /// the content.
    var fillsHeight = false
    /// `false` for a flat group with no shadow, for cards inside a sheet (see `CardPage.isSheet`).
    var raised = true
    @ViewBuilder var content: Content

    /// Inner padding on every side.
    static var padding: CGFloat { 16 }
    /// Space between the title and each piece of content.
    static var spacing: CGFloat { 12 }
    /// Outer corner radius.
    static var cornerRadius: CGFloat { 20 }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .modifier(CardBackground(raised: raised, cornerRadius: Self.cornerRadius))
    }
}

/// A card's raised look (`cardStyle`), or a flat fill like a grouped list's section.
private struct CardBackground: ViewModifier {
    let raised: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if raised {
            content.cardStyle(cornerRadius: cornerRadius)
        } else {
            content.background(
                Color(.tertiarySystemFill),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        }
    }
}

/// Leaderboard row: color dot, name, party, average and change.
struct StandingRow: View {
    let standing: Standing

    /// Half the name's cap height: lifts the dot from the baseline to the middle of the name.
    @ScaledMetric(relativeTo: .body) private var dotLift: CGFloat = 6

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(standing.candidate.color)
                .frame(width: 6, height: 6)  // same size as the timeline dots
                // Centred on the name's line rather than on the name and party together.
                .alignmentGuide(.firstTextBaseline) { $0.height / 2 + dotLift }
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

/// "+1,2 pt" change indicator, green up, red down.
struct ChangeLabel: View {
    let change: Double

    private var rounded: Double { (change * 10).rounded() / 10 }

    var body: some View {
        // Just the signed number ("+0,7 pt", "-1,5 pt"), coloured; no arrow.
        Text(rounded == 0 ? "=" : rounded.signedPointsText)
            .font(.caption.monospacedDigit())
            .foregroundStyle(color)
    }

    private var color: Color {
        rounded > 0 ? .green : rounded < 0 ? .red : .secondary
    }
}

/// Vertical timeline: a dot per event on the left, joined by rounded line segments, the date and
/// text on the right. Events are shown in the order given (newest first on the home page); the
/// newest dot is highlighted.
///
/// Shows the first `collapsedCount` events. When there are more, the last row expands the
/// timeline to all of them, and collapses it again.
struct CampaignTimeline: View {
    let events: [CampaignEvent]
    var collapsedCount: Int = .max

    @State private var isExpanded = false

    private var canExpand: Bool { events.count > collapsedCount }

    /// A timing curve rather than a spring: it lands exactly on its end value. A spring stops
    /// short and snaps the rest, which over the hidden rows' height (over 1,000 pt) showed as a
    /// jump at the end of the collapse. Fast at first, then a long, gentle landing.
    private static let revealAnimation = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.5)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Every event is always laid out; `RevealStack` only shows the first rows' height when
            // collapsed. Expanding reveals the rest from the top down and collapsing hides it
            // again, behind a soft edge while it moves.
            RevealStack(visibleCount: canExpand ? collapsedCount : events.count, progress: isExpanded ? 1 : 0) {
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    TimelineRow(marker: .dot(highlighted: index == 0), next: nextMarker(after: index)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.date.shortDayMonthYearText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(index == 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            Text(event.text)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityHidden(canExpand && !isExpanded && index >= collapsedCount)
                }
            }
            .modifier(RevealEdge(progress: isExpanded ? 1 : 0))

            if canExpand {
                Button {
                    withAnimation(Self.revealAnimation) { isExpanded.toggle() }
                } label: {
                    TimelineRow(marker: .toggle(expanded: isExpanded), next: nil) {
                        Text(isExpanded ? "Réduire" : "Tout afficher · \(events.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .contentTransition(.identity)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // No animation of its own: it sits under the timeline, whose height already
                // animates frame by frame, so it tracks the revealing edge exactly instead of
                // sliding separately over the events (and swaps its label and chevron at once).
                .transaction { $0.animation = nil }
            }
        }
    }

    /// The marker the line after event `index` runs down to.
    private func nextMarker(after index: Int) -> TimelineMarker? {
        let isLastShown = isExpanded || !canExpand ? index == events.count - 1 : index == collapsedCount - 1
        if isLastShown { return canExpand ? .toggle(expanded: isExpanded) : nil }
        return .dot(highlighted: false)
    }
}

/// Stacks rows vertically but is only as tall as its first `visibleCount` rows when `progress` is
/// 0, and as all of them at 1. `progress` animates, so (clipped) it reveals or hides the rest.
/// Heights are computed in the layout pass itself, so there is no measure-then-resize loop.
private struct RevealStack: Layout {
    var visibleCount: Int
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func heights(_ subviews: Subviews, width: CGFloat?) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width
        let rows = heights(subviews, width: width)
        let collapsed = rows.prefix(visibleCount).reduce(0, +)
        let full = rows.reduce(0, +)
        let measuredWidth = width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: measuredWidth, height: collapsed + (full - collapsed) * progress)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for subview in subviews {
            let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }
}

/// Clips the `RevealStack` at its bottom edge only (the sides and top stay open so the newest dot's
/// pulse isn't cut off). While the stack expands or collapses, that edge fades the rows out over
/// its last few points instead of cutting them sharply; at rest it is a plain edge, so the last
/// row shown isn't faded.
private struct RevealEdge: ViewModifier, @MainActor Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let fadeHeight: CGFloat = 48

    func body(content: Content) -> some View {
        // 0 at rest, full strength once a tenth of the way in either direction.
        let strength = min(1, 10 * min(progress, 1 - progress))
        content.mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(
                    colors: [.black, .black.opacity(1 - strength)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: Self.fadeHeight)
            }
            .padding(.horizontal, -Card<EmptyView>.padding)
            .padding(.top, -Card<EmptyView>.padding)
        }
    }
}

/// A ring that grows out of the newest event's dot and fades, over and over, like a "live" light.
/// Turned off when the user has asked for reduced motion.
private struct PulseRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One pulse: grow and fade out, then start again from the dot.
    private static let period: TimeInterval = 1.6

    var body: some View {
        if !reduceMotion {
            // Computed from the clock rather than animated: an animation would also catch the
            // dot's own moves (a page settling into its layout as it opens) and slide the ring
            // across the screen after it.
            TimelineView(.animation) { context in
                let elapsed = context.date.timeIntervalSinceReferenceDate
                let progress = elapsed.truncatingRemainder(dividingBy: Self.period) / Self.period
                let eased = 1 - (1 - progress) * (1 - progress)  // ease out
                Circle()
                    .fill(.tint)
                    .scaleEffect(1 + 2 * eased)
                    .opacity(0.5 * (1 - eased))
            }
            .allowsHitTesting(false)
        }
    }
}

/// A list of items on a timeline rail (like the campaign timeline) where each item opens a page:
/// a dot per item joined by a line, the item's date on the first line, its content below and a
/// chevron on the right. `highlightsFirst` makes the first dot the blue, pulsing "latest" one.
struct LinkedTimeline<Item: Identifiable & Hashable, Content: View>: View {
    let items: [Item]
    var highlightsFirst = false
    /// The line carries on below the last item (the list continues elsewhere, e.g. a preview).
    var continuesBelow = false
    let date: (Item) -> String
    /// Optional value shown just before the chevron, centred vertically with it.
    var accessory: ((Item) -> AnyView)? = nil
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let isLatest = highlightsFirst && index == 0
                NavigationLink(value: item) {
                    TimelineRow(
                        marker: .dot(highlighted: isLatest),
                        next: index < items.count - 1 ? .dot(highlighted: false) : (continuesBelow ? .continuation : nil)
                    ) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(date(item))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(isLatest ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                content(item)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            accessory?(item)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// What sits on a timeline row's rail.
enum TimelineMarker {
    case dot(highlighted: Bool)
    /// The expand/collapse row: a chevron instead of a dot.
    case toggle(expanded: Bool)
    /// No marker: the line runs on through the card's spacing to the next element (e.g. the
    /// divider above a "see all" row), showing the list continues.
    case continuation

    var size: CGFloat {
        switch self {
        case .dot: 6
        case .toggle: 10
        case .continuation: 0
        }
    }
}

struct TimelineRow<Content: View>: View {
    let marker: TimelineMarker
    /// The row below, if any: the line runs down to its marker.
    let next: TimelineMarker?
    @ViewBuilder var content: Content

    /// Re-render when the text size changes so the marker follows the first line.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let railWidth: CGFloat = 10
    /// Space between a marker and the line on each side.
    private let gap: CGFloat = 4

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Color.clear.frame(height: markerTop(marker))
                markerView
                // One rounded segment from just below this marker to just above the next one: it
                // overflows the row by the next row's marker offset (all rows share the same font).
                // None on the last row, so the rail doesn't make it taller than its text.
                if let next {
                    connector
                        .padding(.top, gap)
                        .padding(.bottom, -(markerTop(next) - gap))
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .frame(width: railWidth)

            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, next == nil ? 0 : 18)
        }
        // Lets the rail stretch to the height of the text next to it.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    /// Top of a marker, so that its centre sits on the middle of the first line's digits: the
    /// caption font's baseline minus half its cap height, measured from the top of the line.
    private func markerTop(_ marker: TimelineMarker) -> CGFloat {
        // The line overflows the row by `markerTop - gap`: for a continuation, exactly the card's
        // spacing, so it reaches the next element's edge.
        if case .continuation = marker { return gap + Card<EmptyView>.spacing }
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        let digitsCenter = font.ascender - font.capHeight / 2
        return max(0, digitsCenter - marker.size / 2)
    }

    private var connector: some View {
        Capsule()
            .fill(.quaternary.opacity(0.6))
            .frame(width: 1)
    }

    @ViewBuilder
    private var markerView: some View {
        switch marker {
        case .dot(let highlighted):
            Circle()
                .fill(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiaryLabel)))
                .frame(width: marker.size, height: marker.size)
                .background {
                    if highlighted { PulseRing() }
                }
        case .continuation:
            EmptyView()
        case .toggle(let expanded):
            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .contentTransition(.identity)
                .frame(width: marker.size, height: marker.size)
        }
    }
}

/// A scrolling page of cards on the app background. Every screen uses it, instead of grouped
/// lists, so all screens share the home page's card style.
struct CardPage<Content: View>: View {
    /// Optional page title, drawn at the top of the content (see `PageTitle`).
    var title: String?
    /// In a sheet: no app background (and its blue glow), so the system's sheet background shows.
    var isSheet = false
    @ViewBuilder var content: Content

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var sidebarInset: CGFloat = 0
    @State private var size: CGSize = .zero

    /// Same rule as the home page: regular width (unfolded Duo, iPad) or wider than 700 pt
    /// (landscape), so margins, titles and cards line up across pages in every mode.
    private var isWide: Bool { horizontalSizeClass == .regular || size.width >= 700 }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppLayout.cardSpacing) {
                if let title { PageTitle(title) }
                content
            }
            .padding(.vertical)
            .padding(.horizontal, AppLayout.horizontalMargin(isWide: isWide, size: size))
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        // The scroll area is inset by the sidebar balancing below; without this, content that
        // reaches past the margins (the poll carousel's neighbouring cards) would be cut at that
        // inset instead of running to the screen edge.
        .scrollClipDisabled()
        // Outside the scroll view, so the scroll area (and its refresh wheel) is centred too.
        .balancingSidebar(sidebarInset, enabled: isWide)
        .measuringSidebarInset { sidebarInset = $0 }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .background { if !isSheet { AppBackground() } }
        .modifier(PageTitleModifier(title: title))
    }
}

/// A page's large title, drawn in the content instead of by the navigation bar so it lines up
/// with the cards' contents in every mode (the system large title sits at the standard screen
/// margin, which doesn't match the cards' margins and padding).
struct PageTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        PageHeader {
            Text(text)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The top of a page, above its first card: lined up with the cards' contents and always at least
/// the same height (a large title, or a title with a line under it), so the first card starts at
/// the same height on every page. Scales with the text size; grows if a long title wraps.
struct PageHeader<Content: View>: View {
    @ViewBuilder var content: Content
    @ScaledMetric(relativeTo: .largeTitle) private var minHeight: CGFloat = 52

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .padding(.horizontal, Card<EmptyView>.padding)
    }
}

/// A section's title above its card rather than inside it, lined up with the card's contents,
/// with an optional control on the right (the chart's period menu). The space above it groups it
/// with its own card rather than the one before.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, Card<EmptyView>.padding)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }
}

/// A card with its title above it (see `SectionHeader`), as on the home, candidate and poll list
/// pages.
struct CardSection<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    init(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppLayout.cardSpacing) {
            SectionHeader(title) { trailing }
            Card { content }
        }
    }
}

/// Pages with an in-content title get a title-less bar (see `hidingNavigationTitle`).
private struct PageTitleModifier: ViewModifier {
    let title: String?

    func body(content: Content) -> some View {
        if title != nil {
            content.hidingNavigationTitle()
        } else {
            content
        }
    }
}

/// Rows inside a card, separated by dividers, like a list section.
struct RowStack<Content: View>: View {
    /// Last thing in its card: drops the last row's bottom padding so the card's own padding alone
    /// ends it, the same as on the sides.
    var endsCard = false
    /// First thing in a card with no title: drops the first row's top padding, likewise.
    var startsCard = false
    @ViewBuilder var content: Content

    private let rowPadding: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows.indices, id: \.self) { index in
                    if index > 0 { Divider() }
                    rows[index]
                        .padding(.vertical, rowPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.bottom, endsCard ? -rowPadding : 0)
        .padding(.top, startsCard ? -rowPadding : 0)
    }
}

/// A row that opens a web page: label, optional value and an outward arrow, in the text colour
/// rather than the tint.
struct LinkRow: View {
    let label: String
    let value: String?
    let url: URL

    init(_ label: String, value: String? = nil, url: URL) {
        self.label = label
        self.value = value
        self.url = url
    }

    var body: some View {
        Link(destination: url) {
            HStack {
                if let value {
                    DetailRow(label, value: value)
                } else {
                    Text(label)
                    Spacer(minLength: 0)
                }
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
    }
}

/// "Label ······ value" row.
struct DetailRow: View {
    let label: String
    let value: String
    /// Value on its own line under the label, using the full width: for long values.
    let stacked: Bool

    init(_ label: String, value: String, stacked: Bool = false) {
        self.label = label
        self.value = value
        self.stacked = stacked
    }

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                    Text(value)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(label)
                    Spacer(minLength: 0)
                    Text(value)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
