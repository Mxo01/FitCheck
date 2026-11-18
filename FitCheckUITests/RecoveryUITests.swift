import XCTest

/// Walks the one state the unit target cannot produce: a launch whose store
/// fails to open.
///
/// `-failFirstStoreOpen` makes the first open throw and every later one
/// succeed, so the recovery screen can be reached and the way out of it can be
/// walked. The last step relaunches without the argument: the failure has to
/// be one-shot, and a normal launch has to be unaffected by it.
final class RecoveryUITests: XCTestCase {

    /// The English copy the screen renders. Every one of these is a catalog
    /// string, so a translation edit that changes a sentence fails here with
    /// the sentence it changed.
    private enum Copy {
        static let headline = "Fit Check can't open your closet."
        static let explanation = "The closet file on this iPhone can't be read: it was written by a different version of Fit Check, or it is damaged. Its garments and outfits are unavailable."
        static let startOver = "Start over"
        static let confirmation = "Start over?"
        static let confirmationMessage = "The closet and outfits in that file are deleted permanently. This can't be undone."
        static let emptyCloset = "Your closet is empty"
        static let composerHeadline = "Ready for a Fit Check?"
    }

    /// Pinned in this suite's own launch arguments: every string asserted
    /// below is the English one, so the test must not depend on the
    /// simulator's global language.
    private static let englishArguments = [
        "-AppleLanguages", "(en)",
        "-AppleLocale", "en_US",
    ]

    private static let recoveryIdentifier = "store-recovery"

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Launches the app with `-uiTesting` and whatever this step adds.
    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments + Self.englishArguments
        app.launch()
    }

    private var recoveryScreen: XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: Self.recoveryIdentifier)
            .firstMatch
    }

    /// A static text by its whole label, under the app or under one element.
    ///
    /// `staticTexts["…"]` only takes a 128-character identifier and the
    /// explanation is longer, so every sentence goes through a predicate: the
    /// assertion is the label, whatever the element's identifier is.
    private func staticText(_ label: String, in scope: XCUIElement? = nil) -> XCUIElement {
        let container: XCUIElement = scope ?? app
        return container.staticTexts
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
    }

    /// An unreadable store explains itself, and Start over is the one way out
    /// of it. The screen is a dead end until the confirmation comes back, and
    /// once it does the app has to be usable — not the same screen again.
    func testUnreadableStoreRecoversThroughStartOver() {
        launch(["-failFirstStoreOpen"])

        XCTAssertTrue(
            recoveryScreen.waitForExistence(timeout: 20),
            "A store that fails to open should show the recovery screen"
        )
        XCTAssertTrue(
            staticText(Copy.headline).waitForExistence(timeout: 5),
            "The screen should name what went wrong"
        )
        XCTAssertTrue(
            staticText(Copy.explanation).exists,
            "The screen should explain what happened to the file"
        )
        // Nothing of the app is reachable from here: the recovery screen
        // replaces the whole scene, tab shell included.
        XCTAssertFalse(app.tabBars.firstMatch.exists, "There should be no way into the app")

        app.buttons[Copy.startOver].firstMatch.tap()

        let alert = app.alerts[Copy.confirmation]
        XCTAssertTrue(
            alert.waitForExistence(timeout: 5),
            "Start over must ask before deleting the closet file"
        )
        XCTAssertTrue(
            staticText(Copy.confirmationMessage, in: alert).exists,
            "The confirmation should say what is lost"
        )
        alert.buttons[Copy.startOver].tap()

        XCTAssertTrue(
            app.tabBars.buttons["Closet"].firstMatch.waitForExistence(timeout: 20),
            "Start over should land in the app, not back on the screen it came from"
        )
        XCTAssertFalse(
            recoveryScreen.exists,
            "The recovery screen should be gone once the store opens"
        )

        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(
            staticText(Copy.emptyCloset).waitForExistence(timeout: 10),
            "The reopened store should be the empty closet, not a recovered one"
        )

        // The failure is spent: a plain launch is a normal launch, and the
        // closet it lands on starts empty rather than in recovery.
        app.terminate()
        launch([])

        XCTAssertTrue(
            staticText(Copy.composerHeadline).waitForExistence(timeout: 20),
            "A launch without the argument should reach the composer"
        )
        XCTAssertFalse(
            recoveryScreen.exists,
            "The simulated failure must not survive into the next launch"
        )

        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(
            staticText(Copy.emptyCloset).waitForExistence(timeout: 10),
            "The closet should still be empty after the relaunch"
        )
    }
}
