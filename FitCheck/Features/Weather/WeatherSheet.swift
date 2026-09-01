import SwiftUI

/// The conditions detail sheet reached from the header pill.
struct WeatherSheet: View {
    let snapshot: WeatherSnapshot?
    let error: WeatherFetchError?
    /// Without this the sheet announced a failure during the very first
    /// fetch — the pill was still spinning while this said "unavailable".
    let isLoading: Bool
    @Binding var measuredHeight: CGFloat

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let snapshot {
                content(snapshot)
            } else if isLoading {
                loading
            } else {
                unavailable
            }
        }
        .padding(.horizontal, SheetMetrics.horizontalPadding)
        .padding(.top, SheetMetrics.topPadding)
        .padding(.bottom, SheetMetrics.bottomPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sized by its content, not by a constant: the unavailable state is
        // far shorter than a full reading and used to leave the sheet half
        // empty.
        .fixedSize(horizontal: false, vertical: true)
        .reportingHeight(to: $measuredHeight)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.cardSecondary)
    }

    @ViewBuilder
    private func content(_ snapshot: WeatherSnapshot) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                if !snapshot.locationName.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10))
                        Text(snapshot.locationName)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.foregroundSecondary)
                    .padding(.bottom, 4)
                }

                HStack(alignment: .top, spacing: 2) {
                    Text("\(Int(snapshot.temperature.rounded()))")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(theme.foreground)
                    Text("°C")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(theme.foregroundTertiary)
                        .padding(.top, 6)
                }

                Text(snapshot.condition)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.foregroundSecondary)
            }

            Spacer()

            Image(systemName: snapshot.symbolName)
                .font(.system(size: 44, weight: .thin))
                .foregroundStyle(theme.foregroundTertiary)
                .symbolRenderingMode(.hierarchical)
        }

        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
            .padding(.top, 16)

        HStack(alignment: .top, spacing: 0) {
            metric("Feels", snapshot.feelsLikeLabel)
            metric("High / Low", snapshot.highLowLabel)
            metric("Rain", snapshot.precipitationLabel)
            metric("Wind", snapshot.windLabel)
        }
        .padding(.top, 14)

        Text("Read from Open-Meteo for your rounded coordinates. Suggestions use the feels-like value, not the raw temperature.")
            .font(.system(size: 13))
            .lineSpacing(2)
            .foregroundStyle(theme.foregroundTertiary)
            .padding(.top, 18)

        if snapshot.isStale {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.white, Theme.orange)
                Text("This reading is \(snapshot.ageLabel).")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: 0x8A5A00))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.orange.opacity(0.12), in: .rect(cornerRadius: 14))
            .padding(.top, 14)
        }
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView()
                .controlSize(.large)
                .padding(.bottom, 4)

            Text("Reading conditions…")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(theme.foreground)

            Text("Fetching the forecast for your rounded coordinates. Suggestions work without it — they just assume a mild day.")
                .font(.system(size: 14))
                .lineSpacing(2)
                .foregroundStyle(theme.foregroundSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "cloud.slash")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.bottom, 4)

            Text("Weather unavailable")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(theme.foreground)

            Text(error?.localizedDescription
                 ?? "Fit Check couldn't read local conditions.")
                .font(.system(size: 14))
                .lineSpacing(2)
                .foregroundStyle(theme.foregroundSecondary)

            Text("Suggestions fall back to your closet's warmth mix until conditions load.")
                .font(.system(size: 13))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 4)
        }
        .padding(.vertical, 12)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 11))
                .tracking(0.4)
                .foregroundStyle(theme.foregroundTertiary)
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.foreground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
