import XCTest

/// Drives the tab bar and captures each screen.
///
/// These double as the verification pass for the design work: the simulator
/// panel isn't available in this environment, so XCUITest is what actually
/// exercises the taps.
final class FitCheckUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Start from a clean in-memory closet and a throwaway defaults
        // domain, so the suite doesn't assert against leftover state.
        app.launchArguments += ["-uiTesting"]
        app.launch()
    }

    /// Attaches a screenshot that survives into the result bundle.
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHomeTabLaunches() {
        XCTAssertTrue(
            app.staticTexts["What are you dressing for?"].waitForExistence(timeout: 10),
            "Composer headline should be visible on launch"
        )
        capture("01-home-composer")
    }

    func testClosetTab() {
        app.tabBars.buttons["Closet"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Your closet is empty"].waitForExistence(timeout: 5),
            "Empty-closet state should appear"
        )
        capture("02-closet-empty")

        // The tab bar names the screen; a page title repeating it was removed.
        XCTAssertFalse(
            app.staticTexts["My Closet"].exists,
            "The closet should carry no page title"
        )

        // The Select affordance must stay hidden while the closet is empty.
        XCTAssertFalse(
            app.buttons["Select"].exists,
            "Select should be hidden when there are no garments"
        )
    }

    /// Saved looks used to be a segment inside the closet; they are their own
    /// tab now.
    func testOutfitsTab() {
        app.tabBars.buttons["Outfits"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["No saved outfits"].waitForExistence(timeout: 5),
            "Saved-outfits empty state should appear"
        )
        capture("03-outfits-empty")

        XCTAssertFalse(
            app.buttons["Saved Outfits"].exists,
            "The closet's saved-outfits segment should be gone"
        )
    }

    func testSettingsTab() {
        app.tabBars.buttons["Settings"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Appearance"].waitForExistence(timeout: 5),
            "Appearance section should appear"
        )
        capture("04-settings-top")

        app.swipeUp()
        capture("05-settings-scrolled")
    }

    /// The pill reads "No weather" without a forecast and a temperature with
    /// one, so it is found by identifier rather than by its label — matching
    /// the word "weather" only worked while the forecast was broken.
    func testWeatherSheetOpens() {
        app.buttons["weatherPill"].firstMatch.tap()

        // Any of the three states is a pass — the sheet's job is to explain
        // whichever one the app is in, and which one that is depends on
        // whether the simulator has a location and a network.
        //
        // The reading was matched as "Feels" before, which is not a label the
        // sheet has ever rendered: the metric captions are uppercased. It went
        // unnoticed while every run landed on "Weather unavailable", and only
        // failed once the forecast started working.
        let states = ["FEELS", "Reading conditions…", "Weather unavailable"]
        XCTAssertTrue(
            app.staticTexts
                .matching(NSPredicate(format: "label IN %@", states))
                .firstMatch
                .waitForExistence(timeout: 10),
            "The weather sheet should open in one state or another"
        )
        capture("06-weather-sheet")
    }

    /// The add-garment flow is a full-screen cover, so a confirmation raised
    /// from inside it used to render behind the cover — Cancel appeared to do
    /// nothing and the screen could not be left.
    func testCancelLeavesTheCameraScreen() {
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Your closet is empty"].waitForExistence(timeout: 5))

        app.buttons["Add garment"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["New Item"].waitForExistence(timeout: 10),
            "Camera screen should open"
        )
        capture("08-camera")

        app.buttons["Cancel"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Your closet is empty"].waitForExistence(timeout: 5),
            "Cancel must return to the closet"
        )
        XCTAssertFalse(
            app.staticTexts["New Item"].exists,
            "Camera screen should be gone"
        )
        capture("09-after-cancel")
    }

    /// Tapping away from the composer field must give up focus; the keyboard
    /// used to stay up and cover the screen with no way to dismiss it.
    func testTappingOutsideTheFieldDismissesTheKeyboard() {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Composer field should exist")

        field.tap()
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5),
            "Tapping the field should raise the keyboard"
        )
        capture("10-keyboard-up")

        // Anywhere outside the field — the headline sits well clear of it.
        app.staticTexts["What are you dressing for?"].firstMatch.tap()

        XCTAssertTrue(
            app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
            "Tapping outside should dismiss the keyboard"
        )
        capture("11-keyboard-dismissed")
    }

    /// Generation must work without a forecast — the app should never dead-end
    /// on a missing WeatherKit entitlement.
    func testStyleMeWorksWithoutWeather() {
        app.buttons["Style Me"].firstMatch.tap()

        // With an empty closet this lands on the no-match state.
        XCTAssertTrue(
            app.staticTexts["No full look for today"].waitForExistence(timeout: 15),
            "Style Me should produce a result even with no weather"
        )
        capture("07-no-match")
    }
}
