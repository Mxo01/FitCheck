import SwiftUI

// MARK: - Glass surfaces

/// A capsule chip — category filters and composer shortcuts.
///
/// Both states go through the *same* layout and the same glass effect, only
/// tinted differently. An earlier version swapped `.buttonStyle(.glass)` for
/// `.plain` on selection, which changed the intrinsic size (the style adds its
/// own padding) and cross-faded two different shapes. Tinting one stable glass
/// surface keeps the geometry identical and lets the system animate the fill.
struct FilterChip: View {
    let label: String
    var isSelected: Bool = false
    var action: () -> Void

    @Environment(\.theme) private var theme
    /// 14pt at the default setting, scaled from the footnote style. `Font.system`
    /// has no `relativeTo:` initialiser — only `Font.custom` does — so a fixed
    /// size that has to grow is declared as a metric and passed in unchanged.
    @ScaledMetric(relativeTo: .footnote) private var labelSize: CGFloat = 14
    /// A chip has to hold its own word, so the 34pt capsule is a floor that
    /// grows with the label rather than a height that cuts it.
    @ScaledMetric(relativeTo: .footnote) private var minimumHeight: CGFloat = 34

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: labelSize, weight: .medium))
                .foregroundStyle(isSelected ? theme.accentForeground : theme.foreground)
                .padding(.horizontal, 15)
                .frame(minHeight: minimumHeight)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected
                ? .regular.tint(theme.accent).interactive()
                : .regular.interactive(),
            in: .capsule
        )
        .animation(.snappy(duration: 0.22), value: isSelected)
        // The tint alone carried the selection, so VoiceOver heard a list of
        // identical buttons.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Accent button

/// The solid, high-contrast primary action — "Style Me", "Skip",
/// "Add to Closet". Deliberately *not* glass: it needs to sit above the glass
/// layer as the one opaque anchor on screen.
struct AccentButton: View {
    let title: String
    var systemImage: String?
    /// A shorter literal slot for the caller that needs one — the wardrobe
    /// detail sheet's 50pt "Done". It is a floor, so a wrapped title still
    /// grows past it, and it is set in points by the caller: it does not
    /// scale. Everywhere else the scaled control height is the floor.
    var height: CGFloat?
    let action: () -> Void

    @Environment(\.theme) private var theme
    @ScaledControlHeight private var controlHeight
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17

    var body: some View {
        Button(action: action) {
            // The glyph and the title stay side by side, but only because the
            // height below is a floor: at the accessibility sizes the title
            // wraps to three lines and the button grows under it instead of
            // clipping. A fixed height cut the second line off.
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: labelSize, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: labelSize, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(theme.accentForeground)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height ?? controlHeight)
            .background(theme.accent, in: .rect(cornerRadius: Theme.Radius.button))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 6)
        }
        .buttonStyle(.plain)
    }
}

/// Secondary action rendered in glass — "Discard", "Show a partial look".
struct GlassButton: View {
    let title: String
    var systemImage: String?
    /// A shorter slot for the places a 52pt pair does not fit — the weather
    /// sheet's single control. It stays a floor, so the title can still wrap
    /// past it; where it is set, it is set in points and does not scale.
    var height: CGFloat?
    let action: () -> Void

    @Environment(\.theme) private var theme
    @ScaledControlHeight private var controlHeight
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 16

    var body: some View {
        Button(action: action) {
            // Same floor as `AccentButton`: the pair has to keep matching
            // heights, and both have to keep fitting their own title.
            HStack(spacing: 7) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: labelSize, weight: .medium))
                }
                Text(title)
                    .font(.system(size: labelSize, weight: .medium))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(theme.foreground)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height ?? controlHeight)
            .contentShape(.rect(cornerRadius: Theme.Radius.button))
        }
        // `.buttonStyle(.glass)` sizes itself: it pads whatever label it is
        // given and keeps that intrinsic height, so a height on the label came
        // out too tall and a height on the button left the capsule floating at
        // 34pt inside a 52pt slot. Applying the system glass effect directly —
        // as the chips, the weather pill and the selection toolbar all do —
        // keeps `.interactive()`'s press response while the geometry stays
        // ours, which is what lets this match the accent button above it.
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.button))
    }
}

// MARK: - Apple Intelligence affordance

/// The generate affordance, wherever it appears.
///
/// One component on purpose: the sparkle is the only thing left saying the
/// sentence is written on device, and it had already gone missing from the ask
/// bar while the composer kept it.
struct StyleMeButton: View {
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    /// "Style Me" is short, but its two words still need a taller capsule at
    /// the accessibility sizes than the 32pt one they sit in today.
    @ScaledMetric(relativeTo: .footnote) private var minimumHeight: CGFloat = 32
    /// 13.5pt at the default setting — between footnote's 13 and subheadline's
    /// 15, so the nearer of the two carries the scaling.
    @ScaledMetric(relativeTo: .footnote) private var labelSize: CGFloat = 13.5

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                SparkleMark(size: 13)
                Text(l("Style Me", table: "Common"))
                    .font(.system(size: labelSize, weight: .semibold))
            }
            .foregroundStyle(theme.accentForeground)
            .padding(.horizontal, 11)
            .frame(minHeight: minimumHeight)
            .background(theme.accent, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// The three-point sparkle mark that labels on-device intelligence.
struct SparkleMark: View {
    var size: CGFloat = 19

    var body: some View {
        Image(systemName: "sparkles")
            // A glyph, not type: it is drawn at a fixed size of its own and
            // the words beside it carry the meaning at every text size.
            .font(.system(size: size, weight: .medium)) // dynamic-type-ok: decorative glyph
            .foregroundStyle(Theme.sparkleGradient)
            // Decoration: every place the mark appears, the words beside it
            // already say what it means.
            .accessibilityHidden(true)
    }
}

// MARK: - Segmented control

/// The system segmented picker, tinted to the app's accent.
///
/// A hand-built version tracked the prototype's exact metrics but had to
/// re-create the glass thumb, and the rebuild kept going wrong: the thumb
/// blurred its own label, the shapes were not concentric, and the selection
/// was invisible in light mode. `Picker(.segmented)` carries the iOS 26
/// treatment already.
struct SegmentedControl<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.value) { option in
                Text(option.label).tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

// MARK: - Grouped list

/// An inset grouped container matching the prototype's 22pt-radius cards.
struct InsetCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    @ViewBuilder var content: Content

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) { content }
            .background(theme.card, in: .rect(cornerRadius: cornerRadius))
            .clipShape(.rect(cornerRadius: cornerRadius))
    }
}

/// A single 50pt row inside an `InsetCard`.
struct InsetRow<Trailing: View>: View {
    let title: String
    var titleColor: Color?
    var showsDivider: Bool = true
    @ViewBuilder var trailing: Trailing

    @Environment(\.theme) private var theme
    /// The row's 50pt resting height, as a floor: a title that wraps to two
    /// lines at the accessibility sizes needs more than the constant gives it.
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 50
    /// 17pt at the default setting, the size the row's title was already set
    /// in; it grows from `.body` with the rest of the body copy.
    @ScaledMetric(relativeTo: .body) private var titleSize: CGFloat = 17

    var body: some View {
        VStack(spacing: 0) {
            // Title and trailing control share the row down to the default
            // setting; past `xxLarge` the title is given the full width and
            // the control moves under it, because a switch beside an
            // accessibility-sized title leaves the title three characters
            // wide.
            ViewThatFits(in: .horizontal) {
                row(isStacked: false)
                row(isStacked: true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: minimumHeight)

            if showsDivider {
                Rectangle()
                    .fill(theme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
            }
        }
    }

    private func row(isStacked: Bool) -> some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 8) {
                    titleText
                    HStack { trailing }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 6) {
                    titleText
                    Spacer(minLength: 8)
                    trailing
                }
            }
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.system(size: titleSize))
            .foregroundStyle(titleColor ?? theme.foreground)
            .multilineTextAlignment(.leading)
    }
}

/// Uppercase section caption sitting above an `InsetCard`.
///
/// Uses `textCase` rather than uppercasing the string: the capitals are a
/// visual treatment, and baking them into the value makes VoiceOver spell out
/// "A-P-P-E-A-R-A-N-C-E" instead of reading the word.
struct SectionCaption: View {
    let text: String
    /// Optional glyph before the caption, to tell the sections apart at a
    /// glance now that the screen has no title above them.
    var symbol: String?

    @Environment(\.theme) private var theme
    /// The glyph column, wide enough for a 12pt symbol: it has to widen with
    /// the symbol or the caption's first word starts under a clipped icon.
    @ScaledMetric(relativeTo: .caption) private var symbolColumn: CGFloat = 15
    @ScaledMetric(relativeTo: .caption) private var symbolSize: CGFloat = 12
    /// 13pt at the default setting — the caption sits at footnote's size
    /// rather than caption's 12.
    @ScaledMetric(relativeTo: .footnote) private var captionSize: CGFloat = 13

    var body: some View {
        // Glyph and caption stay on one line: the caption wraps within the
        // remaining width, and the gutter above the cards is the one wide
        // enough at AX5 that it does not need to stack.
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(theme.foregroundSecondary)
                    // The glyph repeats the caption; leaving it in the
                    // accessibility tree makes VoiceOver announce the section
                    // twice.
                    .accessibilityHidden(true)
                    .frame(width: symbolColumn)
            }
            Text(text)
                .textCase(.uppercase)
                .font(.system(size: captionSize))
                .foregroundStyle(theme.foregroundSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 36)
        .padding(.bottom, 7)
    }
}

// MARK: - Sheets

enum SheetMetrics {
    /// Clears the drag indicator, which occupies roughly the first 20pt of a
    /// sheet. Content started under it otherwise.
    ///
    /// Deliberately not scaled: the indicator is the system's own affordance
    /// and keeps its size at every text size, so the clearance it needs is the
    /// same 30pt everywhere. What grows is the content under it, and that is
    /// what `fittedDetent` scrolls rather than answering with a bigger pad.
    static let topPadding: CGFloat = 30
    /// Small on purpose: a `.height` detent already reserves the home
    /// indicator's safe area below the content, so a generous pad here stacks
    /// on top of it and leaves the sheet looking bottom-heavy.
    static let bottomPadding: CGFloat = 8
    static let horizontalPadding: CGFloat = 20
}

// MARK: - Self-sizing sheets

/// Reports a view's laid-out height so a sheet's detent can match its content.
///
/// `presentationDetents` needs a number up front, and a guessed constant leaves
/// dead space whenever the content is shorter than the guess — the weather
/// sheet's unavailable state was half empty.
struct HeightReporter: ViewModifier {
    @Binding var height: CGFloat

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { measured in
            // Ignore the zero-height pass before layout settles.
            if measured > 0 { height = measured }
        }
    }
}

extension View {
    func reportingHeight(to height: Binding<CGFloat>) -> some View {
        modifier(HeightReporter(height: height))
    }

    /// Applies a detent that tracks the measured content height, with a floor
    /// so a mid-layout zero can never collapse the sheet.
    ///
    /// The measured height is the content's own; the detent adds the home
    /// indicator's safe area on top, which is what should fill the gap under
    /// the last row rather than extra padding inside the content.
    ///
    /// There is a ceiling as well as a floor. The height is measured from the
    /// content, so at the accessibility sizes it passes the screen — the detail
    /// sheet starts at 430 and the weather sheet at 320, and the text under
    /// those floors grows on top — and a `.height` detent taller than the
    /// screen has nothing left to scroll: the last row is cut off. Past a safe
    /// fraction of the available height the sheet presents `.large` instead,
    /// which scrolls, so the whole content stays reachable.
    ///
    /// The ceiling is a fraction rather than a fixed number because the height
    /// it has to fit inside is the device's own and varies far more than one
    /// constant can cover: an iPhone SE is 667pt tall and 375 in landscape, a
    /// Pro Max 956 and 440. `.large` is the screen minus its top inset, so 85%
    /// stays under it on every one of them, with room for the drag indicator
    /// and the home indicator.
    ///
    /// The `.large` arm *is* the scroll view, and that is the whole point of
    /// it. Content past the ceiling is taller than the space the sheet has, and
    /// a `.large` sheet only scrolls when its content can: a block sized by
    /// `.fixedSize` is not a `ScrollView`, so the overflow went to the sheet's
    /// bottom-anchored frame and the sheet clipped it off the *top* — which is
    /// exactly where the sheet's top padding sits, so at the extra-extra-extra-
    /// large setting the detail sheet's title was cut in half under the card's
    /// edge and its drag indicator disappeared. Wrapping the content in the
    /// scroll view the fallback promises puts the content back at the top, pad
    /// and all, and the reader scrolls the remainder instead of losing it.
    @ViewBuilder
    func fittedDetent(_ height: CGFloat, minimum: CGFloat = 160) -> some View {
        let fitted = FittedDetent.height(
            forContent: height,
            minimum: minimum,
            available: FittedDetent.availableHeight
        )
        if let fitted {
            // The height matches the content, so there is nothing to scroll and
            // no scroll view: this is the arm every default setting takes and
            // it renders exactly as it did before.
            presentationDetents([.height(fitted)])
        } else {
            ScrollView { self }
                .scrollIndicators(.hidden)
                // A sheet just past the ceiling can still be shorter than
                // `.large` gives it; bouncing an already-fitting sheet reads as
                // a bug, so the scroll view only moves when there is more.
                .scrollBounceBehavior(.basedOnSize)
                .presentationDetents([.large])
        }
    }
}

/// Where a content-fitted sheet stops fitting its content.
enum FittedDetent {
    /// 85% of the screen: see `fittedDetent` for why it is a fraction.
    static let ceilingFraction: CGFloat = 0.85

    /// The height to present, or `nil` for `.large`.
    ///
    /// Pure, with the available height passed in, so the ceiling is decided
    /// without a screen: the view modifier reads the scene and calls this.
    /// A non-positive `available` — a scene that has not laid out yet — counts
    /// as "fits", the answer that cannot clip.
    static func height(
        forContent content: CGFloat,
        minimum: CGFloat,
        available: CGFloat
    ) -> CGFloat? {
        let fitted = max(content, minimum)
        guard available > 0 else { return fitted }
        return fitted <= available * ceilingFraction ? fitted : nil
    }

    /// The height of the screen the sheet is presented in, in points.
    ///
    /// The screen rather than the sheet's own geometry: a `GeometryReader` on
    /// the content reports the size the current detent gives it, which is the
    /// value this ceiling is deciding — asking it would be circular.
    @MainActor
    static var availableHeight: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.screen.bounds.height ?? 0
    }
}

/// Small footnote under a section, used for the privacy notes.
struct SectionFootnote: View {
    let text: String
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .footnote) private var textSize: CGFloat = 13

    var body: some View {
        Text(text)
            .font(.system(size: textSize))
            .lineSpacing(1.5)
            .foregroundStyle(theme.foregroundTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.top, 7)
    }
}
