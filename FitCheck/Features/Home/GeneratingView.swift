import SwiftUI

/// The loading state: an Apple Intelligence card with a per-layer checklist,
/// plus the action buttons dimmed underneath so the layout doesn't jump when
/// the result lands.
struct GeneratingView: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    Text("Composing your look…")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.foregroundSecondary)
                }

                VStack(spacing: 9) {
                    ForEach(Array(ClothingCategory.layeringOrder.enumerated()), id: \.element) { index, category in
                        StepRow(
                            label: category.label,
                            state: state(for: index),
                            value: value(for: index)
                        )
                    }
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
                Text("Skip")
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

    private var subtitle: String {
        let conditions = weather.snapshot.map {
            "\(Int($0.temperature.rounded()))°C and \($0.condition.lowercased()) skies"
        } ?? "today's conditions"

        let ask = app.query.trimmingCharacters(in: .whitespaces)
        return ask.isEmpty
            ? "Matching your closet to \(conditions)"
            : "Reading “\(ask)” against \(conditions)"
    }

    private func state(for index: Int) -> StepRow.State {
        if index < app.generationStep { .done }
        else if index == app.generationStep { .active }
        else { .pending }
    }

    /// No garment names here. The model picks the whole look in one answer,
    /// so while it works there is nothing chosen to name — and reading
    /// `currentOutfit` filled these rows with the look the user had just
    /// skipped, presented as this round's picks.
    private func value(for index: Int) -> String {
        if index < app.generationStep { return "considered" }
        return index == app.generationStep ? "choosing…" : ""
    }
}

/// One line of the generation checklist.
struct StepRow: View {
    enum State { case done, active, pending }

    let label: String
    let state: State
    let value: String

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            indicator
                .frame(width: 16, height: 16)

            Text(label)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(theme.foreground)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(value)
                .font(.system(size: 13.5))
                .foregroundStyle(theme.foregroundTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(theme.fill, in: .rect(cornerRadius: 13))
    }

    @ViewBuilder
    private var indicator: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.white, Theme.green)
        case .active:
            ProgressView()
                .controlSize(.mini)
                .tint(Color(hex: 0x8B7BE8))
        case .pending:
            Circle()
                .strokeBorder(theme.foregroundTertiary.opacity(0.5), lineWidth: 2)
        }
    }
}
