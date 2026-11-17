import SwiftUI

/// The empty state: nothing generated yet. Explains what to do, offers eight
/// examples that only fill the field, and anchors on the Apple Intelligence
/// "Style Me" button — one action, the button.
struct ComposerView: View {
    @FocusState.Binding var isFocused: Bool
    let onGenerate: (String?) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// How tall the scroll view actually is, so the anchored layout still
    /// centres itself on a screen with room to spare.
    @State private var viewportHeight: CGFloat = 0
    /// How tall the column is inside that viewport: the two together are what
    /// decides whether the screen actually scrolls, and therefore whether the
    /// clearance below is owed.
    @State private var contentHeight: CGFloat = 0
    /// How tall the pinned ask row is, padding included, in the accessibility
    /// layout. The safe-area inset draws over the scroll view rather than
    /// shrinking its frame, so this is what `viewportHeight` has to give back to
    /// reach the room the column actually has.
    @State private var pinnedAskHeight: CGFloat = 0

    /// 30pt at the default setting, large title's own size.
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 30
    /// 15pt at the default setting, subheadline's own size.
    @ScaledMetric(relativeTo: .subheadline) private var subtitleSize: CGFloat = 15
    /// 17pt at the default setting, body's own size.
    @ScaledMetric(relativeTo: .body) private var fieldSize: CGFloat = 17

    /// Room left under the last chip once the column scrolls, on top of the
    /// inset the platform gives the tab bar. It exists because that inset says
    /// where the bar is, not how much air the content needs above it: the tab
    /// bar floats over the column on its own glass pill, so at the
    /// accessibility sizes the last control ended flush against it. It scales
    /// because the pill and the chips both grow with the type size. It is
    /// conditional because a column that already fits must keep the layout it
    /// has today — the two Spacers centre it, and air underneath would shift it
    /// for no reason.
    ///
    /// The 26pt base is the measured overlap plus real air, not a guess: at AX5
    /// the floating pill covered the last ~65pt of the column, and this base
    /// scales to ~73.4pt on the body curve (a 2.8235 ratio on this OS), which
    /// leaves ~8pt between the last chip and the pill. It read 24pt first, ~67.7
    /// there — 2.7pt of air, too tight to read as deliberate — and 16pt before
    /// that, ~45pt, which is what left the last chips behind the bar in the
    /// AX5 composer capture. The condition above is what keeps the change
    /// invisible at the default size, where the column fits and none of this
    /// applies.
    @ScaledMetric(relativeTo: .body) private var bottomClearance: CGFloat = 26

    /// The eight examples, in the interface language. Each one is both the chip
    /// and the ask it writes into the field, so an Italian screen offers an
    /// Italian phrase instead of pasting English into an Italian request.
    private var shortcuts: [String] {
        [
            l("Dinner out", table: "Home"),
            l("Office day", table: "Home"),
            l("Rain", table: "Home"),
            l("Gym", table: "Home"),
            l("Hike", table: "Home"),
            l("Snow", table: "Home"),
            l("Beach", table: "Home"),
            l("Dressy", table: "Home")
        ]
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // The column is far taller than the screen at these sizes, so the
            // ask row at the end of it sat below the fold — behind the floating
            // tab bar, with neither the field nor the button reachable at first
            // paint. Insetting it into the bottom safe area pins it above the
            // tab bar while the headline, the sentence and the chips keep
            // scrolling above it.
            scrollColumn(showsAskRow: false)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    askRow
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                        // Measured with its padding, because that is the whole
                        // inset the column loses, not the card alone.
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            pinnedAskHeight = $0
                        }
                }
        } else {
            scrollColumn(showsAskRow: true)
        }
    }

    /// The scrolling column, with or without the ask row inside it. One
    /// definition for both layouts: at the default sizes the row keeps its
    /// place under the sentence, at the accessibility sizes it moves to the
    /// safe-area inset and only the copy and the chips scroll.
    @ViewBuilder
    private func scrollColumn(showsAskRow: Bool) -> some View {
        @Bindable var app = app

        // Home's other states already scroll; this one did not, and it is the
        // one that overflows first — once the headline and the sentence under
        // it scale, the column is taller than the screen and a plain `VStack`
        // clips the chips below it. A `ScrollView` whose content keeps a
        // `minHeight` of the viewport leaves the layout untouched wherever the
        // content fits (the two Spacers still centre it) and scrolls where it
        // does not.
        ScrollView {
            VStack(spacing: 0) {
                HomeHeader()

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(l("Ready for a Fit Check?", table: "Home"))
                            .font(.system(size: headlineSize, weight: .bold))
                            .foregroundStyle(theme.foreground)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(l("Describe the day, or let Fit Check pick from your closet for the current weather.", table: "Home"))
                            .font(.system(size: subtitleSize))
                            .lineSpacing(2)
                            .foregroundStyle(theme.foregroundSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if showsAskRow {
                        askRow
                    }

                    // Examples, not commands: a tap fills the field so the ask
                    // can be edited before it is sent, and leaves focus and
                    // generation to the field and the button.
                    FlowLayout(spacing: 7) {
                        ForEach(shortcuts, id: \.self) { shortcut in
                            FilterChip(label: shortcut) {
                                app.query = shortcut
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            // The field card and the chips cast light outside their own frame.
            // A scroll view clips to its bounds, which cut those haloes into a
            // hard edge near the screen margin; the padding gives them room and
            // the negative inset on the scroll view puts the layout back where
            // it was. Same treatment as `HomeView.resultLayout`. It sits before
            // the `minHeight`, which only reads height, so the measured column
            // and the usable viewport still compare like for like.
            .padding(.horizontal, 16)
            .frame(minHeight: columnViewportHeight)
            // Measured before the clearance below, so the clearance can decide
            // itself without feeding its own height back into the condition.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .padding(.bottom, isOverflowing ? bottomClearance : 0)
        }
        // Indicators and bounce only once the column actually scrolls: at the
        // default settings this has to read as a still screen, and a bar or a
        // rubber band would say "scroll me" to a screen with nothing to scroll.
        // Where it does scroll, both stay so the reader can tell there is more
        // below the fold — a bounce alone is felt only by someone already
        // trying to scroll.
        .scrollIndicators(isOverflowing ? .automatic : .hidden)
        .scrollBounceBehavior(isOverflowing ? .always : .basedOnSize, axes: .vertical)
        // Widens the scroll view by 16pt a side into HomeView's own margin, so
        // the haloes have somewhere to draw before the clip; horizontal only,
        // so the height this measures is exactly the visible viewport — minus
        // the pinned card, at the accessibility sizes, is what `minHeight`
        // compares against.
        .padding(.horizontal, -16)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { viewportHeight = $0 }
    }

    /// The room the column really has. At the accessibility sizes the ask row
    /// floats over the bottom of the scroll view, so the usable viewport ends
    /// where that row begins: without the subtraction a column only slightly
    /// taller than the screen read as fitting, and its last chips sat behind the
    /// pinned card with no clearance and no scroll affordance. Zero outside that
    /// layout, where the row lives in the column and this is the plain viewport.
    private var columnViewportHeight: CGFloat {
        max(viewportHeight - (dynamicTypeSize.isAccessibilitySize ? pinnedAskHeight : 0), 0)
    }

    /// True once the column outgrows the room the pinned ask row leaves it,
    /// which is the only case that owes the bottom clearance and the scroll
    /// affordances. Both heights are zero until the first layout pass, so the
    /// viewport is excluded rather than treated as an overflow.
    private var isOverflowing: Bool {
        columnViewportHeight > 0 && contentHeight > columnViewportHeight
    }

    /// The ask field and its button, drawn once for both layouts: in the column
    /// at the default sizes, in the bottom safe-area inset at the accessibility
    /// ones.
    private var askRow: some View {
        @Bindable var app = app

        // Ask field. Height comes from the content — an earlier
        // `Spacer(minLength:)` in here absorbed all the slack the parent's
        // Spacers offered and grew the card to half the screen.
        //
        // Centre-aligned, not bottom: with the field down to a single row the
        // text sat on the button's baseline instead of level with it.
        return HStack(alignment: .center, spacing: 10) {
            TextField(l("Drinks, summer outfit…", table: "Home"), text: $app.query, axis: .vertical)
                .font(.system(size: fieldSize))
                .foregroundStyle(theme.foreground)
                .lineLimit(1...3)
                .fixedSize(horizontal: false, vertical: true)
                .focused($isFocused)
                .submitLabel(.go)
                .onSubmit(submit)

            StyleMeButton(action: submit)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func submit() {
        isFocused = false
        let trimmed = app.query.trimmingCharacters(in: .whitespaces)
        onGenerate(trimmed.isEmpty ? nil : trimmed)
    }
}

/// Applies the Apple Intelligence rim without wrapping the content in an
/// extra container that would swallow the button's hit area.
struct AIGlowModifier: ViewModifier {
    var cornerRadius: CGFloat

    @State private var pulsing = false

    private var gradient: LinearGradient { Theme.aiGradient }

    func body(content: Content) -> some View {
        content
            .padding(1.2)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(gradient)
                    .opacity(0.8)
            }
            // A hint of colour around the card, not a halo. At full opacity
            // and eight points of spread this bloomed further than the card
            // itself and was the loudest thing on the screen; the card it
            // rims is the point.
            .background {
                RoundedRectangle(cornerRadius: cornerRadius + 6)
                    .fill(gradient)
                    .blur(radius: 14)
                    .opacity(pulsing ? 0.32 : 0.16)
                    .padding(-6)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
    }
}

/// Wraps chips onto as many rows as they need. `LazyVGrid` can't do this
/// because the chips are intrinsically sized.
struct FlowLayout: Layout {
    var spacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = layout(subviews: subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in layout(subviews: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var height: CGFloat = 0
    }

    private func layout(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var x: CGFloat = 0

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if x + size.width > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
                x = 0
            }
            current.indices.append(index)
            current.height = max(current.height, size.height)
            x += size.width + spacing
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
