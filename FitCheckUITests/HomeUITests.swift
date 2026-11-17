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

    /// The eight examples the composer offers, in the order they are drawn.
    private static let exampleChips = [
        "Dinner out", "Office day", "Rain", "Gym", "Hike", "Snow", "Beach", "Dressy"
    ]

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

    /// The examples are shortcuts into the field, not a second way to generate:
    /// a chip fills the ask and leaves the one action — the button — for the
    /// wearer. This needs the empty store, where a generation can only land on
    /// the no-match state, so the absence of that state is evidence nothing ran.
    /// The class seeds a closet for its other tests, hence the relaunch.
    ///
    /// One table and one body: every example is held to the same promise, and a
    /// new chip is a row here rather than another test.
    func testChipFillsTheFieldWithoutGenerating() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 10),
            "The composer should be the first screen"
        )

        for chipName in Self.exampleChips {
            let chip = app.buttons[chipName]
            XCTAssertTrue(chip.waitForExistence(timeout: 5), "\(chipName) should be on screen")
            chip.tap()

            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "The composer field should exist")
            let filled = field.value as? String ?? ""
            XCTAssertTrue(
                filled.contains(chipName),
                "\(chipName) must fill the field with its own phrase, got \"\(filled)\""
            )

            XCTAssertTrue(
                app.staticTexts["Ready for a Fit Check?"].exists,
                "Filling the field with \(chipName) must keep the composer on screen"
            )
            XCTAssertTrue(
                app.buttons["Style Me"].exists,
                "The button must stay the one action that generates"
            )

            XCTAssertFalse(
                app.staticTexts["No full look for today"].exists,
                "Tapping \(chipName) must not generate a look"
            )
            XCTAssertFalse(
                app.buttons["Skip"].exists,
                "A generated look would offer Skip, so \(chipName) must not produce one"
            )
        }
    }

    /// New Fit Check's one promise, whatever the run left on screen: the empty
    /// composer comes back with its ask cleared.
    ///
    /// The empty store is the way in that needs no model — `OutfitGenerator`
    /// answers an empty closet before it ever asks Apple Intelligence — so this
    /// test cannot skip and is worth having on any machine. English is forced in
    /// its own launch arguments rather than read from the simulator: every
    /// string it looks for is the English one, and a simulator set to Italian
    /// would fail a test the app is not responsible for.
    func testNewFitCheckReturnsTheEmptyComposer() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US"
        ]
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 10),
            "The composer should be the first screen"
        )

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The composer field should exist")
        // An empty field reports its placeholder as its value, so this is what
        // "empty" looks like in the accessibility tree; the ask that fills it
        // afterwards must not.
        let placeholder = field.value as? String ?? ""

        // A chip fills the field without generating, which leaves a real ask to
        // clear — asserting emptiness against a field that was never filled
        // proves nothing.
        let chipName = Self.exampleChips[0]
        let chip = app.buttons[chipName]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "The composer should offer its examples")
        chip.tap()
        let filled = field.value as? String ?? ""
        XCTAssertTrue(
            filled.contains(chipName),
            "The chip must fill the field with its own phrase, got \"\(filled)\""
        )

        app.buttons["Style Me"].firstMatch.tap()

        // The three screens that replace the composer. The empty store reaches
        // no-match, the other two are waited for as well: which one a run lands
        // on is the generator's answer, not something this test arranges.
        let look = app.buttons["Skip"].firstMatch
        let unavailable = app.otherElements["ai-unavailable"].firstMatch
        let noMatch = app.staticTexts["No full look for today"].firstMatch
        XCTAssertTrue(
            settledOnAnyTerminalState(look, unavailable, noMatch),
            "Style Me settled on neither a look nor a reason"
        )

        let newFitCheck = app.buttons["newFitCheck"].firstMatch
        XCTAssertTrue(
            newFitCheck.waitForExistence(timeout: 5),
            "The screen that replaced the composer must offer New Fit Check"
        )
        if !newFitCheck.isHittable { app.swipeUp() }
        newFitCheck.tap()

        XCTAssertTrue(
            app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 10),
            "New Fit Check must hand the empty composer back"
        )

        let cleared = app.textFields.firstMatch
        XCTAssertTrue(cleared.waitForExistence(timeout: 5), "The composer field should be back")
        let value = cleared.value as? String ?? ""
        XCTAssertTrue(
            value.isEmpty || value == placeholder,
            "New Fit Check must clear the ask, got \"\(value)\""
        )
        capture("13-new-fit-check-back-to-composer")
    }

    /// Polled by hand, one second apart, rather than through
    /// `XCTNSPredicateExpectation`s: those back off until they check only every
    /// few seconds, and a state reached in the first one would otherwise sit out
    /// the whole window before the waiter noticed it.
    private func settledOnAnyTerminalState(_ candidates: XCUIElement...) -> Bool {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if candidates.contains(where: { $0.exists }) { return true }
            _ = candidates.first?.waitForExistence(timeout: 1)
        }

        return candidates.contains(where: { $0.exists })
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
