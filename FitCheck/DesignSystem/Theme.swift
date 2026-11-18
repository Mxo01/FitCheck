import SwiftUI

/// Colour tokens ported from the Claude Design prototype.
///
/// The prototype drives everything off CSS custom properties that it swaps
/// wholesale for the dark palette. Here each token resolves against the
/// environment's `colorScheme`, so a single `Theme` value serves both.
struct Theme {
    let colorScheme: ColorScheme

    private var isDark: Bool { colorScheme == .dark }

    // MARK: Surfaces

    /// Full-screen background wash.
    var background: LinearGradient {
        LinearGradient(
            stops: isDark
                ? [.init(color: Color(hex: 0x17171A), location: 0),
                   .init(color: Color(hex: 0x101012), location: 0.45),
                   .init(color: Color(hex: 0x08080A), location: 1)]
                : [.init(color: Color(hex: 0xF8F8FB), location: 0),
                   .init(color: Color(hex: 0xF1F1F6), location: 0.45),
                   .init(color: Color(hex: 0xE9E9F2), location: 1)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// The outfit collage backdrop — a subtly angled wash.
    var stage: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color(hex: 0x242428), Color(hex: 0x1C1C20), Color(hex: 0x17171B)]
                : [Color(hex: 0xFFFFFF), Color(hex: 0xF4F5FA), Color(hex: 0xEFF1F8)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var card: Color { isDark ? Color(hex: 0x1C1C1E) : .white }
    var cardSecondary: Color { isDark ? Color(hex: 0x141416) : Color(hex: 0xF7F7FA) }
    var tile: Color { isDark ? Color(hex: 0x26262A) : Color(hex: 0xF6F6F9) }
    var cardBorder: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05) }

    // MARK: Content

    var foreground: Color { isDark ? .white : Color(hex: 0x0B0B0F) }
    var foregroundSecondary: Color {
        isDark ? Color(hex: 0xEBEBF5).opacity(0.6) : Color(hex: 0x3C3C43).opacity(0.6)
    }
    var foregroundTertiary: Color {
        isDark ? Color(hex: 0xEBEBF5).opacity(0.35) : Color(hex: 0x3C3C43).opacity(0.45)
    }

    var separator: Color {
        isDark ? Color(hex: 0x545458).opacity(0.55) : Color(hex: 0x3C3C43).opacity(0.1)
    }
    var fill: Color {
        Color(hex: 0x767680).opacity(isDark ? 0.28 : 0.12)
    }

    // MARK: Accent

    /// Inverted accent — near-black in light, near-white in dark.
    var accent: Color { isDark ? Color(hex: 0xF5F5F7) : Color(hex: 0x0B0B0F) }
    var accentForeground: Color { isDark ? Color(hex: 0x0B0B0F) : .white }

    // MARK: Fixed semantic colours

    /// These stay constant across schemes — they read as iOS system colours.
    static let blue = Color(hex: 0x0A84FF)
    static let green = Color(hex: 0x34C759)
    static let orange = Color(hex: 0xFF9F0A)
    static let red = Color(hex: 0xFF3B30)
    static let pink = Color(hex: 0xFF375F)
    static let greenDeep = Color(hex: 0x1B6E31)

    /// The two greys of `Checkerboard`, the ground a cut-out is read against.
    ///
    /// Fixed across schemes on purpose, and mid-tone on purpose: the review
    /// preview used to draw the cut-out over `stage`, and in dark mode that
    /// near-black made a black garment indistinguishable from a cut-out that
    /// had failed. A light ground would fail the same way on a white one, so
    /// both extremes have to stay readable and neither scheme can own the
    /// answer.
    static let checkerLight = Color(hex: 0x9C9CA4)
    static let checkerDark = Color(hex: 0x8A8A92)

    // MARK: Metrics

    /// Action buttons always appear in pairs — an accent button with a glass
    /// one under or beside it — so both take their height from here rather
    /// than each carrying its own default. They drifted apart once already.
    ///
    /// This is the *default* height. A control that has to hold a label takes
    /// `ScaledControlHeight` below instead, so it grows with the wearer's text
    /// size rather than clipping a wrapped title at the accessibility sizes.
    static let controlHeight: CGFloat = 52

    /// The outfit collage tile's resting height. A floor: the name and the
    /// category inside it grow, so `OutfitCollage` declares
    /// `@ScaledMetric(relativeTo: .caption)` over this number and the tile
    /// grows under them.
    static let collageTile: CGFloat = 105

    /// The saved-look row's 2×2 collage width — the small sibling of
    /// `collageTile`, drawn beside a name and a piece count instead of alone in
    /// a card. A floor like the tile above, and on the same `.caption` basis:
    /// `SavedOutfitRow` declares `@ScaledMetric(relativeTo: .caption)` over it,
    /// so the block grows with the words around it rather than leaving them a
    /// narrow column.
    static let savedCollageWidth: CGFloat = 96

    /// The action row that pairs an accent and a glass button. Declared here
    /// once so the pair keeps matching heights; each row that draws it scales
    /// it itself, never by passing a scaled number down.
    static let actionRowHeight: CGFloat = 68

    /// The smallest comfortable target for a control that is only a glyph or a
    /// short word — icon-only toolbar actions, the closet's chips. A view that
    /// is shorter than this at the default setting frames itself to it as a
    /// *floor*, scaled from `.body` like the labels it sits beside.
    static let minHitArea: CGFloat = 44

    // MARK: Corner radii

    /// What is left of a larger set. The rest described shapes this app no
    /// longer draws itself — the tab bar, the segmented control and the
    /// grid/list toggle are all system controls now, and they pick their own
    /// radii.
    enum Radius {
        /// Primary and secondary action buttons, which must agree: an accent
        /// button and the glass button under it read as one pair.
        static let button: CGFloat = 16
    }

    /// The Apple Intelligence sheen, used to rim the generated look and the
    /// card that composes it.
    ///
    /// Three adjacent hues, pink through violet to blue. An earlier version
    /// carried mint and peach as well, and a full spectrum on a small surface
    /// stops reading as a sheen and starts reading as a rainbow — the thing
    /// this is meant to signal is provenance, not decoration.
    ///
    /// There was a second, stronger variant alongside this one. Both call
    /// sites asked for this one, so the other was a palette entry nobody
    /// could see.
    static let aiGradient = LinearGradient(
        colors: [Color(hex: 0xFFD2E4), Color(hex: 0xDCCEFF), Color(hex: 0xC9E4FF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Two stops rather than three: the mark is 13pt on the Style Me button,
    /// and at that size a third hue only muddies it. Kept mid-tone because it
    /// sits on the accent colour, which is black in light mode and white in
    /// dark — a pale gradient would vanish against the second one.
    static let sparkleGradient = LinearGradient(
        colors: [Color(hex: 0xC9A2FF), Color(hex: 0x8FC4FF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Scaled metrics

/// `Theme.controlHeight` once the wearer's text size is taken into account.
///
/// The constant above is right for a shape and wrong for a control that holds
/// text: at the accessibility sizes a 52pt button clips the second line of its
/// own title. Components that size a control read this instead —
/// `@ScaledControlHeight private var controlHeight` — which resolves to 52 at
/// the default setting, so nothing moves there, and scales from `.body`, the
/// style those controls' labels use.
///
/// It is a `DynamicProperty` rather than a function so the value is read where
/// SwiftUI already tracks the environment, and it is the reason consumers in
/// other folders do not each need their own `@ScaledMetric` literal:
/// `@ScaledControlHeight private var controlHeight`.
@propertyWrapper
struct ScaledControlHeight: DynamicProperty {
    @ScaledMetric(relativeTo: .body) private var height = Theme.controlHeight

    init() {}

    var wrappedValue: CGFloat { height }
}

// MARK: - Environment

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(colorScheme: .light)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Helpers

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// The repeating diagonal hatch the prototype uses wherever a cut-out PNG
/// would sit. Real garment images replace this once the closet has photos.
struct HatchPattern: View {
    let color: Color
    var spacing: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let diagonal = size.width + size.height
            var offset: CGFloat = -size.height
            while offset < diagonal {
                var path = Path()
                path.move(to: CGPoint(x: offset, y: 0))
                path.addLine(to: CGPoint(x: offset + size.height, y: size.height))
                context.stroke(path, with: .color(color), lineWidth: spacing)
                offset += spacing * 2
            }
        }
        .allowsHitTesting(false)
    }
}

/// The mid-tone check a cut-out is drawn on.
///
/// A cut-out carries transparency where the background was, so the ground
/// behind it is what the garment's outline is read against. The review preview
/// used to put it on `stage`, and in dark mode a near-black wash swallowed a
/// black garment whole. One flat light ground would lose a white one the same
/// way, so the ground alternates between two greys and the edge of a garment
/// close to either still shows. Both greys stay fixed across schemes: the
/// whole point is that the garment's own colour is what varies.
///
/// Decorative and untouchable — nothing in it is sized for text, so the cell
/// stays a fixed measure rather than a scaled one.
struct Checkerboard: View {
    var light: Color = Theme.checkerLight
    var dark: Color = Theme.checkerDark
    var cell: CGFloat = 14

    var body: some View {
        Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(light)
            )

            let columns = Int((size.width / cell).rounded(.up))
            let rows = Int((size.height / cell).rounded(.up))
            var squares = Path()
            for row in 0 ..< rows {
                for column in 0 ..< columns where (row + column).isMultiple(of: 2) {
                    squares.addRect(
                        CGRect(
                            x: CGFloat(column) * cell,
                            y: CGFloat(row) * cell,
                            width: cell,
                            height: cell
                        )
                    )
                }
            }
            context.fill(squares, with: .color(dark))
        }
        .allowsHitTesting(false)
    }
}
