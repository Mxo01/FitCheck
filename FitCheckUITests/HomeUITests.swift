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

    /// Swipes to the end of a state taller than the screen.
    ///
    /// Past the last row a swipe only bounces, so a fixed count reaches the end
    /// from the first paint; what decides whether that end is actually clear is
    /// the assertion after it.
    private func scrollToTheEnd(
        times: Int = 6,
        velocity: XCUIGestureVelocity = .default
    ) {
        let scroll = app.scrollViews.firstMatch
        guard scroll.exists else { return }
        for _ in 0..<times { scroll.swipeUp(velocity: velocity) }
    }

    /// The last row of a state has to end above the floating tab bar once the
    /// column is scrolled. The bar sits over the content rather than beside it,
    /// so a clearance short of the bar's height does not crowd the copy — it
    /// hides it.
    private func assertClearsTheTabBar(
        _ element: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.exists, "The tab bar should be on screen", file: file, line: line)
        XCTAssertLessThanOrEqual(
            element.frame.maxY,
            bar.frame.minY,
            "The last row must end above the tab bar, not under it",
            file: file,
            line: line
        )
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

    // MARK: - What replaces the composer

    /// The two type settings every state below is captured in: the platform's
    /// own setting, and the largest accessibility size, where a card that
    /// clipped its own rows instead of growing would show it.
    private static let typeSettings: [(name: String, arguments: [String])] = [
        ("default", []),
        (
            "ax5",
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
    ]

    /// Where Style Me ended up. Which one it is is the generator's answer —
    /// the model's, or the empty-closet guard's — not something a test arranges.
    private enum Terminal {
        case look
        case noMatch
        case unavailable
        case none
    }

    /// Relaunches with arguments of this test's own: the class seeds a closet,
    /// and a test that needs the empty store has to leave it behind. English is
    /// forced here rather than read from the simulator — every string below is
    /// the English one, and a simulator set to Italian would fail a test the app
    /// is not responsible for.
    private func relaunch(seeded: Bool, extra: [String] = [], typeSetting: [String]) {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments =
            ["-uiTesting"]
            + (seeded ? ["-seedCloset"] : [])
            + extra
            + typeSetting
            + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    /// Polled by hand, one second apart, rather than through
    /// `XCTNSPredicateExpectation`s: those back off until they check only every
    /// few seconds, and a state reached in the first one would otherwise sit out
    /// the whole window before the waiter noticed it.
    private func awaitTerminalState(timeout: TimeInterval = 30) -> Terminal {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.buttons["Skip"].firstMatch.exists { return .look }
            if app.otherElements["ai-unavailable"].firstMatch.exists { return .unavailable }
            if app.staticTexts["No full look for today"].firstMatch.exists { return .noMatch }
            _ = app.buttons["Skip"].firstMatch.waitForExistence(timeout: 1)
        }

        return .none
    }

    /// The empty composer: its headline and its one action.
    private func assertComposerIsBack(
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 10),
            "The empty composer must be back",
            file: file,
            line: line
        )
        XCTAssertTrue(
            app.buttons["Style Me"].exists,
            "The composer's one action must be back",
            file: file,
            line: line
        )
    }

    /// The loading card lists what the model is reading and nothing else: no
    /// action on it can be taken, so none is drawn. `-holdGeneration` puts a
    /// wait in front of the real request, which is what keeps the state on
    /// screen long enough to be read and captured.
    func testLoadingOffersNoneOfTheLookActions() {
        for setting in Self.typeSettings {
            relaunch(seeded: true, extra: ["-holdGeneration"], typeSetting: setting.arguments)

            XCTAssertTrue(
                app.buttons["Style Me"].firstMatch.waitForExistence(timeout: 10),
                "The composer should be the first screen"
            )
            app.buttons["Style Me"].firstMatch.tap()

            XCTAssertTrue(
                app.staticTexts["Apple Intelligence is styling…"].waitForExistence(timeout: 5),
                "Style Me must land on the loading card"
            )
            XCTAssertFalse(app.buttons["Skip"].exists, "The wait must not offer a look to skip")
            XCTAssertFalse(app.buttons["Save outfit"].exists, "There is no look to save yet")
            XCTAssertFalse(
                app.buttons["newFitCheck"].exists,
                "The tab bar is the way back, not a button under the card"
            )
            XCTAssertFalse(
                app.buttons["Show a partial look"].exists,
                "The wait has no partial look to offer"
            )

            capture("14-loading-\(setting.name)")
            // The card is taller than the screen at the accessibility sizes, so
            // the rows under the fold are only readable if the scroll can carry
            // them clear of the bar.
            scrollToTheEnd(times: 3, velocity: .fast)
            assertClearsTheTabBar(
                app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "garment")).firstMatch
            )
            capture("14-loading-\(setting.name)-scrolled")
        }
    }

    /// The unavailable screen is a dead end by design, so it offers no look
    /// action: there is no look to skip or keep. Which model answer this run
    /// gets is the device's business — a machine that carries Apple
    /// Intelligence lands on a look instead, and that is a skip, not a failure.
    func testUnavailableOffersNoLookActions() throws {
        for setting in Self.typeSettings {
            relaunch(seeded: true, typeSetting: setting.arguments)

            XCTAssertTrue(
                app.buttons["Style Me"].firstMatch.waitForExistence(timeout: 10),
                "The composer should be the first screen"
            )
            app.buttons["Style Me"].firstMatch.tap()

            switch awaitTerminalState() {
            case .unavailable:
                break
            case .look:
                capture("15-unavailable-not-reached-\(setting.name)")
                throw XCTSkip("Apple Intelligence answers on this machine, so its absence cannot be shown.")
            default:
                XCTFail("Style Me settled on neither a look nor a reason")
                return
            }

            XCTAssertFalse(app.buttons["Skip"].exists, "An unreachable model has no look to skip")
            XCTAssertFalse(app.buttons["Save outfit"].exists, "An unreachable model has no look to save")
            XCTAssertFalse(
                app.buttons["newFitCheck"].exists,
                "The tab bar is the way back, not a button on the screen"
            )

            capture("15-unavailable-\(setting.name)")
            // The reason and the way out are the whole screen, so neither may
            // end under the bar.
            scrollToTheEnd()
            assertClearsTheTabBar(app.buttons["Open your closet"].firstMatch)
            capture("15-unavailable-\(setting.name)-scrolled")
        }
    }

    /// An empty closet is answered before the model is ever asked, so this test
    /// needs no Apple Intelligence and cannot skip. The tap says why nothing can
    /// be built, and the screen that follows offers no partial look, because
    /// there are no garments to put in one.
    func testEmptyClosetSaysWhyThereIsNoLook() {
        for setting in Self.typeSettings {
            relaunch(seeded: false, typeSetting: setting.arguments)

            XCTAssertTrue(
                app.buttons["Style Me"].firstMatch.waitForExistence(timeout: 10),
                "The composer should be the first screen"
            )
            app.buttons["Style Me"].firstMatch.tap()

            let toast = app.staticTexts
                .matching(NSPredicate(format: "label CONTAINS %@", "No clothes yet"))
                .firstMatch
            XCTAssertTrue(
                toast.waitForExistence(timeout: 5),
                "Styling an empty closet must say there is nothing to style"
            )
            let advice = app.staticTexts
                .matching(NSPredicate(format: "label CONTAINS %@", "Add a garment to create a look."))
                .firstMatch
            XCTAssertTrue(advice.exists, "The toast's second line says what to do about it")

            // Read while it is up: the toast lives for 3.2 seconds and the
            // no-match screen behind it is reached in one, so the capture that
            // follows the state would otherwise miss the message entirely.
            capture("16-empty-closet-toast-\(setting.name)")

            XCTAssertTrue(
                app.staticTexts["No full look for today"].waitForExistence(timeout: 30),
                "An empty closet settles on the no-match screen"
            )
            XCTAssertFalse(
                app.buttons["Show a partial look"].exists,
                "An empty closet has no partial look to show"
            )
            XCTAssertFalse(
                app.buttons["newFitCheck"].exists,
                "The tab bar is the way back, not a button on the screen"
            )

            capture("16-empty-closet-\(setting.name)")
            // The explanation is the whole point of this screen, and at AX5 it
            // is taller than the viewport: it must be readable at the end of
            // the scroll, not left running under the bar.
            scrollToTheEnd()
            assertClearsTheTabBar(app.buttons["Add a garment"].firstMatch)
            capture("16-empty-closet-\(setting.name)-scrolled")
        }
    }

    /// The way back to the composer is the tab that is already selected — no
    /// screen carries a New Fit Check button any more. Whatever the run left on
    /// screen, the composer comes back with its ask cleared.
    func testRetappingTheFitCheckTabReturnsTheComposer() {
        relaunch(seeded: true, typeSetting: [])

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
        XCTAssertNotEqual(
            awaitTerminalState(),
            .none,
            "Style Me settled on neither a look nor a reason"
        )

        app.tabBars.buttons["Fit Check"].firstMatch.tap()

        assertComposerIsBack()
        let cleared = app.textFields.firstMatch
        XCTAssertTrue(cleared.waitForExistence(timeout: 5), "The composer field should be back")
        let value = cleared.value as? String ?? ""
        XCTAssertTrue(
            value.isEmpty || value == placeholder,
            "The tab tap must clear the ask, got \"\(value)\""
        )
        capture("17-retap-back-to-composer")
    }

    /// A re-tap resets the Fit Check tab and only that tab. Tapping the selected
    /// Settings tab is Settings' business, and the look waiting on Fit Check is
    /// still there when the wearer comes back to it — the switch back is not a
    /// re-tap, so nothing is cleared.
    func testRetappingAnotherTabLeavesTheLookAlone() {
        relaunch(seeded: true, typeSetting: [])

        XCTAssertTrue(
            app.buttons["Style Me"].firstMatch.waitForExistence(timeout: 10),
            "The composer should be the first screen"
        )
        app.buttons["Style Me"].firstMatch.tap()

        let terminal = awaitTerminalState()
        XCTAssertNotEqual(terminal, .none, "Style Me settled on neither a look nor a reason")

        let settings = app.tabBars.buttons["Settings"].firstMatch
        settings.tap()
        XCTAssertTrue(
            app.staticTexts["Appearance"].waitForExistence(timeout: 10),
            "The Settings tab should come up"
        )
        settings.tap()
        XCTAssertTrue(
            app.staticTexts["Appearance"].exists,
            "Re-tapping Settings must leave Settings up"
        )

        app.tabBars.buttons["Fit Check"].firstMatch.tap()

        XCTAssertFalse(
            app.staticTexts["Ready for a Fit Check?"].waitForExistence(timeout: 2),
            "Only a re-tap on Fit Check resets it, and this was a switch"
        )
        XCTAssertEqual(
            awaitTerminalState(timeout: 5),
            terminal,
            "The state this tab was left in must survive a re-tap elsewhere"
        )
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
