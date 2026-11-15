import SwiftUI

/// The empty state: nothing generated yet. Asks what the day is for, offers
/// four shortcuts, and anchors on the Apple Intelligence "Style Me" button.
struct ComposerView: View {
    @FocusState.Binding var isFocused: Bool
    let onGenerate: (String?) -> Void

    @Environment(AppState.self) private var app
    @Environment(UserSettings.self) private var settings
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    /// How tall the scroll view actually is, so the anchored layout still
    /// centres itself on a screen with room to spare.
    @State private var viewportHeight: CGFloat = 0
    /// How tall the column is inside that viewport: the two together are what
    /// decides whether the screen actually scrolls, and therefore whether the
    /// clearance below is owed.
    @State private var contentHeight: CGFloat = 0

    /// 30pt at the default setting, large title's own size.
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 30
    /// 15pt at the default setting, subheadline's own size.
    @ScaledMetric(relativeTo: .subheadline) private var subtitleSize: CGFloat = 15
    /// 17pt at the default setting, body's own size.
    @ScaledMetric(relativeTo: .body) private var fieldSize: CGFloat = 17
    /// The "How much look" caption, 12pt at the default setting.
    @ScaledMetric(relativeTo: .caption) private var captionSize: CGFloat = 12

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
    /// that, ~45pt, which is what left the scope chips behind the bar in the
    /// AX5 composer capture. The condition above is what keeps the change
    /// invisible at the default size, where the column fits and none of this
    /// applies.
    @ScaledMetric(relativeTo: .body) private var bottomClearance: CGFloat = 26

    /// The four openers, in the interface language. Each one is both the chip
    /// and the ask it writes into the field, so an Italian screen asks in
    /// Italian instead of pasting an English phrase into an Italian request.
    private var shortcuts: [String] {
        [
            l("Dinner out", table: "Home"),
            l("Office day", table: "Home"),
            l("Rain", table: "Home"),
            l("Gym", table: "Home")
        ]
    }

    var body: some View {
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
                        Text(l("What are you dressing for?", table: "Home"))
                            .font(.system(size: headlineSize, weight: .bold))
                            .foregroundStyle(theme.foreground)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(subtitle)
                            .font(.system(size: subtitleSize))
                            .lineSpacing(2)
                            .foregroundStyle(theme.foregroundSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Ask field. Height comes from the content — an earlier
                    // `Spacer(minLength:)` in here absorbed all the slack the
                    // parent's Spacers offered and grew the card to half the
                    // screen.
                    //
                    // Centre-aligned, not bottom: with the field down to a single
                    // row the text sat on the button's baseline instead of level
                    // with it.
                    HStack(alignment: .center, spacing: 10) {
                        TextField(l("Dinner with friends, a bit chilly…", table: "Home"), text: $app.query, axis: .vertical)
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

                    // How much look the ask is for. The same two words as the
                    // Settings row, writing the same stored preference, drawn with
                    // the chips the row underneath already uses: the choice shapes
                    // the request, so it belongs next to the field, not one screen
                    // away.
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l("How much look", table: "Home"))
                            .textCase(.uppercase)
                            .font(.system(size: captionSize))
                            .foregroundStyle(theme.foregroundTertiary)

                        // Side by side until the two chips stop fitting, then one
                        // under the other. Two words the width of "Completo"
                        // cannot share a row at the accessibility sizes, and an
                        // `HStack` truncates a chip rather than wrapping it.
                        // `ViewThatFits` measures and chooses, so there is no
                        // width threshold in the code to keep in step with the
                        // text sizes.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 7) { scopeChips }
                            VStack(alignment: .leading, spacing: 7) { scopeChips }
                        }
                    }

                    // Shortcut chips
                    FlowLayout(spacing: 7) {
                        ForEach(shortcuts, id: \.self) { shortcut in
                            FilterChip(label: shortcut) {
                                isFocused = false
                                app.query = shortcut
                                onGenerate(shortcut)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(minHeight: viewportHeight)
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
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { viewportHeight = $0 }
    }

    /// True once the column outgrows the viewport, which is the only case that
    /// owes the bottom clearance and the scroll affordances. `viewportHeight` is
    /// zero until the first layout pass, so it is excluded rather than treated
    /// as an overflow.
    private var isOverflowing: Bool {
        viewportHeight > 0 && contentHeight > viewportHeight
    }

    /// The scope chips, drawn once for both of the rows `ViewThatFits` measures.
    @ViewBuilder
    private var scopeChips: some View {
        ForEach(UserSettings.LookScope.allCases) { scope in
            FilterChip(
                label: scope.label(l),
                isSelected: settings.lookScope == scope
            ) {
                settings.lookScope = scope
            }
        }
    }

    /// Only promises a forecast when one is actually coming — after a failure
    /// "once the weather loads" is a lie the user waits on.
    private var subtitle: String {
        if let snapshot = weather.snapshot {
            // The condition is a provider's word, resolved into the screen's
            // language at the point it is shown; the sentence around it is the
            // catalog's.
            return l(
                "Describe the day, or let Fit Check pick from your closet for \(Int(snapshot.temperature.rounded()))°C and \(snapshot.conditionLabel(l).lowercased()) skies.",
                table: "Home"
            )
        }
        if weather.isLoading {
            return l("Describe the day, or let Fit Check pick from your closet once the weather loads.", table: "Home")
        }
        return l("Describe the day, or let Fit Check pick from your closet. Local conditions aren't available, so it'll assume a mild day.", table: "Home")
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
