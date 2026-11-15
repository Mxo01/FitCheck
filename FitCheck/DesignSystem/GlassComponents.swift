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

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? theme.accentForeground : theme.foreground)
                .padding(.horizontal, 15)
                .frame(height: 34)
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
    }
}

// MARK: - Accent button

/// The solid, high-contrast primary action — "Style Me", "Skip",
/// "Add to Closet". Deliberately *not* glass: it needs to sit above the glass
/// layer as the one opaque anchor on screen.
struct AccentButton: View {
    let title: String
    var systemImage: String?
    var height: CGFloat = Theme.controlHeight
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 17, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(theme.accentForeground)
            .frame(maxWidth: .infinity)
            .frame(height: height)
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
    var height: CGFloat = Theme.controlHeight
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 16, weight: .medium))
            }
            .foregroundStyle(theme.foreground)
            .frame(maxWidth: .infinity)
            .frame(height: height)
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

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                SparkleMark(size: 13)
                Text(l("Style Me", table: "Common"))
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(theme.accentForeground)
            .padding(.horizontal, 11)
            .frame(height: 32)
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
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Theme.sparkleGradient)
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(titleColor ?? theme.foreground)
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)

            if showsDivider {
                Rectangle()
                    .fill(theme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
            }
        }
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

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.foregroundSecondary)
                    // The glyph repeats the caption; leaving it in the
                    // accessibility tree makes VoiceOver announce the section
                    // twice.
                    .accessibilityHidden(true)
                    .frame(width: 15)
            }
            Text(text)
                .textCase(.uppercase)
                .font(.system(size: 13))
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
    func fittedDetent(_ height: CGFloat, minimum: CGFloat = 160) -> some View {
        presentationDetents([.height(max(height, minimum))])
    }
}

/// Small footnote under a section, used for the privacy notes.
struct SectionFootnote: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .lineSpacing(1.5)
            .foregroundStyle(theme.foregroundTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.top, 7)
    }
}
