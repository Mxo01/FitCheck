import SwiftUI

/// The conditions detail sheet reached from the header pill.
struct WeatherSheet: View {
    let snapshot: WeatherSnapshot?
    let error: WeatherFetchError?
    /// Without this the sheet announced a failure during the very first
    /// fetch — the pill was still spinning while this said "unavailable".
    let isLoading: Bool
    @Binding var measuredHeight: CGFloat

    /// Inherited from the app root, which owns the service. The retry here is
    /// the same fetch the pill waits on, not a second one of its own.
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme

    /// A reading goes stale on the hour, so a minute is fine enough grain to
    /// catch the mark while the sheet is open, and coarse enough to cost
    /// nothing.
    private static let staleTick: TimeInterval = 60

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

        Text("Read from Open-Meteo for your rounded coordinates. The stylist weighs the feels-like value alongside the reading.")
            .font(.system(size: 13))
            .lineSpacing(2)
            .foregroundStyle(theme.foregroundTertiary)
            .padding(.top, 18)

        // The sheet can sit on screen across the three-hour mark, and the
        // banner used to be decided once when the body ran, so it only ever
        // showed up after reopening. The timeline is the sheet's own clock:
        // it ticks only while this view is on screen and goes away with it.
        TimelineView(.periodic(from: .now, by: Self.staleTick)) { context in
            if snapshot.isStale(at: context.date) {
                staleBanner(snapshot, at: context.date)
            }
        }
    }

    /// The warning banner, with the way to do something about it.
    private func staleBanner(_ snapshot: WeatherSnapshot, at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.white, Theme.orange)
                Text("This reading is \(snapshot.ageLabel(at: now)).")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: 0x8A5A00))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            retry
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Theme.orange.opacity(0.12), in: .rect(cornerRadius: 14))
        .padding(.top, 14)
    }

    /// Reads the conditions again, wherever the sheet says the reading is
    /// missing or old.
    ///
    /// Withheld while a fetch runs rather than merely disabled: the service
    /// would fold a second tap into the fetch already running, so the button
    /// would look live and do nothing visible.
    @ViewBuilder
    private var retry: some View {
        if !weather.isLoading {
            GlassButton(title: "Try again", systemImage: "arrow.clockwise", height: 44) {
                Task { await weather.refresh() }
            }
            .accessibilityIdentifier("weatherRetry")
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

            Text("Until conditions load, suggestions assume a mild day.")
                .font(.system(size: 13))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 4)

            retry
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
