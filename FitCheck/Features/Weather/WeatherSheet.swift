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
    @Environment(\.localization) private var l
    /// Decides the metrics layout: four readings across the sheet are four
    /// columns too many once the text is at an accessibility size.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A reading goes stale on the hour, so a minute is fine enough grain to
    /// catch the mark while the sheet is open, and coarse enough to cost
    /// nothing.
    private static let staleTick: TimeInterval = 60

    // Every size below is the number this sheet is drawn at today, declared as a
    // metric so the default render does not move by a point and the sheet grows
    // with the wearer's setting from there. Each takes the style its size
    // belongs to, which is what `Font.system` has no `relativeTo:` for.

    /// 10pt, the pin beside the place name.
    @ScaledMetric(relativeTo: .caption2) private var placeGlyphSize: CGFloat = 10
    /// 13pt, the place name itself: footnote.
    @ScaledMetric(relativeTo: .footnote) private var placeNameSize: CGFloat = 13
    /// 52pt, the reading: largeTitle, the style it is set at.
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 52
    /// 26pt, the unit beside it: nearer title2's 22 than title3's 20.
    @ScaledMetric(relativeTo: .title2) private var unitSize: CGFloat = 26
    /// 15pt, the provider's word for the sky: subheadline.
    @ScaledMetric(relativeTo: .subheadline) private var conditionSize: CGFloat = 15
    /// 44pt, the sky glyph. It is the other half of the reading, so it scales
    /// with largeTitle as the temperature does rather than with caption copy.
    @ScaledMetric(relativeTo: .largeTitle) private var skyGlyphSize: CGFloat = 44
    /// 13pt, the small print: footnote.
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13
    /// 22pt, the loading and unavailable headings: title2.
    @ScaledMetric(relativeTo: .title2) private var headingSize: CGFloat = 22
    /// 14pt, the sentence under a heading: footnote.
    @ScaledMetric(relativeTo: .footnote) private var sentenceSize: CGFloat = 14
    /// 34pt, the unavailable glyph: largeTitle, matching the sky glyph's scale.
    @ScaledMetric(relativeTo: .largeTitle) private var emptyGlyphSize: CGFloat = 34
    /// 11pt, an eyebrow above a reading: caption.
    @ScaledMetric(relativeTo: .caption) private var eyebrowSize: CGFloat = 11
    /// 15pt, a reading's value: subheadline.
    @ScaledMetric(relativeTo: .subheadline) private var readingSize: CGFloat = 15

    /// Whether the place search is up. It rides above this sheet rather than
    /// replacing it, so the reading stays visible behind the picker.
    @State private var isNamingPlace = false

    var body: some View {
        // The detent is fitted to the height reported below, so that height is
        // the content's own and has to keep growing. Past the tallest detent the
        // system will present — at AX5 the unavailable state is taller than a
        // phone — a plain stack was cut off, taking the retry and the place
        // control with it. The sheet grows to the largest detent it can present
        // and everything beyond it stays reachable by scrolling, instead of
        // being clipped. `basedOnSize` is what keeps the default setting
        // untouched: content that already fits neither bounces nor shows an
        // indicator.
        ScrollView(.vertical) {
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
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.cardSecondary)
        .sheet(isPresented: $isNamingPlace) {
            PlaceSearchSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(theme.cardSecondary)
                .environment(weather)
                .environment(\.theme, theme)
                .environment(\.localization, l)
        }
    }

    @ViewBuilder
    private func content(_ snapshot: WeatherSnapshot) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                if !snapshot.locationName.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "location.fill")
                            .font(.system(size: placeGlyphSize))
                            // The name beside it already says where this reading
                            // is for.
                            .accessibilityHidden(true)
                        Text(snapshot.locationName)
                            .font(.system(size: placeNameSize, weight: .semibold))
                    }
                    .foregroundStyle(theme.foregroundSecondary)
                    .padding(.bottom, 4)
                }

                HStack(alignment: .top, spacing: 2) {
                    Text(Int(snapshot.temperature.rounded()), format: .number)
                        .font(.system(size: temperatureSize, weight: .light))
                        .foregroundStyle(theme.foreground)
                    Text("°C")
                        .font(.system(size: unitSize, weight: .light))
                        .foregroundStyle(theme.foregroundTertiary)
                        .padding(.top, 6)
                }

                // The condition is the provider's word for the sky, resolved
                // into the language of the screen rather than shown as it
                // arrived: Open-Meteo answers in English, and the WMO names it
                // uses are catalogued in `Weather`.
                Text(snapshot.conditionLabel(l))
                    .font(.system(size: conditionSize, weight: .medium))
                    .foregroundStyle(theme.foregroundSecondary)
            }

            Spacer()

            Image(systemName: snapshot.symbolName)
                .font(.system(size: skyGlyphSize, weight: .thin))
                .foregroundStyle(theme.foregroundTertiary)
                .symbolRenderingMode(.hierarchical)
                // The condition word above already names the sky.
                .accessibilityHidden(true)
        }

        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
            .padding(.top, 16)

        metrics(snapshot)
            .padding(.top, 14)

        Text(l("Read from Open-Meteo for your rounded coordinates. The stylist weighs the feels-like value alongside the reading.", table: "Weather"))
            .font(.system(size: footnoteSize))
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

    /// The four readings under the temperature, four across or 2×2.
    ///
    /// Why a grid and not a vertical stack: four columns cut the sheet's 353
    /// points into four 88-point slots, narrower than an uppercased eyebrow at
    /// AX5 — "PERCEPITA" and "MAX / MIN" broke across their own letters and the
    /// value below slid into the column beside it. Two columns give each reading
    /// about 176 points, enough for the longest eyebrow in either language, and
    /// the readings stay one block rather than four full-width rows that would
    /// push the privacy note off the sheet. Below the accessibility sizes the
    /// row keeps the shape it has always had.
    @ViewBuilder
    private func metrics(_ snapshot: WeatherSnapshot) -> some View {
        let readings = readings(of: snapshot)
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(columns: metricsColumns, alignment: .leading, spacing: 12) {
                ForEach(readings.indices, id: \.self) { index in
                    metric(readings[index])
                }
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(readings.indices, id: \.self) { index in
                    metric(readings[index])
                }
            }
        }
    }

    /// Two equal halves, so the second reading in each pair starts at the same
    /// edge as the first.
    private var metricsColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: 2)
    }

    /// Label and value per reading, in the order they have always appeared.
    private func readings(of snapshot: WeatherSnapshot) -> [(label: String, value: String)] {
        [
            (l("Feels", table: "Weather"), snapshot.feelsLikeLabel),
            (l("High / Low", table: "Weather"), snapshot.highLowLabel),
            (l("Rain", table: "Weather"), snapshot.precipitationLabel),
            (l("Wind", table: "Weather"), snapshot.windLabel),
        ]
    }

    /// The warning banner, with the way to do something about it.
    private func staleBanner(_ snapshot: WeatherSnapshot, at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.white, Theme.orange)
                // The age comes from the catalog rather than being assembled
                // from fragments: "1 hour old" and "2 hours old" are one key
                // with variations, and Italian puts the number and the unit the
                // other way round.
                Text(snapshot.ageCopy(l, at: now))
                    .font(.system(size: footnoteSize))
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
    ///
    /// The minimal target is the floor, not the height: the sheet has never
    /// drawn a 52pt pair, and the title still grows past 44 at the
    /// accessibility sizes, so the control follows the text without the resting
    /// render moving a point.
    @ViewBuilder
    private var retry: some View {
        if !weather.isLoading {
            GlassButton(
                title: l("Try again", table: "Weather"),
                systemImage: "arrow.clockwise",
                height: Theme.minHitArea
            ) {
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

            Text(l("Reading conditions…", table: "Weather"))
                .font(.system(size: headingSize, weight: .bold))
                .foregroundStyle(theme.foreground)

            Text(l("Fetching the forecast for your rounded coordinates. Suggestions work without it — they just assume a mild day.", table: "Weather"))
                .font(.system(size: sentenceSize))
                .lineSpacing(2)
                .foregroundStyle(theme.foregroundSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "cloud.slash")
                .font(.system(size: emptyGlyphSize, weight: .light))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.bottom, 4)

            Text(l("Weather unavailable", table: "Weather"))
                .font(.system(size: headingSize, weight: .bold))
                .foregroundStyle(theme.foreground)

            // The failure's sentence, in the language on screen: the error is a
            // value carrying a key, and this is the view that knows the
            // language — the service cannot resolve one without speaking the
            // device's.
            Text(WeatherFetchError.sentence(error, l))
                .font(.system(size: sentenceSize))
                .lineSpacing(2)
                .foregroundStyle(theme.foregroundSecondary)

            Text(l("Until conditions load, suggestions assume a mild day.", table: "Weather"))
                .font(.system(size: footnoteSize))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 4)

            retry
                .padding(.top, 6)

            setPlace
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    /// The fallback for a device that will not say where it is: one control, one
    /// place to name. Not a search product — there is no history and nothing is
    /// saved, so it stays a single row.
    private var setPlace: some View {
        GlassButton(
            title: l("Set a place", table: "Weather"),
            systemImage: "mappin.and.ellipse",
            height: Theme.minHitArea
        ) {
            isNamingPlace = true
        }
        // The title alone does not say when this is the thing to reach for, and
        // the hint is the only copy that does.
        .accessibilityHint(l("Name a town when your iPhone can't tell where you are.", table: "Weather"))
        .accessibilityIdentifier("weatherSetPlace")
    }

    private func metric(_ reading: (label: String, value: String)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            // Case mapping is a language rule, so the eyebrow uppercases in the
            // locale on screen rather than the device's.
            Text(reading.label.uppercased(with: l.locale))
                .font(.system(size: eyebrowSize))
                .tracking(0.4)
                .foregroundStyle(theme.foregroundTertiary)
            Text(reading.value)
                .font(.system(size: readingSize, weight: .medium))
                .foregroundStyle(theme.foreground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Naming a place

/// The one thing behind "Set a place": a field, the places MapKit answers with,
/// and nothing else. Picking one hands the coordinate to the service and closes
/// — no history, no favourites, no second screen.
private struct PlaceSearchSheet: View {
    /// Every keystroke would otherwise be its own search, and a half-typed town
    /// matches nothing worth showing. Long enough to finish a word, short enough
    /// not to read as stuck.
    private static let debounce: Duration = .milliseconds(250)

    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.localization) private var l

    // The numbers this sheet is drawn at today, each with the style it belongs
    // to, so the field and the rows grow with the setting instead of cutting the
    // place they hold.

    /// 22pt, the heading: title2.
    @ScaledMetric(relativeTo: .title2) private var headingSize: CGFloat = 22
    /// 14pt, the sentence under it: footnote.
    @ScaledMetric(relativeTo: .footnote) private var sentenceSize: CGFloat = 14
    /// 13pt, the answer under the field: footnote.
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13
    /// 15pt, the magnifier: subheadline.
    @ScaledMetric(relativeTo: .subheadline) private var fieldGlyphSize: CGFloat = 15
    /// 16pt, what the field holds: subheadline.
    @ScaledMetric(relativeTo: .subheadline) private var fieldTextSize: CGFloat = 16
    /// 13pt, the pin on a result row: footnote.
    @ScaledMetric(relativeTo: .footnote) private var rowGlyphSize: CGFloat = 13
    /// 15pt, the place's name: subheadline.
    @ScaledMetric(relativeTo: .subheadline) private var rowTextSize: CGFloat = 15
    /// The field and every row rest at the app's minimum target. A floor, not a
    /// height: the text inside them is taller than 44pt at AX5.
    @ScaledMetric(relativeTo: .subheadline) private var fieldHeight: CGFloat = Theme.minHitArea
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = Theme.minHitArea

    @State private var query = ""
    @State private var suggestions: [PlaceSuggestion] = []
    @State private var isSearching = false
    /// Whether the text on screen has already been answered. What separates an
    /// untouched field from a search that came back empty.
    @State private var hasAnswer = false
    @FocusState private var isFieldFocused: Bool

    private let lookup = PlaceLookup()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(l("Set a place", table: "Weather"))
                .font(.system(size: headingSize, weight: .bold))
                .foregroundStyle(theme.foreground)
                .padding(.top, SheetMetrics.topPadding)

            Text(l("Type a town and Fit Check reads the forecast for it instead of your location.", table: "Weather"))
                .font(.system(size: sentenceSize))
                .lineSpacing(2)
                .foregroundStyle(theme.foregroundSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            field
                .padding(.top, 16)

            results
                .padding(.top, 8)
        }
        .padding(.horizontal, SheetMetrics.horizontalPadding)
        .padding(.bottom, SheetMetrics.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.cardSecondary)
        // One task per query: typing again cancels the search in flight, so a
        // slow answer can never land under fresher text.
        .task(id: query) { await answer(query) }
        .onAppear { isFieldFocused = true }
    }

    private var field: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: fieldGlyphSize, weight: .medium))
                .foregroundStyle(theme.foregroundSecondary)
                // The field carries its own label below; the glyph would only
                // repeat it.
                .accessibilityHidden(true)

            TextField(l("Town or city", table: "Weather"), text: $query)
                .font(.system(size: fieldTextSize))
                .foregroundStyle(theme.foreground)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFieldFocused)
                // The placeholder is gone the moment the field has text, so the
                // label and the hint are what VoiceOver reads afterwards.
                .accessibilityLabel(l("Town or city", table: "Weather"))
                .accessibilityHint(l("Reads the forecast for the town you type instead of your location.", table: "Weather"))
                .accessibilityIdentifier("placeSearchField")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: fieldHeight)
        .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder
    private var results: some View {
        if isSearching {
            searching
        } else if !suggestions.isEmpty {
            list
        } else if hasAnswer {
            // The lookup reports a failure the same way it reports a miss, and
            // both are answered honestly: nothing came back, so nothing is
            // claimed.
            Text(l("Nothing matched “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.", table: "Weather"))
                .font(.system(size: footnoteSize))
                .foregroundStyle(theme.foregroundTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        } else {
            Text(l("Type at least two letters.", table: "Weather"))
                .font(.system(size: footnoteSize))
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 6)
        }
    }

    private var searching: some View {
        HStack(spacing: 9) {
            ProgressView()
                .controlSize(.small)
            Text(l("Looking for places…", table: "Weather"))
                .font(.system(size: footnoteSize))
                .foregroundStyle(theme.foregroundSecondary)
        }
        .padding(.top, 6)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(suggestions) { suggestion in
                    Button {
                        pick(suggestion)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "mappin")
                                .font(.system(size: rowGlyphSize))
                                .foregroundStyle(theme.foregroundTertiary)
                                // The row is labelled by the place's name.
                                .accessibilityHidden(true)

                            Text(suggestion.name)
                                .font(.system(size: rowTextSize))
                                .foregroundStyle(theme.foreground)
                                // No `lineLimit(1)`: a place name at AX5 takes
                                // two or three lines, and the row's height is a
                                // floor, so the row grows under the name instead
                                // of truncating the place it offers.
                                .multilineTextAlignment(.leading)

                            Spacer(minLength: 8)
                        }
                        .frame(minHeight: rowHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if suggestion.id != suggestions.last?.id {
                        Rectangle()
                            .fill(theme.separator)
                            .frame(height: 0.5)
                    }
                }
            }
        }
    }

    /// One answer per query, or nothing at all when the text is too short to
    /// mean anything — the lookup applies the same rule, so a query it would
    /// refuse is never dressed up as a search that found nothing.
    private func answer(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= PlaceLookup.minimumQueryLength else {
            suggestions = []
            hasAnswer = false
            isSearching = false
            return
        }

        isSearching = true
        // A cancelled sleep returns at once, which is what makes this a debounce
        // rather than a delay.
        try? await Task.sleep(for: Self.debounce)
        guard !Task.isCancelled else { return }

        let found = await lookup.search(trimmed)
        guard !Task.isCancelled else { return }

        suggestions = found
        hasAnswer = true
        isSearching = false
    }

    /// The place is stored by the service before its fetch starts, so the sheet
    /// underneath is already reading again by the time this one is gone.
    private func pick(_ suggestion: PlaceSuggestion) {
        Task { await weather.readForecast(at: suggestion.coordinate, place: suggestion.name) }
        dismiss()
    }
}
