import SwiftUI
import UIKit

/// App-wide colors. In dark mode the background is a very dark grey rather than pure black, and each
/// card's shadow draws a thin white outline around it. The dark greys lean slightly towards the
/// accent blue (the hue of the background glow), so the whole palette feels of a piece.
extension Color {
    /// Behind every screen.
    static let appBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.082, blue: 0.098, alpha: 1)  // #13151A, darker, tinted blue
            : .systemGroupedBackground
    })

    /// Cards, a step lighter than the background and slightly see-through, so the background's
    /// blue glow tints the cards it sits behind.
    static let cardBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.133, green: 0.145, blue: 0.169, alpha: 0.78)  // #22252B, tinted blue
            : UIColor.white.withAlphaComponent(0.8)
    })

    /// Shadow color at one opacity in light mode and another in dark mode. A very dark blue-grey
    /// rather than pure black, so shadows read as softer shade instead of grey smudges.
    static func shadow(light: CGFloat, dark: CGFloat) -> Color {
        Color(UIColor { traits in
            UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

/// One layer of a card's shadow, like a CSS `box-shadow`: a copy of the card's shape grown by
/// `spread`, blurred by `blur` and moved down by `y`.
struct ShadowLayer {
    let color: Color
    var spread: CGFloat = 0
    var blur: CGFloat = 0
    var y: CGFloat = 0
}

/// A realistic card shadow, built from layers (after Tobias Ahlin's "layered box-shadows" and
/// Josh Comeau's "Designing beautiful shadows").
///
/// One blurred shadow looks flat. Real shadows are dark and sharp where an object nearly
/// touches the surface, and get wider, lighter and softer further out. Stacking faint layers,
/// each with double the offset and blur of the one before, recreates that falloff. All layers
/// fall straight down, as if lit from above, and the first is a sharp 0.5 pt ring that reads as
/// the card's border.
enum CardShadow {
    /// Drawn bottom to top: the depth layers, then the border on top so it stays crisp.
    static let layers: [ShadowLayer] = depth + [border]

    /// Sharp 0.5 pt ring around the edge (no blur, no offset): white in dark mode, faint grey in
    /// light mode.
    static let border = ShadowLayer(
        color: Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.18)
                : UIColor.black.withAlphaComponent(0.1)
        }),
        spread: 0.5
    )

    /// Offset and blur double at each step (SwiftUI's blur radius is about half a CSS blur).
    /// Dark mode needs stronger layers to show against a dark background.
    static let depth: [ShadowLayer] = [
        ShadowLayer(color: .shadow(light: 0.045, dark: 0.14), blur: 1, y: 1),
        ShadowLayer(color: .shadow(light: 0.04, dark: 0.12), blur: 2, y: 2),
        ShadowLayer(color: .shadow(light: 0.035, dark: 0.10), blur: 4, y: 4),
        ShadowLayer(color: .shadow(light: 0.03, dark: 0.08), blur: 8, y: 8),
    ]
}

extension View {
    /// Card look: rounded and filled, on a layered shadow (see `CardShadow`).
    func cardStyle(cornerRadius: CGFloat = 20) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            ZStack {
                // Each layer is its own copy of the shape, drawn by hand rather than with
                // `.shadow`: SwiftUI's shadow has no spread (so a sharp border ring would be hidden
                // under the card), and chained `.shadow` modifiers each shadow the ones before.
                ZStack {
                    ForEach(CardShadow.layers.indices, id: \.self) { index in
                        let layer = CardShadow.layers[index]
                        shape
                            .inset(by: -layer.spread)
                            .fill(layer.color)
                            .blur(radius: layer.blur)
                            .offset(y: layer.y)
                    }
                }
                // The card is see-through, so cut its own shape out of the shadow layers: only
                // what falls outside the card shows, and the card's middle shows the background.
                .mask {
                    Rectangle()
                        .padding(-40)
                        .overlay { shape.blendMode(.destinationOut) }
                        .compositingGroup()
                }
                shape.fill(Color.cardBackground)
            }
        }
    }
}

/// Light or dark mode, chosen in the app (saved with `@AppStorage(Appearance.storageKey)`).
enum Appearance: String, CaseIterable, Identifiable {
    /// Follows the phone's setting.
    case system
    case light
    case dark

    static let storageKey = "appearance"

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Automatique"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// For `.preferredColorScheme`: nil follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Background of every screen: the app background with a very faint blue glow from the top-left
/// corner. It stays put while the content scrolls.
struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Color.appBackground
            .overlay {
                RadialGradient(
                    colors: [Color.accentColor.opacity(colorScheme == .dark ? 0.08 : 0.04), .clear],  // same blue as the accent
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 520
                )
            }
            .ignoresSafeArea()
    }
}

/// Page margins: the standard 16 pt on the folded iPhone Duo (compact width), more room on the
/// unfolded inner display, iPad and landscape (regular width).
enum AppLayout {
    static let compactMargin: CGFloat = 16
    static let wideMargin: CGFloat = 80
}

extension View {
    /// When `enabled`, pads the leading edge by however much wider the trailing safe area is (the
    /// iPhone Duo's toolbar sidebar), so content looks centred on the whole screen rather than in
    /// the space left of the sidebar. Apply to the scroll view itself; `inset` comes from
    /// `measuringSidebarInset` on the scroll view itself (measured outside, so no layout loop).
    func balancingSidebar(_ inset: CGFloat, enabled: Bool) -> some View {
        padding(.leading, enabled ? inset : 0)
    }

    /// Reports how much wider the trailing safe area is than the leading one, capped at 100 pt (a
    /// toolbar sidebar is about 70 pt): an unexpectedly large inset must never squeeze the page.
    func measuringSidebarInset(_ action: @escaping (CGFloat) -> Void) -> some View {
        onGeometryChange(for: CGFloat.self) {
            min(100, max(0, $0.safeAreaInsets.trailing - $0.safeAreaInsets.leading))
        } action: { action($0) }
    }
}

extension View {
    /// For pages that draw their own title in the content: an inline bar with no title. No
    /// `navigationTitle` is set at all, because iOS can bring a set title back into the bar while
    /// scrolling, over the page's own title. The in-content title is VoiceOver's header.
    func hidingNavigationTitle() -> some View {
        navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
    }
}

extension View {
    /// Keeps the scroll view's pull-to-refresh wheel behind the page content, so the title and
    /// cards always pass over it (e.g. as the page springs back after a pull) instead of the
    /// wheel being drawn on top of them. Apply to content inside the refreshable scroll view.
    func refreshWheelBehindContent() -> some View {
        background(RefreshWheelBehindContent())
    }
}

/// An invisible view that finds its enclosing scroll view's refresh control and moves its layer
/// behind the scroll view's other subviews. SwiftUI doesn't expose the control, hence UIKit.
private struct RefreshWheelBehindContent: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) { view.apply() }

    final class Finder: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isHidden = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // The refresh control is attached after the first layout pass.
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView, let control = scrollView.refreshControl {
                    control.layer.zPosition = -1
                    return
                }
                view = current.superview
            }
        }
    }
}

/// The soft glow drawn around chart lines, bars and coloured dots: a faint shadow in the mark's own
/// colour, a little stronger in dark mode where it shows best.
enum Glow {
    static let radius: CGFloat = 3

    static func color(_ color: Color, scheme: ColorScheme) -> Color {
        color.opacity(scheme == .dark ? 0.55 : 0.35)
    }
}

extension View {
    /// Adds the app's subtle glow (see `Glow`) in `color` around this view.
    func glow(_ color: Color, radius: CGFloat = Glow.radius) -> some View {
        modifier(GlowModifier(color: color, radius: radius))
    }
}

private struct GlowModifier: ViewModifier {
    let color: Color
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.shadow(color: Glow.color(color, scheme: colorScheme), radius: radius)
    }
}
