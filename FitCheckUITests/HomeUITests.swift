import XCTest

/// The generate path against a closet that can actually produce a look.
///
/// The other home tests run on an empty store, so they only ever reach the
/// no-match state — the collage itself had no coverage.
final class HomeUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-seedCloset"]
        app.launch()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testStyleMeBuildsALookFromTheSeededCloset() {
        app.buttons["Style Me"].firstMatch.tap()

        // The seeded closet covers every essential category, so this must
        // land on a full look rather than the no-match state.
        XCTAssertTrue(
            app.buttons["Skip"].waitForExistence(timeout: 20),
            "Style Me should produce a look with a way on to the next one"
        )
        XCTAssertFalse(
            app.staticTexts["No full look for today"].exists,
            "A closet with tops, bottoms and shoes is not a no-match"
        )
        capture("12-outfit-collage")
    }

    /// The two actions have to line up, and eyeballing them has already been
    /// wrong twice: `.buttonStyle(.glass)` pads whatever it is handed, so a
    /// height set on the label inside comes out as that height *plus* the
    /// style's padding. These are the rendered frames, so the check is on what
    /// actually reaches the screen.
    func testActionButtonsShareOneHeight() {
        app.buttons["Style Me"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 20))

        let skip = app.buttons["Skip"].firstMatch.frame
        let save = app.buttons["Save outfit"].firstMatch.frame

        XCTAssertEqual(
            skip.height, save.height, accuracy: 1,
            "The favourite button must match the row it sits in"
        )
        XCTAssertEqual(
            save.width, save.height, accuracy: 1,
            "The favourite button must be a circle, not an oval"
        )
    }
}
