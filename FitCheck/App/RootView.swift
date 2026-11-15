import SwiftUI
import SwiftData

/// Composes the tabs and every overlay: the add flow, the detail and weather
/// sheets, the confirm dialog and the toast.
///
/// The tab bar is the system's. iOS 26 gives `TabView` a floating Liquid Glass
/// bar with the lens that lifts the selected item and follows a drag across
/// the bar — behaviour that is internal to the control and can't be rebuilt
/// faithfully by hand. An earlier hand-rolled bar approximated the look but
/// never the feel.
struct RootView: View {
    /// The one production wiring point: the live generator. Every other
    /// `AppState` is a test's, built with a stub generator.
    @State private var app = AppState(generator: LiveOutfitGenerator())
    @State private var settings = UserSettings(defaults: .forCurrentRun)
    @State private var weather = WeatherService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Built once per evaluation, so every string and every
        // `Text(date, format:)` in this tree reads the same language: the
        // catalog comes from the code, the format style from the locale, and
        // the model is asked in the language the screen is already speaking.
        let localization = Localization(resolving: settings.language)

        // `preferredColorScheme` is applied *here*, and the palette is derived
        // one level down from the scheme it produces. Computing both in the
        // same view read the pre-change scheme for one frame, so the ground
        // repainted a beat after the content — the flicker on every toggle.
        AppContent()
            .environment(app)
            .environment(settings)
            .environment(weather)
            .environment(\.localization, localization)
            .environment(\.locale, localization.locale)
            .preferredColorScheme(settings.appearance.colorScheme)
            // The launch refresh. Skipped in the unit-test host, which is this
            // same app: the suite would otherwise ask for a location and call
            // Open-Meteo on every run.
            .task {
                guard !FitCheckApp.isUnitTestHost else { return }
                await weather.refresh()
            }
            // Back from Settings with location just allowed, or after a few
            // hours away: the reading from launch is missing or stale, and
            // nothing else would ever fetch it again.
            .onChange(of: scenePhase) { _, phase in
                // Fires inactive → active on cold launch, so it is the second and last path to `weather.refresh()`.
                guard !FitCheckApp.isUnitTestHost else { return }
                guard phase == .active else { return }
                if weather.snapshot == nil || weather.snapshot?.isStale == true {
                    Task { await weather.refresh() }
                }
            }
            // Keeps the scheduled reminder in step with the setting. Quietly:
            // a launch never prompts for notifications on its own.
            .task(id: reminderKey(for: localization)) {
                guard !FitCheckApp.isUITesting else { return }
                await ReminderScheduler.sync(
                    enabled: settings.morningReminderEnabled,
                    minutes: settings.reminderMinutes,
                    asking: false,
                    localization: localization
                )
            }
    }

    /// Changes whenever the reminder should be rescheduled.
    ///
    /// The language is part of the key because the reminder's body is baked
    /// into the request when it is scheduled: switching to Italian has to
    /// re-register it, or the notification keeps the language of the launch
    /// that first wrote it.
    private func reminderKey(for localization: Localization) -> ReminderKey {
        ReminderKey(
            minutes: settings.morningReminderEnabled ? settings.reminderMinutes : -1,
            languageCode: localization.code
        )
    }

    private struct ReminderKey: Equatable {
        /// `-1` while the reminder is off: the hour means nothing then, and a
        /// minute change should not schedule anything.
        var minutes: Int
        var languageCode: String
    }
}

/// Everything below the appearance decision, themed from the resolved scheme.
private struct AppContent: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var context
    @Environment(\.localization) private var l

    /// Sheet heights measured from their own content.
    @State private var weatherSheetHeight: CGFloat = 320
    @State private var detailSheetHeight: CGFloat = 430

    private var theme: Theme { Theme(colorScheme: scheme) }

    var body: some View {
        @Bindable var app = app

        TabView(selection: $app.tab) {
            // Labels are built by hand so the unselected ones can be dimmed.
            // `tint` colours every item equally, and neither
            // `unselectedItemTintColor` nor a `UITabBarAppearance` reaches the
            // iOS 26 floating bar — it ignores the UIKit proxies.
            Tab(value: AppState.Tab.home) {
                HomeView().tabBackground(theme)
            } label: {
                // The app's own name is a key like every other label, and its
                // value is "Fit Check" in both languages: a name is not copy.
                tabLabel(l("Fit Check", table: "Shell"), symbol: "tshirt", tab: .home)
            }
            Tab(value: AppState.Tab.closet) {
                ClosetView()
                    .tabBackground(theme)
                    // Selection mode swaps the bar for a destructive toolbar.
                    // The modifier has to sit on the tab's *content*: applied
                    // to the TabView it is silently ignored, and the system bar
                    // kept rendering under the selection toolbar.
                    .toolbarVisibility(app.isSelecting ? .hidden : .visible, for: .tabBar)
            } label: {
                tabLabel(l("Closet", table: "Shell"), symbol: "cabinet", tab: .closet)
            }
            Tab(value: AppState.Tab.outfits) {
                OutfitsView().tabBackground(theme)
            } label: {
                tabLabel(l("Outfits", table: "Shell"), symbol: "heart", tab: .outfits)
            }
            Tab(value: AppState.Tab.settings) {
                SettingsView().tabBackground(theme)
            } label: {
                tabLabel(l("Settings", table: "Shell"), symbol: "gearshape", tab: .settings)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(theme.accent)
        .overlay(alignment: .bottom) {
            if app.isSelecting, app.tab == .closet {
                SelectionToolbar()
                    .padding(.horizontal, 20)
                    // The floating tab bar this stands in for sits *inside*
                    // the home indicator's safe area, 18pt off the bottom
                    // edge. Left to the safe area this overlay landed 38pt
                    // higher, with a band of dead space under it. The number
                    // is measured, and a UI test holds the two in line.
                    .padding(.bottom, 18)
                    // The fill is what makes `ignoresSafeArea` bite: on the
                    // toolbar alone it only let the view *extend* downward,
                    // while the bottom alignment still resolved against the
                    // inset bounds and nothing moved.
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                // Pinned to the top edge and never framed: the toast is a
                // single row whose text wraps and whose own glyph, badge and
                // type scale, so at AX5 it grows downward into the screen
                // instead of squeezing its title out of a fixed box.
                ToastView(message: toast)
                    .padding(.horizontal, 20)
            }
        }
        // The add flow hosts its own while it is up.
        .confirmationLayer(isActive: app.addFlow == nil)
        .fullScreenCover(isPresented: .init(
            get: { app.addFlow != nil },
            set: { if !$0 { app.addFlow = nil } }
        )) {
            AddGarmentFlow()
                .environment(app)
                .environment(\.theme, theme)
        }
        .sheet(item: $app.detailItem) { item in
            ItemDetailSheet(
                item: item,
                onClose: { app.detailItem = nil },
                onDelete: { confirmDelete(item) },
                measuredHeight: $detailSheetHeight
            )
            .fittedDetent(detailSheetHeight, minimum: 260)
            .presentationDragIndicator(.visible)
            .presentationBackground(theme.cardSecondary)
            .environment(app)
            .environment(\.theme, theme)
        }
        .sheet(isPresented: $app.weatherSheetPresented) {
            WeatherSheet(
                snapshot: weather.snapshot,
                error: weather.lastError,
                isLoading: weather.isLoading,
                measuredHeight: $weatherSheetHeight
            )
            .fittedDetent(weatherSheetHeight)
            .presentationDragIndicator(.visible)
            .presentationBackground(theme.cardSecondary)
            .environment(\.theme, theme)
        }
        .environment(\.theme, theme)
        .animation(.snappy(duration: 0.28), value: app.isSelecting)
    }

    /// Selected tabs take the filled symbol, the rest the outlined one.
    ///
    /// The distinction has to live in the symbol: the iOS 26 floating tab bar
    /// colours its own items and ignores every attempt to dim the inactive
    /// ones — `tint` applies to all of them, `unselectedItemTintColor` and a
    /// `UITabBarAppearance` never reach it, and a `foregroundStyle` on the
    /// label is overridden.
    private func tabLabel(_ title: String, symbol: String, tab: AppState.Tab) -> some View {
        // Tab bars force `.fill` on every item symbol, so naming the outlined
        // variant achieves nothing — the variant itself has to be overridden.
        //
        // No point size is set here on purpose: the label takes the floating
        // bar's own style, so it follows the wearer's text size — and the
        // bar's large-content behaviour at AX5 — without this view deciding
        // any of it.
        Label(title, systemImage: symbol)
            .environment(\.symbolVariants, app.tab == tab ? .fill : .none)
    }

    private func confirmDelete(_ item: ClothingItem) {
        // Read the context *now* and capture the value. `@Environment` is only
        // valid while the view graph is evaluating this view; a closure that
        // reaches back through a captured `self` later gets a stale context and
        // the delete silently does nothing.
        let context = item.modelContext ?? self.context
        let name = item.name

        // Presenting a root alert dismisses an open sheet anyway, so close it
        // deliberately rather than letting it vanish as a side effect. The
        // garment stays put on cancel; only the sheet goes.
        app.detailItem = nil

        app.confirm(
            message: l(
                "“\(name)” will be removed from your closet. Saved outfits using it will lose this piece.",
                table: "Shell"
            ),
            action: l("Delete Garment", table: "Shell")
        ) {
            app.forget([item.persistentModelID])
            context.delete(item)
            try? context.save()
            app.showToast(.success, l("Garment deleted", table: "Shell"), name)
        }
    }
}

extension View {
    /// Each tab paints its own ground: `TabView` gives every tab its own
    /// container, so a single background behind the whole thing doesn't reach
    /// them.
    func tabBackground(_ theme: Theme) -> some View {
        background(theme.background.ignoresSafeArea())
    }
}

// MARK: - Selection toolbar

/// Replaces the tab bar while multi-selecting garments.
struct SelectionToolbar: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.localization) private var l

    /// The bar's height — `Theme.actionRowHeight` is 68 at the default setting
    /// and grows with the text size, because the two actions inside it are a
    /// glyph over a word and a word can wrap to two lines at AX5. `.body`
    /// carries the scaling: it is the style the row's own controls sit at.
    @ScaledMetric(relativeTo: .body) private var actionRowHeight: CGFloat = Theme.actionRowHeight
    /// 54pt, the height of each action's own capsule — today's literal, kept
    /// so the default render does not move, scaled from the same base as the
    /// row it sits in so the two stay in proportion.
    @ScaledMetric(relativeTo: .body) private var actionHeight: CGFloat = 54
    /// The glyph is 20pt, title3's default size, so title3 carries it.
    @ScaledMetric(relativeTo: .title3) private var glyphSize: CGFloat = 20
    /// 10.5pt sits half a point under caption2's 11 — the nearer of the two
    /// styles it falls between — and that is the one that scales it.
    @ScaledMetric(relativeTo: .caption2) private var actionLabelSize: CGFloat = 10.5

    @Query private var items: [ClothingItem]

    var body: some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: 0) {
                // The way out of selection lives here rather than in a
                // top-right button: the finger that started the selection is
                // already down here, and the bar is the only chrome on screen
                // while it lasts.
                action(
                    symbol: "xmark",
                    label: l("Cancel", table: "Shell"),
                    hint: l("Leaves selection mode", table: "Common"),
                    tint: theme.foregroundSecondary,
                    perform: cancel
                )
                action(
                    symbol: "trash",
                    label: app.selectedIDs.isEmpty
                        ? l("Delete", table: "Shell")
                        : l("Delete \(app.selectedIDs.count)", table: "Shell"),
                    hint: l("Removes the selected garments from your closet", table: "Common"),
                    tint: Theme.red,
                    isEnabled: !app.selectedIDs.isEmpty,
                    perform: askDelete
                )
                // The confirmation's own action reads "Delete 5" too; without
                // a distinct name the two are indistinguishable to VoiceOver.
                .accessibilityLabel(l("Delete selected garments", table: "Shell"))
            }
            // A floor, not a cap: at AX5 the wrapped labels make the row taller
            // than 68 scaled, and the bar grows rather than clipping them.
            .frame(minHeight: actionRowHeight)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
        }
        // Named so a test can measure where it lands against the tab bar it
        // stands in for; `.contain` keeps its buttons in the tree.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selectionToolbar")
    }

    /// Each action is its own interactive glass capsule so it lights up under
    /// the finger, rather than a flat button drawn on top of the bar.
    private func action(
        symbol: String,
        label: String,
        hint: String,
        tint: Color,
        isEnabled: Bool = true,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            // Glyph over word, and the word wraps: nothing here caps it to a
            // line, so "Delete 5" runs onto a second one at AX5 rather than
            // truncating to an ellipsis.
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: glyphSize))
                Text(label)
                    .multilineTextAlignment(.center)
                    .font(.system(size: actionLabelSize, weight: .semibold))
            }
            .foregroundStyle(tint)
            .opacity(isEnabled ? 1 : 0.4)
            .frame(maxWidth: .infinity)
            .frame(minHeight: actionHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 5)
        // The label says what is selected ("Delete 5"); the hint says what
        // happens to it, which is the part a screen reader cannot infer.
        .accessibilityHint(hint)
    }

    private func cancel() {
        withAnimation(.snappy) {
            app.isSelecting = false
            app.selectedIDs = []
        }
    }

    private func askDelete() {
        let count = app.selectedIDs.count
        guard count > 0 else {
            app.showToast(
                .info,
                l("Nothing selected", table: "Shell"),
                l("Tap garments to select them", table: "Shell")
            )
            return
        }

        // Resolve the doomed items and their context up front, for the same
        // reason as the single-garment delete: the closure must not reach back
        // into this view's environment after the fact.
        let doomed = items.filter { app.selectedIDs.contains($0.persistentModelID) }
        let context = doomed.first?.modelContext ?? self.context

        app.confirm(
            // One key with plural variations on each side: Italian spells
            // "1 capo" and "5 capi", and the sentence around them changes too,
            // so no fragment can be concatenated here.
            message: l(
                "\(count) garment will be removed from your closet. Saved outfits using it will lose this piece.",
                table: "Shell"
            ),
            action: l("Delete \(count)", table: "Shell")
        ) {
            app.forget(Set(doomed.map(\.persistentModelID)))
            for item in doomed { context.delete(item) }
            try? context.save()
            app.selectedIDs = []
            app.isSelecting = false
            app.showToast(
                .success,
                l("Garments deleted", table: "Shell"),
                l("\(count) removed from your closet", table: "Shell")
            )
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [ClothingItem.self, Outfit.self], inMemory: true)
}
