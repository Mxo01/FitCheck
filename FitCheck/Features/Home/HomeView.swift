import SwiftUI
import SwiftData

/// The Fit Check tab. Drives the composer → loading → outfit / no-match /
/// error state machine described in the prototype.
struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(UserSettings.self) private var settings
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.localization) private var l

    @Query(sort: \ClothingItem.createdAt, order: .reverse)
    private var items: [ClothingItem]

    /// Owned here rather than inside each field, so this view can clear it
    /// from anywhere in the tab.
    @FocusState private var isQueryFocused: Bool

    /// How tall the scrolling area actually is, so short results can fill it.
    @State private var resultHeight: CGFloat = 0
    /// How tall the result is inside that area: together they say whether the
    /// result scrolls, which is what decides the clearance below.
    @State private var resultContentHeight: CGFloat = 0

    /// Room left under the result's last row once it scrolls, for the same
    /// reason as the composer's: the tab bar floats over the content on a glass
    /// pill, and the platform's inset puts the content under it, not clear of
    /// it. Scaled because the row and the pill grow with the type size,
    /// conditional because a result that fits must keep the layout it has today.
    ///
    /// The 26pt base is the composer's, and for the same measured reason: at AX5
    /// the floating pill covers the last ~65pt of a scrolled column, and this
    /// base scales to ~73.4pt on the body curve, which leaves ~8pt of air. It
    /// read 16pt first — ~45pt at AX5 — and the captures showed the no-match
    /// explanation, the unavailable message and the loading card's last rows
    /// running under the bar with the end of the scroll still short of clear.
    @ScaledMetric(relativeTo: .body) private var bottomClearance: CGFloat = 26

    var body: some View {
        VStack(spacing: 0) {
            switch app.homeState {
            case .composer:
                ComposerView(
                    isFocused: $isQueryFocused,
                    onGenerate: generate
                )
            case .loading:
                loadingLayout
            case .outfit:
                resultLayout { OutfitResultView(onRegenerate: { generate(nil) }) }
            case .noMatch:
                resultLayout { NoMatchView(onRegenerate: { generate(nil) }) }
            case .unavailable:
                resultLayout { AIUnavailableView(onRetry: { generate(nil) }) }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Runs alongside rather than instead of whatever was tapped, so
        // buttons still fire while the keyboard goes away.
        .simultaneousGesture(
            TapGesture().onEnded { isQueryFocused = false }
        )
    }

    // MARK: Layouts

    /// Once a look exists the composer collapses into a compact ask bar that
    /// stays pinned above the result.
    @ViewBuilder
    private func resultLayout<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HomeHeader()
            AskBar(isFocused: $isQueryFocused, onSubmit: generate)
                .padding(.top, 12)
            // Buttons and glass panels cast light outside their own frame.
            // A scroll view clips to its bounds by default, which cut those
            // haloes into a hard rectangle; the padding gives them room and
            // the negative inset puts the layout back where it was.
            ScrollView {
                content()
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
                    // Fills the viewport when the result is shorter than it,
                    // which is what lets each result's `Spacer` push its
                    // buttons to the bottom. Taller results simply exceed the
                    // minimum and scroll as before.
                    .frame(minHeight: resultHeight, alignment: .top)
                    // Measured before the clearance below, so the clearance
                    // cannot feed its own height back into the condition.
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        resultContentHeight = $0
                    }
                    .padding(.bottom, isResultOverflowing ? bottomClearance : 0)
            }
            .scrollIndicators(isResultOverflowing ? .automatic : .hidden)
            .scrollBounceBehavior(isResultOverflowing ? .always : .basedOnSize, axes: .vertical)
            .scrollDismissesKeyboard(.immediately)
            .padding(.horizontal, -16)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { resultHeight = $0 }
        }
    }

    /// True once the result outgrows its viewport — the only case that owes the
    /// bottom clearance and the scroll affordances. `resultHeight` is zero until
    /// the first layout pass, so it is excluded rather than read as an overflow.
    private var isResultOverflowing: Bool {
        resultHeight > 0 && resultContentHeight > resultHeight
    }

    private var loadingLayout: some View {
        resultLayout { GeneratingView(garmentCount: items.count) }
    }

    // MARK: Actions

    /// Generation never waits on the forecast. Without one it runs against a
    /// neutral day and the result card says so, rather than leaving the user
    /// with a button that refuses to do anything.
    private func generate(_ occasion: String?) {
        // An empty closet still runs — the model's no-match screen explains it
        // and offers the way to the camera — but the run is over before it
        // starts, so the reason is said at the tap rather than only after the
        // wait for an answer that cannot come.
        if items.isEmpty {
            app.showToast(
                .info,
                l("No clothes yet", table: "Home"),
                l("Add a garment to create a look.", table: "Home")
            )
        }
        app.generate(
            items: items,
            weather: weather.effectiveSnapshot,
            settings: settings,
            occasion: occasion ?? (app.query.isEmpty ? nil : app.query),
            language: l.modelLanguage,
            localization: l
        )
        if weather.snapshot == nil {
            Task { await weather.refresh() }
        }
    }
}

// MARK: - Header

/// Date on the left, a tappable conditions pill on the right.
struct HomeHeader: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 13pt at the default setting, footnote's own size.
    @ScaledMetric(relativeTo: .footnote) private var dateSize: CGFloat = 13
    /// The condition glyph and the degree beside it are one fact, so they share
    /// one metric and grow together.
    @ScaledMetric(relativeTo: .footnote) private var conditionSize: CGFloat = 14
    /// The affordance chevron: small, but it is a control's own marking rather
    /// than artwork, so it follows the words it sits next to.
    @ScaledMetric(relativeTo: .caption) private var chevronSize: CGFloat = 10
    /// The pill's 34pt is a floor, not a cap: "No weather" and a degree both
    /// grow, and a fixed height cut their descenders at the accessibility
    /// sizes.
    @ScaledMetric(relativeTo: .footnote) private var pillHeight: CGFloat = 34

    var body: some View {
        // The date and the pill share a row as long as they both fit. At the
        // accessibility sizes the date wraps to two lines and the pill needs
        // "Senza meteo" in full, so the row squeezed the capsule into a circle
        // and broke its label mid-word. Stacked, they each get the whole width.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                dateLabel
                weatherPill
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                dateLabel
                Spacer(minLength: 8)
                weatherPill
            }
        }
    }

    /// The single place the date is drawn, so both layouts show the same label.
    private var dateLabel: some View {
        // The locale is given to the style rather than left to the
        // device: the interface language can be an override the system
        // does not know about.
        Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(l.locale)))
            .font(.system(size: dateSize, weight: .semibold))
            .foregroundStyle(theme.foregroundTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The single place the pill is drawn: one control, two positions. The
    /// capsule is the glass shape; its height is a floor, not a cap, and the
    /// label has no line limit, so a longer label grows or wraps the capsule
    /// rather than being clipped.
    private var weatherPill: some View {
        Button {
            app.weatherSheetPresented = true
        } label: {
            HStack(spacing: 7) {
                if weather.isLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: weather.snapshot?.symbolName ?? "cloud.slash")
                        .font(.system(size: conditionSize))
                        .foregroundStyle(theme.foregroundSecondary)
                }

                // An unexplained em-dash reads as a glitch; naming the
                // state points at the sheet that explains it.
                Text(weather.snapshot?.temperatureLabel ?? l("No weather", table: "Home"))
                    .font(.system(size: conditionSize, weight: .semibold))
                    .foregroundStyle(
                        weather.snapshot == nil ? theme.foregroundSecondary : theme.foreground
                    )

                Image(systemName: "chevron.right")
                    .font(.system(size: chevronSize, weight: .bold))
                    .foregroundStyle(theme.foregroundTertiary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: pillHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        // The label swings between a temperature and "No weather", so
        // tests can't find this by its text.
        .accessibilityIdentifier("weatherPill")
    }
}

// MARK: - Ask bar

/// The compact search field shown once a look exists.
struct AskBar: View {
    @FocusState.Binding var isFocused: Bool
    let onSubmit: (String?) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    @ScaledMetric(relativeTo: .subheadline) private var glyphSize: CGFloat = 15
    /// 15.5pt at the default setting, between subheadline's 15 and body's 17.
    /// The nearest style carries the scaling, which keeps the field's size
    /// where it is at the default setting.
    @ScaledMetric(relativeTo: .subheadline) private var fieldSize: CGFloat = 15.5
    /// A floor: the field below it wraps at the accessibility sizes and the
    /// capsule has to grow under it rather than cut the second line.
    @ScaledMetric(relativeTo: .subheadline) private var barHeight: CGFloat = 40

    var body: some View {
        @Bindable var app = app

        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: glyphSize, weight: .medium))
                .foregroundStyle(theme.foregroundSecondary)

            // Two lines, not one: a single line truncated the placeholder —
            // and then the ask itself — to "Ask for anoth…" at the
            // accessibility sizes, and the bar is the only place to type.
            // At the default setting an empty field is still one line tall,
            // so the bar does not move.
            TextField(
                l("Ask for another look…", table: "Home"),
                text: $app.query,
                axis: .vertical
            )
            .font(.system(size: fieldSize))
            .foregroundStyle(theme.foreground)
            .lineLimit(1...2)
            .focused($isFocused)
            .submitLabel(.go)
            .onSubmit { submit() }

            // Always here, not only once something is typed: an empty field
            // means "anything for today", which is a perfectly good ask and
            // the same one the composer's button makes.
            StyleMeButton(action: submit)
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(minHeight: barHeight)
        .glassEffect(.regular, in: .capsule)
    }

    private func submit() {
        isFocused = false
        let trimmed = app.query.trimmingCharacters(in: .whitespaces)
        onSubmit(trimmed.isEmpty ? nil : trimmed)
    }
}
