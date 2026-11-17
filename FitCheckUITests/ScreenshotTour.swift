import XCTest

/// Walks every screen and state and captures it, once per appearance.
///
/// Not a test of behaviour — it asserts almost nothing on purpose. It exists
/// to produce the render set, and it lives with the tests because XCUITest is
/// the only thing that can drive the app through its states.
///
/// The home screens need a forecast, which needs a located simulator. Before
/// capturing them:
///
///     xcrun simctl privacy booted grant location com.mxo01.FitCheck
///     xcrun simctl location booted set 45.4723,9.1774
///
/// Without that the header pill reads "No weather" in every shot, and
/// `waitForWeather` fails rather than letting the set go out that way.
final class ScreenshotTour: XCTestCase {

    private var app: XCUIApplication!

    /// The line the closet prints above its grid and list. It is the one label
    /// that says the wardrobe is populated, so the populated tour waits on it —
    /// and, because it scrolls with the content, it is also the sentinel the
    /// bottom capture measures its drags against.
    private let closetCount = "39 items · background removed on device"

    /// Enough drags for the thirty-nine-row list at AX5, where it runs to about
    /// twenty screens. A drag that leaves the count line where the last one did
    /// ends the walk long before this; the limit only stops one that never
    /// settles.
    private let closetScrollLimit = 40

    /// Skipped unless asked for. The tour drives four full app launches and
    /// adds minutes to a run that otherwise takes seconds, and it proves
    /// nothing — it only produces images. Regenerate them with:
    ///
    ///     TEST_RUNNER_SCREENSHOTS=1 xcodebuild ... \
    ///       -only-testing:FitCheckUITests/ScreenshotTour test
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SCREENSHOTS"] == "1",
            "Set TEST_RUNNER_SCREENSHOTS=1 to capture the render set"
        )
    }

    private func launch(seeded: Bool, dark: Bool) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += seeded ? ["-uiTesting", "-seedDemo"] : ["-uiTesting"]
        app.launch()

        app.tabBars.buttons["Settings"].firstMatch.tap()
        _ = app.staticTexts["Appearance"].waitForExistence(timeout: 10)
        setAppearance(dark: dark)
    }

    /// Sets the appearance through whichever control the current text size
    /// ships, and never fails the tour over it.
    ///
    /// At the accessibility sizes `SettingsView` offers Appearance as a menu
    /// picker instead of a segmented control, because the platform control
    /// truncates every option ("In…", "Da…"). The `Light` / `Dark` buttons the
    /// default sizes draw are then not in the tree until that menu is open, so
    /// tapping one first — which is what this tour used to do — took the whole
    /// accessibility capture down with it.
    ///
    /// At the default sizes the first branch is the tap the tour has always
    /// made. If neither control answers, the run keeps the default Light
    /// appearance and carries on: these captures exist to prove layout at the
    /// reader's size, not to prove a theme.
    private func setAppearance(dark: Bool) {
        let wanted = dark ? "Dark" : "Light"

        // Standard sizes: the segmented control exposes each option as its own
        // button, so the appearance is one tap.
        let option = app.buttons[wanted].firstMatch
        if option.waitForExistence(timeout: 3) {
            option.tap()
            return
        }

        // Accessibility sizes: the menu picker is the row's one button, named
        // after the preference it sets, with the current choice as its value.
        let picker = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Appearance"))
            .firstMatch
        if picker.waitForExistence(timeout: 3) {
            picker.tap()
            // The menu lists the options under the words the segmented control
            // drew, so the same lookup finds the item once it is open.
            if option.waitForExistence(timeout: 5) {
                option.tap()
                return
            }
            // Opened but not choosable: close it so the captures show the
            // screen rather than a menu.
            picker.tap()
        }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The forecast is a live request, and the header pill reads "No weather"
    /// until it lands. A real reading is the only state whose label carries a
    /// degree — the loading state shows a spinner and the failed one shows
    /// words — so the pill is what to wait on before any home screen is
    /// captured.
    private func waitForWeather() {
        let reading = app.buttons
            .matching(
                NSPredicate(
                    format: "identifier == %@ AND label CONTAINS %@",
                    "weatherPill",
                    "°"
                )
            )
            .firstMatch
        XCTAssertTrue(
            reading.waitForExistence(timeout: 60),
            "No forecast arrived. Grant location and set a coordinate on the simulator."
        )
    }

    /// Tapping the dimmed area above a sheet is the system's own dismissal,
    /// and unlike a swipe it cannot be swallowed by the sheet's content: a
    /// swipe that landed on the sheet left it up, and the tour carried on and
    /// captured the composer as "the outfit".
    private func dismissSheet() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()

        // At the accessibility sizes the sheet grows until it starts near the
        // top of the screen and covers the strip that tap aims at, so the tap
        // lands on the sheet's own content and dismisses nothing. The grabber
        // is then what is left to drag, and it is the dismissal the reader
        // performs by hand at that size.
        let grabber = app.buttons["Sheet Grabber"].firstMatch
        if !grabber.waitForNonExistence(timeout: 2) {
            grabber
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(
                    forDuration: 0.1,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.0))
                )
            _ = grabber.waitForNonExistence(timeout: 5)
        }

        XCTAssertTrue(app.buttons["Style Me"].waitForExistence(timeout: 5))
    }

    /// The foot of the same composer, where the floating tab bar overlaps the
    /// last chips. At the default settings the column fits the viewport and
    /// there is nothing below the fold, so a second frame there would only be a
    /// copy of the one above.
    ///
    /// The guard is a measurement, not a size: the header pill's frame is read
    /// before the swipe and kept after each pass, and a shot is only added when
    /// the column actually moved. Then the scroll goes back to the top, because
    /// the tour's next step taps that same header pill and it is off screen
    /// once the page has scrolled.
    ///
    /// The swipe goes to the composer's own scroll view when the tree exposes
    /// one: a swipe aimed at the window can land on the chips or the tab bar and
    /// move nothing, which at AX5 is the difference between this capture
    /// existing and not. The window is only the target on a screen whose
    /// scroll view is not its own element.
    private func composerBottomShot(_ mode: String) {
        let pill = app.buttons["weatherPill"].firstMatch
        let column = app.scrollViews.firstMatch
        let scroller: XCUIElement = column.exists ? column : app
        let start = pill.frame.minY
        var reached = start

        // A swipe is not a bottom at the accessibility sizes, where the column
        // runs to several screens: this keeps swiping until a pass leaves the
        // header where the last one did.
        for _ in 0..<3 {
            scroller.swipeUp()
            let moved = pill.frame.minY
            if abs(moved - reached) < 1 { break }
            reached = moved
        }

        guard abs(reached - start) >= 1 else { return }
        shot("\(mode)-01b-home-composer-bottom")

        for _ in 0..<4 where pill.frame.minY < start - 1 {
            scroller.swipeDown()
        }
    }

    // MARK: The home screens

    private func homeTour(_ mode: String) {
        app.tabBars.buttons["Fit Check"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 5))
        waitForWeather()
        shot("\(mode)-01-home-composer")
        composerBottomShot(mode)

        // Weather sheet, showing a real reading rather than the unavailable
        // state. "FEELS" is the one label in it that no forecast can change.
        app.buttons["weatherPill"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["FEELS"].waitForExistence(timeout: 5))
        shot("\(mode)-02-weather-sheet")
        dismissSheet()

        app.buttons["Style Me"].firstMatch.tap()
        XCTAssertTrue(
            settledAfterStyleMe(orElse: app.buttons["Skip"].firstMatch),
            "Style Me settled on neither a look nor a reason"
        )
        shot("\(mode)-03-home-outfit")
    }

    /// Every look comes from Apple Intelligence, which a machine running the
    /// tour may not have. Rather than failing the whole tour on that, this
    /// accepts the unavailable screen as a settled state — it is one of the
    /// app's real screens, and worth a frame of its own.
    private func settledAfterStyleMe(orElse expected: XCUIElement) -> Bool {
        let unavailable = app.otherElements["ai-unavailable"].firstMatch

        // Polled by hand, one second apart, rather than through a pair of
        // `XCTNSPredicateExpectation`s: those back off until they check only
        // every few seconds, and this screen takes a moment to reach the tree.
        // Measured at AX5, the container is there and on screen — an `Other`
        // at {{75.8, 398.7}, {250.3, 416.7}} — while a single check in the
        // first second of the window missed it and the waiter then sat out its
        // whole timeout with the app already settled, so the tour lost its
        // frame for a screen the app had reached.
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if expected.exists || unavailable.exists { return true }
            _ = expected.waitForExistence(timeout: 1)
        }

        return expected.exists || unavailable.exists
    }

    /// The home tab with nothing to work with.
    private func noMatchShot(_ mode: String) {
        app.tabBars.buttons["Fit Check"].firstMatch.tap()
        waitForWeather()
        app.buttons["Style Me"].firstMatch.tap()
        XCTAssertTrue(
            settledAfterStyleMe(orElse: app.staticTexts["No full look for today"].firstMatch),
            "Style Me settled on neither a no-match nor a reason"
        )
        shot("\(mode)-22-home-no-match")
    }

    // MARK: The populated tour

    /// The foot of the closet list, where the add button floats over the last
    /// row: the list owes clearance for that footprint, and this frame is the
    /// proof that a row scrolled to the bottom keeps its meta line clear of the
    /// circle instead of ending under it.
    ///
    /// Guarded like the composer's foot: the count line is measured before the
    /// drags, and a frame is only added when the list actually moved — a
    /// wardrobe short enough to fit owes no second shot. The thirty-nine rows
    /// of the demo closet scroll at the default size too, so there the second
    /// frame is earned rather than skipped.
    ///
    /// The list then goes back to the top, because the tour's next step taps
    /// its first row, which is off screen once the list has scrolled.
    private func closetBottomShot(_ mode: String) {
        let count = app.staticTexts[closetCount].firstMatch
        // This screen holds two scroll views — the filter chips scroll across —
        // so the target is the one that contains the count line. A swipe aimed
        // at the window can land on the chips or the tab bar and move nothing.
        let column = app.scrollViews.containing(.staticText, identifier: closetCount).firstMatch
        let scroller: XCUIElement = column.exists ? column : app
        let start = count.frame.minY
        var reached = start

        for _ in 0..<closetScrollLimit {
            scroller.swipeUp()
            let moved = count.frame.minY
            if abs(moved - reached) < 1 { break }
            reached = moved
        }

        guard abs(reached - start) >= 1 else { return }
        shot("\(mode)-05b-closet-list-bottom")

        for _ in 0..<closetScrollLimit where count.frame.minY < start - 1 {
            scroller.swipeDown()
        }
    }

    private func tour(_ mode: String) {
        homeTour(mode)

        // Closet: grid, list, detail, selection
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[closetCount].waitForExistence(timeout: 10))
        shot("\(mode)-04-closet-grid")

        app.buttons["List layout"].firstMatch.tap()
        shot("\(mode)-05-closet-list")
        closetBottomShot(mode)

        app.staticTexts["Wool Socks"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Delete garment"].waitForExistence(timeout: 5))
        shot("\(mode)-06-garment-detail")
        app.buttons["Done"].firstMatch.tap()

        app.staticTexts["Wool Socks"].firstMatch.press(forDuration: 0.9)
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        shot("\(mode)-07-closet-selection")
        app.buttons["Cancel"].firstMatch.tap()

        // Add-garment flow, which on the simulator lands on the no-camera state
        app.buttons["Add garment"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["New Item"].waitForExistence(timeout: 10))
        shot("\(mode)-08-add-garment")
        app.buttons["Cancel"].firstMatch.tap()

        // Outfits
        app.tabBars.buttons["Outfits"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Office Monday"].waitForExistence(timeout: 5))
        shot("\(mode)-09-outfits")

        app.cells.firstMatch.swipeLeft()
        shot("\(mode)-09b-outfits-swipe")

        // Settings last: scrolling this page minimises the tab bar, which
        // takes its buttons out of the accessibility tree and strands the
        // tour on whatever page it was on.
        app.tabBars.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 5))
        shot("\(mode)-10-settings-top")
        app.swipeUp()
        shot("\(mode)-11-settings-bottom")
    }

    /// The states you only see with nothing in the closet.
    private func emptyTour(_ mode: String) {
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Your closet is empty"].waitForExistence(timeout: 5))
        shot("\(mode)-20-closet-empty")

        app.tabBars.buttons["Outfits"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No saved outfits"].waitForExistence(timeout: 5))
        shot("\(mode)-21-outfits-empty")

        noMatchShot(mode)
    }

    func testTourLight() {
        launch(seeded: true, dark: false)
        tour("light")
    }

    func testTourDark() {
        launch(seeded: true, dark: true)
        tour("dark")
    }

    func testEmptyStatesLight() {
        launch(seeded: false, dark: false)
        emptyTour("light")
    }

    func testEmptyStatesDark() {
        launch(seeded: false, dark: true)
        emptyTour("dark")
    }

    // MARK: Home only

    /// The three home screens on their own, so the set can be refreshed
    /// without driving all eleven again.
    func testHomeLight() {
        launch(seeded: true, dark: false)
        homeTour("light")
    }

    func testHomeDark() {
        launch(seeded: true, dark: true)
        homeTour("dark")
    }

    func testHomeNoMatchLight() {
        launch(seeded: false, dark: false)
        noMatchShot("light")
    }

    func testHomeNoMatchDark() {
        launch(seeded: false, dark: true)
        noMatchShot("dark")
    }
}
