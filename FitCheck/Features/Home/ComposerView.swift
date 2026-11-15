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

    private let shortcuts = ["Dinner out", "Office day", "Rain", "Gym"]

    var body: some View {
        @Bindable var app = app

        VStack(spacing: 0) {
            HomeHeader()

            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("What are you dressing for?")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(theme.foreground)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitle)
                        .font(.system(size: 15))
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
                    TextField("Dinner with friends, a bit chilly…", text: $app.query, axis: .vertical)
                        .font(.system(size: 17))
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
                    Text("How much look")
                        .textCase(.uppercase)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.foregroundTertiary)

                    HStack(spacing: 7) {
                        ForEach(UserSettings.LookScope.allCases) { scope in
                            FilterChip(
                                label: scope.rawValue,
                                isSelected: settings.lookScope == scope
                            ) {
                                settings.lookScope = scope
                            }
                        }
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

            Spacer()
        }
    }

    /// Only promises a forecast when one is actually coming — after a failure
    /// "once the weather loads" is a lie the user waits on.
    private var subtitle: String {
        if let snapshot = weather.snapshot {
            return "Describe the day, or let Fit Check pick from your closet for \(Int(snapshot.temperature.rounded()))°C and \(snapshot.condition.lowercased()) skies."
        }
        if weather.isLoading {
            return "Describe the day, or let Fit Check pick from your closet once the weather loads."
        }
        return "Describe the day, or let Fit Check pick from your closet. Local conditions aren't available, so it'll assume a mild day."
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
