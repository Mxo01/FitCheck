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

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(Color(hex: 0x8B7BE8))
                    Text(l("Apple Intelligence is styling…", table: "Home"))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.foreground)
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
            .frame(height: 286)
            .background(theme.card, in: .rect(cornerRadius: 26.5))
            .modifier(AIGlowModifier(cornerRadius: 28))

            // Ghosted actions — present, inert. Their only job is to hold the
            // exact geometry of the real ones, so the layout doesn't jump when
            // the result lands: same height token, same radius, and a circle
            // where the favourite button goes.
            HStack(spacing: 10) {
                Text(l("Skip", table: "Home"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.accentForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: Theme.controlHeight)
                    .background(theme.accent, in: .rect(cornerRadius: Theme.Radius.button))

                Color.clear
                    .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                    .glassEffect(.regular, in: .circle)
            }
            .opacity(0.35)
            .allowsHitTesting(false)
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

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(theme.foregroundSecondary)
                .frame(width: 18)

            Text(label)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(theme.foreground)

            Spacer(minLength: 8)

            Text(value)
                .font(.system(size: 13.5))
                .foregroundStyle(theme.foregroundTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(theme.fill, in: .rect(cornerRadius: 13))
    }
}
