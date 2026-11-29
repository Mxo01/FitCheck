import SwiftUI
import SwiftData
import UIKit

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
    @State private var app = AppState(generator: RootView.generatorForThisRun())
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

    // MARK: - The generator for this launch

    /// The build's answer, with a delay in front of it when a UI test asks for
    /// one.
    ///
    /// The loading screen is a real state that lasts about a frame: the model
    /// answers, or reports itself unavailable, faster than a query can reach the
    /// view tree. `-holdGeneration` puts a wait before the request so the screen
    /// can be inspected and captured; the answer is still the model's. The flag
    /// is read once, at launch, like every other argument the tests pass.
    private static func generatorForThisRun() -> any OutfitGenerating {
        let live = LiveOutfitGenerator()
        guard ProcessInfo.processInfo.arguments.contains(heldGenerationFlag) else { return live }
        return HeldGenerator(live: live, hold: heldGenerationHold)
    }

    private static let heldGenerationFlag = "-holdGeneration"
    /// Long enough for a query, a scroll to the end of the card and two
    /// screenshots — the AX5 card is taller than the screen, so reading it out
    /// takes longer than the wait did at the default size. Nothing waits it out:
    /// the test ends the run itself.
    private static let heldGenerationHold = Duration.seconds(15)
}

/// The live generator behind a wait, for the one test that needs the loading
/// screen to stay put. Nothing is faked: the request goes to the model, it just
/// starts later. A cancellation during the wait — the wearer leaving the state —
/// drops the run, which `AppState` discards anyway.
private struct HeldGenerator: OutfitGenerating {
    let live: any OutfitGenerating
    let hold: Duration

    func generate(_ request: OutfitGenerator.Request) async -> GenerationOutcome {
        do {
            try await Task.sleep(for: hold)
        } catch {
            return .unavailable(.modelNotReady)
        }
        return await live.generate(request)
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

    /// The air between the status bar and a toast. Not scaled: it is the gap
    /// under the clock, not a dimension of the toast's own text.
    private static let toastTopGap: CGFloat = 8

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
        // Back to the empty composer by tapping the tab that is already
        // selected — the way back now that no screen carries a New Fit Check
        // button. Invisible, and it changes nothing else about the bar.
        .background { TabBarRetapReader { retapHomeTab() } }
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
                // The tab's content runs under the status bar, and so does this
                // overlay: pinned to the top edge the toast started at y=0, its
                // words behind the clock. The reader's inset is what keeps it
                // below the status bar, and the gap is what makes it float
                // rather than dock. Its height is never framed: the toast is a
                // single row whose text wraps and whose own glyph, badge and
                // type scale, so at AX5 it grows downward into the screen
                // instead of squeezing its title out of a fixed box.
                GeometryReader { proxy in
                    ToastView(message: toast)
                        .padding(.horizontal, 20)
                        .padding(.top, Self.toastTopGap)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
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
        // `Mocks/` is local-only data, so a `-seedDemo` launch on a tree
        // without it comes up on an empty closet that looks like a broken
        // screenshot run. Say why, once, and name the folder to restore.
        .task {
            guard !FitCheckApp.isUnitTestHost,
                  FitCheckApp.shouldSeedDemo,
                  !DemoCloset.isBundled
            else { return }
            app.showToast(
                .warning,
                "Demo closet unavailable",
                "Mocks/ is not bundled - restore it with docs/demo-assets.md."
            )
        }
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

    /// Back to the empty composer when the wearer taps the Fit Check tab that is
    /// already selected.
    ///
    /// Everything else is the tab bar's own business: a tap on another tab, or
    /// on the selected one while the composer is already up, changes nothing
    /// beyond the selection the bar makes by itself.
    private func retapHomeTab() {
        guard app.tab == .home, app.homeState != .composer else { return }
        app.reset()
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

// MARK: - Tab re-tap

/// An invisible view whose only job is to notice the window it lands in: the
/// re-tap recogniser has to live on the window to see a tap on the bar, which
/// is never this view's own.
///
/// It takes no touches of its own.
private final class WindowAnchor: UIView {
    var onWindow: ((UIWindow) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { onWindow?(window) }
    }
}

/// Runs `onRetap` when the wearer taps the tab bar item that is already
/// selected.
///
/// The bar stays the system's: nothing is replaced, no `UITabBarController`
/// delegate is taken over, and every touch still reaches it — the recogniser is
/// attached to the window with `cancelsTouchesInView` off, so it can only watch.
///
/// Two things make that observation possible at all on iOS 26, and both are
/// load-bearing:
///
/// - **Simultaneous recognition.** The floating bar claims each tap for its own
///   gesture (`UIKitResponderGestureRecognizer`, and a continuous-selection
///   gesture that follows a drag). A plain window recogniser is never handed
///   those touches: it receives no `touchesBegan` at all, so it cannot even fail
///   its way to reading the tap. The delegate below grants simultaneous
///   recognition, which is what turns the recogniser from dead weight into a
///   watcher that changes nothing about the bar.
/// - **Resolution at gesture time.** The bar does not exist when the anchor
///   lands in its window — `TabView` installs it a beat later — so nothing about
///   it can be captured up front. The item is resolved from the live hierarchy
///   when the tap ends, across every window of the scene, by hit-testing and
///   walking up to the control inside the bar. The visible item under the finger
///   reports `isSelected`, and that is the whole question.
///
/// It stands aside while VoiceOver or Switch Control runs. Under those a
/// one-finger tap is how someone moves focus, not how they activate an item, and
/// a look must not vanish while the screen is being read; those readers reach a
/// new look through the ask bar.
private struct TabBarRetapReader: UIViewRepresentable {
    let onRetap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onRetap: onRetap) }

    func makeUIView(context: Context) -> UIView {
        let anchor = WindowAnchor()
        anchor.onWindow = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return anchor
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onRetap = onRetap
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onRetap: () -> Void
        private weak var window: UIWindow?
        private var tap: UITapGestureRecognizer?

        /// Whether the item under the finger was *already* the selected one when
        /// the touch came down. It cannot be read at the end of the tap: the bar
        /// selects the item it was handed on touch-up, so by then every tap on
        /// the bar reports a selected item — including the one that switched tab
        /// a moment earlier, which is a switch and not a re-tap.
        private var touchedItemWasSelected = false

        init(onRetap: @escaping () -> Void) {
            self.onRetap = onRetap
        }

        /// One recogniser per window, moved when SwiftUI hands the view to
        /// another one rather than stacked on top of the previous.
        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            detach()

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            // The bar keeps the touch and does its own selecting; this only reads,
            // and it must not hold the bar's own touch-up back either.
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            self.tap = tap
            self.window = window
        }

        func detach() {
            if let tap { tap.view?.removeGestureRecognizer(tap) }
            tap = nil
            window = nil
            touchedItemWasSelected = false
        }

        /// Without this the bar's own gesture keeps the touch to itself and this
        /// recogniser never begins — see the note on the type.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        /// Only a touch that lands on the bar is worth tracking. Everything else
        /// on screen — the composer, a card, the toolbar — never starts this
        /// recogniser, which is also what keeps it clear of the bar's drag.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard let item = touch.view?.enclosingTabBarItem else {
                touchedItemWasSelected = false
                return false
            }
            touchedItemWasSelected = item.isSelected
            return true
        }

        @objc private func handleTap(_ tap: UITapGestureRecognizer) {
            let wasSelected = touchedItemWasSelected
            touchedItemWasSelected = false

            guard tap.state == .ended,
                  wasSelected,
                  !UIAccessibility.isVoiceOverRunning,
                  !UIAccessibility.isSwitchControlRunning,
                  let window = tap.view as? UIWindow,
                  Self.tappedSelectedItem(at: tap.location(in: window), in: window)
            else { return }

            onRetap()
        }

        /// Whether the finger came down on the tab bar item that is already
        /// selected.
        ///
        /// The window the touch landed in answers first; the rest of the scene
        /// follows, because the floating bar is the system's view to place and a
        /// version that hosts it somewhere else must still answer.
        private static func tappedSelectedItem(at point: CGPoint, in window: UIWindow) -> Bool {
            var candidates = [window]
            for other in window.windowScene?.windows ?? [] where other !== window {
                candidates.append(other)
            }

            for candidate in candidates {
                guard !candidate.isHidden, candidate.alpha > 0 else { continue }
                let inWindow = candidate.convert(point, from: window)
                guard candidate.bounds.contains(inWindow) else { continue }
                guard let bar = firstTabBar(in: candidate) else { continue }

                let inBar = bar.convert(inWindow, from: candidate)
                guard bar.bounds.contains(inBar) else { continue }

                // The hit view is the item itself when the finger lands on it:
                // the lens draws on top but lets the touch through, so this is
                // both the shortest path and the most precise one.
                if let item = bar.hitTest(inBar, with: nil)?.enclosingTabBarItem {
                    return item.isSelected
                }

                return selectedItem(in: bar, at: inBar)
            }

            return false
        }

        /// Fallback for a touch whose hit view is decorative (a glass layer over
        /// the item) rather than the control: the innermost item rect under the
        /// point answers.
        private static func selectedItem(in bar: UITabBar, at point: CGPoint) -> Bool {
            let under = itemControls(in: bar).filter {
                $0.convert($0.bounds, to: bar).contains(point)
            }
            // Smallest wins: the bar draws a second, smaller copy of the selected
            // item under the Liquid Glass lens, sitting inside the item's own
            // rect, and it is the copy the finger actually sees.
            return under
                .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }?
                .isSelected ?? false
        }

        private static func firstTabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar { return bar }
            for subview in view.subviews {
                if let bar = firstTabBar(in: subview) { return bar }
            }
            return nil
        }

        /// The item views the bar builds: each one is a control that reports
        /// whether it is the selected item.
        private static func itemControls(in view: UIView) -> [UIControl] {
            view.subviews.flatMap { subview -> [UIControl] in
                let itself = (subview as? UIControl).map { [$0] } ?? []
                return itself + itemControls(in: subview)
            }
        }
    }
}

private extension UIView {
    /// The tab bar this view sits in, if it sits in one at all.
    var enclosingTabBar: UITabBar? {
        var view: UIView? = self
        while let current = view {
            if let bar = current as? UITabBar { return bar }
            view = current.superview
        }
        return nil
    }

    /// The tab bar item control this view belongs to: the nearest control below
    /// the bar. `nil` for a decorative layer with no control above it, which is
    /// what sends the resolution to the rect fallback.
    var enclosingTabBarItem: UIControl? {
        guard let bar = enclosingTabBar else { return nil }
        var view: UIView? = self
        while let current = view, current !== bar {
            if let control = current as? UIControl { return control }
            view = current.superview
        }
        return nil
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
