import XCTest

/// The Italian render set: the copy pass, read back off the running app.
///
/// `ScreenshotTour` finds its tabs by label, so it only runs in English and
/// cannot show what the Italian copy looks like. This drives the same screens
/// in Italian instead — the test launches the app in Italian itself, taps the
/// tab bar by index, and asserts on the copy it captures, which is what makes
/// the frames evidence rather than a gallery.
///
/// On demand, like the tour: it launches the app and proves no behaviour, so it
/// would only slow a normal run down. Regenerate the set with:
///
///     TEST_RUNNER_COPY_EVIDENCE=1 xcodebuild ... \
///       -only-testing:FitCheckUITests/CopyEvidenceUITests test
///
/// The Italian launch is the test's own. `-AppleLanguages` is what
/// `Locale.preferredLanguages` reads, and the app's language preference
/// defaults to "system", so the interface resolves to the Italian catalog
/// without anything being set by hand in a previous run.
final class CopyEvidenceUITests: XCTestCase {

    private var app: XCUIApplication!

    /// The tab bar's order is the app's, not its copy's: Fit Check, Closet,
    /// Outfits, Settings. An index survives the labels changing language, which
    /// is the whole reason this test can exist beside the English tour.
    private enum Tab: Int {
        case home, closet, outfits, settings
    }

    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["COPY_EVIDENCE"] == "1",
            "Set TEST_RUNNER_COPY_EVIDENCE=1 to capture the Italian render set"
        )
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-uiTesting",
            "-seedDemo",
            "-AppleLanguages", "(it)",
            "-AppleLocale", "it_IT",
        ]
        app.launch()
    }

    func testItalianCopyRendersAsAgreed() {
        // Home: the composer's headline is the one sentence that names the
        // product, so it is the first thing the interface has to get right.
        open(.home)
        XCTAssertTrue(
            app.staticTexts["Pronto per un Fit Check?"].waitForExistence(timeout: 10),
            "The composer should open in Italian"
        )
        shot("it-home-composer")

        closet()

        // Settings last on purpose: scrolling this page minimises the tab bar,
        // which takes its buttons out of the tree, so it is the one tab that
        // cannot be left and returned to afterwards.
        outfits()
        settings()
    }

    // MARK: Closet

    private func closet() {
        open(.closet)

        // The count line carries the word the pass changed — "elementi" became
        // "capi" — so waiting on it is also a first check of the copy.
        let count = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "sfondo rimosso"))
            .firstMatch
        XCTAssertTrue(
            count.waitForExistence(timeout: 10),
            "The closet should count capi in Italian"
        )
        shot("it-closet-grid")

        // The grid draws no garment names, so the detail is opened from the
        // list, whose first row is the same first garment the grid shows.
        app.segmentedControls.firstMatch.buttons.element(boundBy: 1).tap()
        app.staticTexts["Wool Socks"].firstMatch.tap()

        // The detail is a sheet of translated controls: its delete button is
        // what proves the sheet opened *and* that it speaks Italian.
        XCTAssertTrue(
            app.buttons["Elimina capo"].waitForExistence(timeout: 5),
            "The garment detail should read Italian"
        )
        shot("it-closet-detail")
        app.buttons["Fatto"].firstMatch.tap()
    }

    // MARK: Outfits

    private func outfits() {
        open(.outfits)

        // Rows carry an identifier rather than a word, so the first saved look
        // is found without depending on the name the seed gave it.
        let look = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "savedLook-"))
            .firstMatch
        XCTAssertTrue(
            look.waitForExistence(timeout: 10),
            "The demo seed should carry saved looks"
        )
        look.tap()

        let wear = app.buttons["savedLookWear"]
        XCTAssertTrue(
            wear.waitForExistence(timeout: 5),
            "Tapping a saved look should open its sheet"
        )
        XCTAssertTrue(
            wear.label.contains("indossato"),
            "The look sheet should read Italian, not “\(wear.label)”"
        )
        shot("it-outfits-look-sheet")
        dismissSheet()
    }

    // MARK: Settings

    private func settings() {
        open(.settings)

        // "Aspetto" is the first caption on the page, and the name the
        // appearance control is labelled with at every text size.
        XCTAssertTrue(
            app.staticTexts["Aspetto"].firstMatch.waitForExistence(timeout: 10),
            "Settings should read Italian"
        )
        shot("it-settings-top")

        // The data section sits below three cards. The frame waits on the
        // caption instead of counting swipes, because at the accessibility
        // sizes the same page is several screens taller. It scrolls until the
        // caption is *hittable*, not merely present: `exists` is true for a
        // row that is in the tree but still below the fold, so the loop
        // stopped short of the frame it was meant to capture.
        let privacy = app.staticTexts["Dati e privacy"]
        for _ in 0..<10 where !privacy.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(
            privacy.waitForExistence(timeout: 5),
            "Data & Privacy should be reachable in Italian"
        )
        shot("it-settings-data-privacy")
    }

    // MARK: Plumbing

    private func open(_ tab: Tab) {
        app.tabBars.buttons.element(boundBy: tab.rawValue).tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Tapping the dimmed strip above a sheet is the system's own dismissal,
    /// and unlike a swipe it cannot be swallowed by the sheet's content.
    ///
    /// At the accessibility sizes the sheet grows until that strip is a sliver
    /// at the top of the screen and the drag indicator is not in the tree at
    /// all, so the strip is measured rather than assumed and the sheet's own
    /// top edge is dragged down when there is no strip left to tap — the
    /// dismissal the reader performs by hand at that size.
    private func dismissSheet() {
        let screen = app.frame
        let sheet = app.otherElements["savedLookSheet"]
        let strip = screen.height > 0 ? sheet.frame.minY / screen.height : 0

        // A strip thinner than a status bar's height is not a target: the tap
        // would land on the sheet, or on the status bar, and dismiss nothing.
        if strip > 0.1 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: strip / 2)).tap()
        }

        if sheet.exists {
            sheet
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
                .press(
                    forDuration: 0.2,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)),
                    withVelocity: .slow,
                    thenHoldForDuration: 0.2
                )
        }

        XCTAssertTrue(
            sheet.waitForNonExistence(timeout: 5),
            "The look sheet should come back down"
        )
    }
}
