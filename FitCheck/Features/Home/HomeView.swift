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
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .padding(.horizontal, -16)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { resultHeight = $0 }
        }
    }

    private var loadingLayout: some View {
        resultLayout { GeneratingView(garmentCount: items.count) }
    }

    // MARK: Actions

    /// Generation never waits on the forecast. Without one it runs against a
    /// neutral day and the result card says so, rather than leaving the user
    /// with a button that refuses to do anything.
    private func generate(_ occasion: String?) {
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

    var body: some View {
        HStack {
            // The locale is given to the style rather than left to the
            // device: the interface language can be an override the system
            // does not know about.
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(l.locale)))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.foregroundTertiary)

            Spacer()

            Button {
                app.weatherSheetPresented = true
            } label: {
                HStack(spacing: 7) {
                    if weather.isLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: weather.snapshot?.symbolName ?? "cloud.slash")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.foregroundSecondary)
                    }

                    // An unexplained em-dash reads as a glitch; naming the
                    // state points at the sheet that explains it.
                    Text(weather.snapshot?.temperatureLabel ?? l("No weather", table: "Home"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            weather.snapshot == nil ? theme.foregroundSecondary : theme.foreground
                        )

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(theme.foregroundTertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            // The label swings between a temperature and "No weather", so
            // tests can't find this by its text.
            .accessibilityIdentifier("weatherPill")
        }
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

    var body: some View {
        @Bindable var app = app

        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.foregroundSecondary)

            TextField(l("Ask for another look…", table: "Home"), text: $app.query)
                .font(.system(size: 15.5))
                .foregroundStyle(theme.foreground)
                .lineLimit(1)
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
        .frame(height: 40)
        .glassEffect(.regular, in: .capsule)
    }

    private func submit() {
        isFocused = false
        let trimmed = app.query.trimmingCharacters(in: .whitespaces)
        onSubmit(trimmed.isEmpty ? nil : trimmed)
    }
}
