import XCTest

/// The generate path against a closet that can actually produce a look.
///
/// The other home tests run on an empty store, so they only ever reach the
/// no-match state — the collage itself had no coverage.
///
/// Every look is built by Apple Intelligence, and whether a given simulator or
/// device can reach it is not something a test can arrange. So each test here
/// waits for one of the two terminal states and skips on the one it cannot
/// control, rather than reporting a missing model as a broken app.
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

    /// Taps Style Me and waits for the run to settle, skipping the test when
    /// Apple Intelligence is out of reach on this machine.
    private func styleMe(timeout: TimeInterval = 30) throws {
        app.buttons["Style Me"].firstMatch.tap()

        let look = app.buttons["Skip"].firstMatch
        let unavailable = app.otherElements["ai-unavailable"].firstMatch

        let settled = expectation(for: .init(format: "exists == true"), evaluatedWith: look)
        let refused = expectation(for: .init(format: "exists == true"), evaluatedWith: unavailable)
        let outcome = XCTWaiter().wait(for: [settled, refused], timeout: timeout, enforceOrder: false)

        if unavailable.exists {
            capture("style-me-unavailable")
            throw XCTSkip("Apple Intelligence is unavailable here, so no look can be built.")
        }
        XCTAssertEqual(outcome, .completed, "Style Me settled on neither a look nor a reason")
        XCTAssertTrue(look.exists, "A look must offer a way on to the next one")
    }

    func testStyleMeBuildsALookFromTheSeededCloset() throws {
        try styleMe()

        // The seeded closet covers every essential category, so this must
        // land on a full look rather than the no-match state.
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
    func testActionButtonsShareOneHeight() throws {
        try styleMe()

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
