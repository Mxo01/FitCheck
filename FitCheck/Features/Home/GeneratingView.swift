import SwiftUI

/// The loading state: an Apple Intelligence card listing what the model is
/// reading, plus the action buttons dimmed underneath so the layout doesn't
/// jump when the result lands.
///
/// The rows are the real inputs, not progress. The model picks the whole look
/// in one answer, so there are no steps to tick off — the old checklist ticked
/// itself off on a timer, which was progress the app made up.
struct GeneratingView: View {
    let garmentCount: Int

    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    /// The headline and the ghosted action label are the same 17pt semibold,
    /// body's own size at the default setting.
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17
    /// The ghost pair has to hold the geometry of the real pair it stands in
    /// for, so it takes the same scaled control height those buttons do.
    @ScaledControlHeight private var controlHeight

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(Color(hex: 0x8B7BE8))
                    Text(l("Apple Intelligence is styling…", table: "Home"))
                        .font(.system(size: labelSize, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 9) {
                    InputRow(symbol: "text.bubble", label: l("Request", table: "Home"), value: request)
                    InputRow(
                        symbol: "clock",
                        label: l("When", table: "Home"),
                        value: Date.now.formatted(.dateTime.weekday(.wide).hour().minute().locale(l.locale))
                    )
                    InputRow(symbol: weather.effectiveSnapshot.symbolName, label: l("Weather", table: "Home"), value: conditions)
                    InputRow(symbol: "hanger", label: l("Closet", table: "Home"), value: garmentCountLabel)
                }
            }
            .padding(.horizontal, 26)
            .frame(maxWidth: .infinity)
            // A floor rather than a height: 286pt is where the four rows rest
            // at the default setting, and at the accessibility sizes they need
            // more room than that. The constant must not scale — a card that
            // grew by the type multiplier would reserve twice the room its own
            // rows ask for — so the content takes over past it.
            .frame(minHeight: 286)
            .background(theme.card, in: .rect(cornerRadius: 26.5))
            .modifier(AIGlowModifier(cornerRadius: 28))

            // Ghosted actions — present, inert. Their only job is to hold the
            // exact geometry of the real ones, so the layout doesn't jump when
            // the result lands: same height token, same radius, and a circle
            // where the favourite button goes.
            HStack(spacing: 10) {
                Text(l("Skip", table: "Home"))
                    .font(.system(size: labelSize, weight: .semibold))
                    .foregroundStyle(theme.accentForeground)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: controlHeight)
                    .background(theme.accent, in: .rect(cornerRadius: Theme.Radius.button))

                Color.clear
                    .frame(width: controlHeight, height: controlHeight)
                    .glassEffect(.regular, in: .circle)
            }
            .opacity(0.35)
            .allowsHitTesting(false)
            // Inert, so it is not a control: left in the tree, VoiceOver offers
            // "Skip" and an unlabelled button that do nothing.
            .accessibilityHidden(true)

            // Live while the ghosts above stay inert: the look being written is
            // already worth abandoning, and waiting for it to land just to undo
            // it would be a second screen for one decision. It sits outside the
            // ghost pair's stack so the pair keeps the geometry of the real
            // buttons it stands in for.
            NewFitCheckButton()
        }
    }

    private var request: String {
        let ask = app.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return ask.isEmpty ? l("Anything", table: "Home") : ask
    }

    /// A count that inflects: one garment, five garments — `capi` in Italian.
    private var garmentCountLabel: String {
        l("\(garmentCount) garment", table: "Home")
    }

    private var conditions: String {
        // Data, not copy: the temperature, and the provider's condition word
        // resolved into the language of the screen.
        weather.snapshot.map { "\($0.temperatureLabel) \($0.conditionLabel(l).lowercased())" }
            ?? l("Unknown", table: "Home")
    }
}

/// One input the model is reading.
private struct InputRow: View {
    let symbol: String
    let label: String
    let value: String

    @Environment(\.theme) private var theme

    @ScaledMetric(relativeTo: .footnote) private var symbolSize: CGFloat = 14
    /// The glyph column: it has to widen with the symbol or the label starts
    /// under a clipped icon.
    @ScaledMetric(relativeTo: .footnote) private var symbolColumn: CGFloat = 18
    /// 14.5pt at the default setting, between footnote's 13 and subheadline's
    /// 15; the nearer of the two carries the scaling.
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14.5
    /// 13.5pt at the default setting, footnote's own size.
    @ScaledMetric(relativeTo: .footnote) private var valueSize: CGFloat = 13.5
    /// The row's 38pt resting height, as a floor: a value that wraps at the
    /// accessibility sizes needs the room.
    @ScaledMetric(relativeTo: .subheadline) private var minimumHeight: CGFloat = 38

    var body: some View {
        // Label and value share the row until they cannot: at AX5 "Weather"
        // and "18° partly cloudy" are each half the row on their own, and an
        // HStack would truncate both. Past that point the value drops under
        // its label, keeping the glyph column. `ViewThatFits` measures, so the
        // switch needs no threshold of its own.
        ViewThatFits(in: .horizontal) {
            row(isStacked: false)
            row(isStacked: true)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: minimumHeight)
        .background(theme.fill, in: .rect(cornerRadius: 13))
    }

    private var glyph: some View {
        Image(systemName: symbol)
            .font(.system(size: symbolSize))
            .foregroundStyle(theme.foregroundSecondary)
            .frame(width: symbolColumn)
            // The label beside it already names the row.
            .accessibilityHidden(true)
    }

    private var labelText: some View {
        Text(label)
            .font(.system(size: labelSize, weight: .medium))
            .foregroundStyle(theme.foreground)
    }

    private func row(isStacked: Bool) -> some View {
        Group {
            if isStacked {
                HStack(alignment: .top, spacing: 10) {
                    glyph
                    VStack(alignment: .leading, spacing: 2) {
                        labelText
                        valueText
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 10) {
                    glyph
                    labelText
                    Spacer(minLength: 8)
                    // One line here, where the row is still side by side: a
                    // truncated ask reads as the whole answer in a single line.
                    // The stacked variant below wraps it instead.
                    valueText
                        .lineLimit(1)
                }
            }
        }
    }

    private var valueText: some View {
        Text(value)
            .font(.system(size: valueSize))
            .foregroundStyle(theme.foregroundTertiary)
            .multilineTextAlignment(.leading)
    }
}
