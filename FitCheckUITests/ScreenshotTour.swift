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
        app.buttons[dark ? "Dark" : "Light"].firstMatch.tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The forecast is a live request, and the header pill reads "No weather"
    /// until it lands. The composer subtitle is what says which of the two
    /// states it is in — only a real reading ends the sentence in "skies." —
    /// so it is the thing to wait on before any home screen is captured.
    private func waitForWeather() {
        let reading = app.staticTexts
            .matching(NSPredicate(format: "label ENDSWITH %@", "skies."))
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
        XCTAssertTrue(app.buttons["Style Me"].waitForExistence(timeout: 5))
    }

    // MARK: The home screens

    private func homeTour(_ mode: String) {
        app.tabBars.buttons["Fit Check"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["What are you dressing for?"].waitForExistence(timeout: 5))
        waitForWeather()
        shot("\(mode)-01-home-composer")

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

        let reached = expectation(for: .init(format: "exists == true"), evaluatedWith: expected)
        let refused = expectation(for: .init(format: "exists == true"), evaluatedWith: unavailable)
        _ = XCTWaiter().wait(for: [reached, refused], timeout: 30, enforceOrder: false)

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

    private func tour(_ mode: String) {
        homeTour(mode)

        // Closet: grid, list, detail, selection
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["39 items · background removed on device"].waitForExistence(timeout: 10))
        shot("\(mode)-04-closet-grid")

        app.buttons["List layout"].firstMatch.tap()
        shot("\(mode)-05-closet-list")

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
