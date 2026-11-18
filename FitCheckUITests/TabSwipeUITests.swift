import XCTest

/// The shell's sideways swipe: the content moves to the tab beside it, stops at
/// both ends, and nothing that already owns a sideways drag loses it.
///
/// The bar is the app's, so the tab selection is read the way a person reads it:
/// the bar's own selected item, and the first thing the tab draws. The language
/// comes from the simulator, which the run sets to English: the app's own
/// language setting follows the device, and forcing it here would hide that.
final class TabSwipeUITests: XCTestCase {

    /// The four tabs, in the order the bar draws them — which is also the order
    /// the swipe walks, and the reason "the next one" means nothing else.
    private enum Tab: String, CaseIterable {
        case home = "Fit Check"
        case closet = "Closet"
        case outfits = "Outfits"
        case settings = "Settings"

        /// The first thing the tab draws, so a selection is confirmed on the
        /// screen and not only on the bar.
        var marker: String {
            switch self {
            case .home: "Ready for a Fit Check?"
            case .closet: "5 items · background removed on device"
            case .outfits: SavedLook.row
            case .settings: "Appearance"
            }
        }
    }

    /// What `-seedCloset` puts in the store.
    private enum SavedLook {
        static let name = "Everyday Layers"
        static let row = "savedLook-\(name)"
    }

    private enum Direction {
        case forward
        case back
    }

    /// The two type settings every capture is taken at: the platform's own, and
    /// the largest accessibility size, where the bar is at its widest.
    private static let typeSettings: [(name: String, arguments: [String])] = [
        ("default", []),
        ("ax5", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
    ]

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-uiTesting", "-seedCloset",
            "-AppleLocale", "en_US",
        ]
        app.launch()
    }

    // MARK: - Reading the shell

    private var bar: XCUIElement { app.tabBars.firstMatch }

    private func tabButton(_ tab: Tab) -> XCUIElement {
        bar.buttons[tab.rawValue].firstMatch
    }

    /// The selected tab, read off the bar and confirmed on the screen.
    ///
    /// The screen matters as much as the bar: a swipe that wrote the selection
    /// without moving the content would leave the bar pointing at a tab that is
    /// not drawn.
    private func assertSelected(
        _ tab: Tab,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = tabButton(tab)
        XCTAssertTrue(
            button.waitForExistence(timeout: 10),
            "The \(tab.rawValue) tab should be in the bar",
            file: file,
            line: line
        )
        XCTAssertTrue(
            button.isSelected,
            "The bar should have \(tab.rawValue) selected",
            file: file,
            line: line
        )

        let marker = tab == .outfits ? app.buttons[tab.marker] : app.staticTexts[tab.marker]
        XCTAssertTrue(
            marker.firstMatch.waitForExistence(timeout: 10),
            "\(tab.rawValue) should be the tab on screen",
            file: file,
            line: line
        )
    }

    /// A swipe across the tab's content, near the top of it and never through
    /// the middle of the screen.
    ///
    /// `app.swipeLeft()` starts at the app's centre, which is whatever the tab
    /// happens to be drawing there — on Outfits that is the saved-look row, a
    /// `List` cell that owns its own sideways drag, so the shell correctly
    /// refuses the touch before the direction can be told. The tab's own header
    /// band is plain content by construction: the drag goes across it, from one
    /// edge of the screen to the other.
    private func swipeContent(_ direction: Direction) {
        let crossing = contentCrossing
        switch direction {
        case .forward:
            crossing.right.press(
                forDuration: 0.05, thenDragTo: crossing.left,
                withVelocity: .fast, thenHoldForDuration: 0
            )
        case .back:
            crossing.left.press(
                forDuration: 0.05, thenDragTo: crossing.right,
                withVelocity: .fast, thenHoldForDuration: 0
            )
        }
    }

    /// Where a swipe may be put down on the tab that is up.
    ///
    /// A tab that draws a `List` hands every point below its first row to a
    /// collection-view cell, which the shell stands aside for: the swipe has to
    /// stay above it. The rest draw grids, forms and fields that do not own a
    /// sideways drag, so the top third of the page is plain everywhere.
    private var contentCrossing: (left: XCUICoordinate, right: XCUICoordinate) {
        let height = app.frame.height
        let rowTop = app.cells.allElementsBoundByIndex.map { $0.frame.minY }.min()
        // Just above the first row when there is one, at the top third of the
        // page otherwise.
        let y = rowTop.map { $0 * 0.75 } ?? height * 0.3
        let offset = CGVector(dx: 0, dy: y / height)
        let anchor = app.coordinate(withNormalizedOffset: offset)
        return (
            left: anchor.withOffset(CGVector(dx: app.frame.width * 0.2, dy: 0)),
            right: anchor.withOffset(CGVector(dx: app.frame.width * 0.8, dy: 0))
        )
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Relaunches with a type setting of this test's own, keeping the language
    /// and the seeded store.
    private func relaunch(typeSetting: [String]) {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments =
            ["-uiTesting", "-seedCloset"]
            + typeSetting
            + ["-AppleLocale", "en_US"]
        app.launch()
    }

    // MARK: - The walk

    /// Forward is left, back is right, and each step lands on the tab the bar
    /// draws beside the one before it.
    func testSwipeWalksForwardAndBackThroughTheTabs() {
        assertSelected(.home)

        swipeContent(.forward)
        assertSelected(.closet)

        swipeContent(.forward)
        assertSelected(.outfits)

        swipeContent(.forward)
        assertSelected(.settings)
        capture("55-swipe-forward-settings")

        swipeContent(.back)
        assertSelected(.outfits)

        swipeContent(.back)
        assertSelected(.closet)
        capture("55-swipe-back-closet")

        swipeContent(.back)
        assertSelected(.home)
    }

    /// The same walk at the default size and at AX5, so the captures show the
    /// bar and the content agreeing at both.
    func testSwipeSelectsTheNextTabAtEveryTextSize() {
        for setting in Self.typeSettings {
            relaunch(typeSetting: setting.arguments)

            assertSelected(.home)
            swipeContent(.forward)
            assertSelected(.closet)
            capture("55-tab-swipe-closet-\(setting.name)")

            swipeContent(.forward)
            assertSelected(.outfits)
            capture("55-tab-swipe-outfits-\(setting.name)")

            swipeContent(.back)
            assertSelected(.closet)
        }
    }

    /// The bar has two ends, not a ring: no swipe past the first or the last tab
    /// changes anything.
    func testSwipeDoesNotWrapAtEitherEnd() {
        tabButton(.settings).tap()
        assertSelected(.settings)

        swipeContent(.forward)
        assertSelected(.settings)
        capture("55-swipe-past-last-tab")

        tabButton(.home).tap()
        assertSelected(.home)

        swipeContent(.back)
        assertSelected(.home)
        capture("55-swipe-before-first-tab")
    }

    // MARK: - Content the shell takes

    /// The closet's count band is plain content, so a sideways drag across it
    /// asks for the next tab.
    ///
    /// The band is the line the tab draws above its cards, beside the layout
    /// toggle, and it is what the refusal rule has to keep: the saved look rows
    /// are the only list the shell stands aside for, and a rule written as
    /// "every collection-view cell keeps the drag" would leave this dead. The
    /// cards below it are the carve-out — their press-and-drag starts selection
    /// and takes the touch before the window recogniser is offered it — so the
    /// drag starts on the count line instead.
    func testSwipingAcrossTheClosetCountBandTakesTheStep() {
        tabButton(.closet).tap()
        assertSelected(.closet)

        let count = app.staticTexts[Tab.closet.marker].firstMatch
        XCTAssertTrue(
            count.waitForExistence(timeout: 10),
            "The closet should draw its count band"
        )
        XCTAssertTrue(
            count.isHittable,
            "The count band should be on screen without scrolling"
        )

        // The finger comes down on the count line and leaves for the leading
        // edge, so the drag is longer than the shell's threshold and stays on
        // the band the whole way.
        let band = count.frame.midY / app.frame.height
        let start = count.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: band))
        start.press(
            forDuration: 0.05, thenDragTo: end,
            withVelocity: .fast, thenHoldForDuration: 0
        )

        assertSelected(.outfits)
        capture("55-closet-count-band-takes-the-step")
    }

    // MARK: - Controls that keep their own drag

    /// The closet's chip row scrolls sideways on its own; a drag across a chip
    /// is a scroll, not a request for the next tab.
    func testSwipeOnTheFilterChipsLeavesTheTabAlone() {
        tabButton(.closet).tap()
        assertSelected(.closet)

        // The row scrolls, so a category past the fold would make this a test
        // about reachability rather than about the drag: "All garments" is the
        // one chip the print fixes at the leading edge, and it is what the
        // finger comes down on. The drag then runs along the row's own band,
        // which is the surface that has to keep the gesture.
        let chip = app.buttons["All garments"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "The closet should offer its filters")
        XCTAssertTrue(chip.isHittable, "The All garments chip should be on screen without scrolling")

        let band = chip.frame.midY / app.frame.height
        let leading = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: band))
        let trailing = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: band))
        trailing.press(forDuration: 0.05, thenDragTo: leading)
        leading.press(forDuration: 0.05, thenDragTo: trailing)

        assertSelected(.closet)
        capture("55-chips-keep-the-tab")
    }

    /// The cold-sensitivity slider drags its own thumb. The drag has to move the
    /// value — that is the proof the slider kept the gesture — and the tab has
    /// to stay where it was.
    func testDraggingTheColdSensitivitySliderLeavesTheTabAlone() {
        tabButton(.settings).tap()
        assertSelected(.settings)

        let slider = app.sliders["Cold Sensitivity"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10), "Settings should offer the cold slider")
        // The slider sits below the first screenful, and XCUITest scrolls for a
        // tap but not for a drag: it has to be on screen before the finger can
        // start on it.
        for _ in 0..<4 where !slider.isHittable { app.swipeUp() }
        XCTAssertTrue(slider.isHittable, "The cold slider should be reachable by scrolling")

        // The thumb starts on the middle stop, so the finger has to come down
        // there: a drag that begins on the bare track is the slider jumping to
        // the touch, not a thumb being dragged, and it proves nothing about who
        // owns a drag that started on the control.
        XCTAssertEqual(slider.value as? String, "Normal", "The slider should start on the middle stop")

        let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let hotEnd = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        thumb.press(forDuration: 0.1, thenDragTo: hotEnd)

        XCTAssertEqual(
            slider.value as? String,
            "Runs hot",
            "The slider must keep its own drag and settle on the hot stop"
        )
        // The bar minimises on a scroll, so the screen is what says which tab
        // is up: Settings' own row is on it, and no other tab draws it.
        XCTAssertTrue(
            app.staticTexts["Cold Sensitivity"].exists,
            "Settings must still be the tab on screen"
        )
        XCTAssertFalse(
            app.staticTexts["Ready for a Fit Check?"].exists,
            "The drag must not have left Settings"
        )
        capture("55-slider-keeps-the-tab")
    }

    /// A saved look row swipes open its actions, which is a sideways drag the
    /// row owns. The tab behind it must not follow the finger.
    func testSwipingASavedLookKeepsItsActionsAndTheTab() {
        tabButton(.outfits).tap()
        assertSelected(.outfits)

        let row = app.buttons[SavedLook.row].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The seeded look should be listed")
        row.swipeLeft()

        XCTAssertTrue(
            app.buttons["Delete"].firstMatch.waitForExistence(timeout: 5),
            "The look's own swipe action should open"
        )
        assertSelected(.outfits)
        capture("55-saved-look-keeps-the-tab")
    }

    // MARK: - Everything else that is not the shell's

    /// A vertical drag scrolls; it never asks for another tab. Settings is the
    /// long page, so the scroll is real, and scrolling back restores the top.
    func testVerticalScrollingNeverChangesTheTab() {
        tabButton(.settings).tap()
        assertSelected(.settings)

        app.swipeUp()
        app.swipeUp()
        app.swipeDown()
        app.swipeDown()

        XCTAssertTrue(
            app.staticTexts["Appearance"].waitForExistence(timeout: 10),
            "Settings should be back at the top of its own scroll"
        )
        assertSelected(.settings)
    }

    /// A sheet is its own surface: a swipe inside the saved look sheet moves
    /// nothing behind it.
    func testSwipeInsideASheetLeavesTheTabAlone() {
        tabButton(.outfits).tap()

        let row = app.buttons[SavedLook.row].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The seeded look should be listed")
        row.tap()

        let sheet = app.descendants(matching: .any)["savedLookSheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "The look's sheet should open")

        app.swipeLeft()
        app.swipeRight()

        XCTAssertTrue(sheet.exists, "The sheet should still be up after a swipe inside it")
        assertSelected(.outfits)
        capture("55-sheet-keeps-the-tab")
    }

    /// The bar's lens follows a finger across the bar by itself. The drag lands
    /// on Outfits, and that — exactly one step — is what the shell must leave
    /// it at: proving only "not Settings" would pass even if the shell never
    /// received the drag at all.
    func testDraggingAcrossTheBarTakesOnlyTheBarsStep() {
        tabButton(.closet).tap()
        assertSelected(.closet)

        let from = tabButton(.closet).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = tabButton(.outfits).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)

        // The bar picked Outfits itself; the shell adding its own step would
        // have carried the selection on to Settings.
        assertSelected(.outfits)
        XCTAssertFalse(
            app.tabBars.buttons[Tab.settings.rawValue].firstMatch.isSelected,
            "The shell must not advance past the tab the bar itself chose"
        )
        capture("55-bar-drag")
    }
}
