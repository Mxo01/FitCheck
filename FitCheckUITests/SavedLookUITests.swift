import XCTest

/// Exercises the saved-look sheet against the seeded store: a look opens to
/// every piece it holds, and the two things a look is for — wearing it again
/// and letting it go — both work from there.
final class SavedLookUITests: XCTestCase {

    /// The identifiers the outfits row and the sheet publish. The sheet is one
    /// accessibility container, so its children are queried from within it: the
    /// row behind it carries labels of its own.
    private enum Identifier {
        static let sheet = "savedLookSheet"
        static let wear = "savedLookWear"
        static let delete = "savedLookDelete"

        static func row(_ name: String) -> String {
            "savedLook-\(name)"
        }

        static func piece(_ name: String) -> String {
            "savedLookPiece-\(name)"
        }
    }

    /// What `-seedCloset` puts in the store: one look holding the first three
    /// garments, saved with the conditions it recorded.
    private enum Seed {
        static let name = "Everyday Layers"
        static let weather = "16°C overcast"
        static let garments = ["Denim Jacket", "Beige Sweater", "White Tee"]
    }

    /// The English this suite asserts in, forced through the app's own launch
    /// arguments rather than inherited from whichever simulator is booted.
    private enum Language {
        static let code = "en"
        static let locale = "en_US"
    }

    private static let wearTitle = "Wore it today"
    private static let wornConfirmation = "Marked as worn"
    private static let deleteTitle = "Delete Outfit"
    private static let emptyState = "No saved outfits"
    /// The closet's own count line, which is what says the garments outlived
    /// the look that held them.
    private static let seededClosetCount = "5 items · background removed on device"

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-uiTesting", "-seedCloset",
            "-AppleLanguages", "(\(Language.code))",
            "-AppleLocale", Language.locale,
        ]
        app.launch()

        app.tabBars.buttons["Outfits"].firstMatch.tap()
        XCTAssertTrue(
            savedLookRow.waitForExistence(timeout: 10),
            "The seeded look should be listed on the Outfits tab"
        )
    }

    /// The line the sheet draws under the look's name, built with the same
    /// format style and locale `Outfit.metaLabel` uses instead of hand-written:
    /// the date moves with the day the suite runs.
    private var savedMetaLine: String {
        let date = Date.now.formatted(
            .dateTime.day().month(.abbreviated).locale(Locale(identifier: Language.code))
        )
        return "Saved \(date) · \(Seed.weather)"
    }

    private var savedLookRow: XCUIElement {
        app.buttons[Identifier.row(Seed.name)].firstMatch
    }

    private var savedLookSheet: XCUIElement {
        app.descendants(matching: .any)[Identifier.sheet].firstMatch
    }

    /// One of the sheet's children, by the identifier it publishes.
    private func child(_ identifier: String) -> XCUIElement {
        savedLookSheet.descendants(matching: .any)[identifier].firstMatch
    }

    private func openSavedLook() {
        savedLookRow.tap()
        XCTAssertTrue(
            savedLookSheet.waitForExistence(timeout: 5),
            "Tapping the look's row should open its sheet"
        )
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The row is only a four-tile summary, so the sheet is the one place the
    /// look is shown in full — all three pieces, the conditions it was saved
    /// with, and both actions.
    func testTheSheetShowsTheLookAndEveryPiece() {
        openSavedLook()
        let sheet = savedLookSheet

        XCTAssertTrue(
            sheet.staticTexts[Seed.name].waitForExistence(timeout: 5),
            "The sheet should be titled with the look's name"
        )
        XCTAssertTrue(
            sheet.staticTexts[savedMetaLine].exists,
            "The sheet should carry the date and the conditions the look was saved with"
        )

        for garment in Seed.garments {
            let piece = child(Identifier.piece(garment))
            XCTAssertTrue(piece.exists, "The sheet should list \(garment)")
            XCTAssertTrue(
                piece.label.hasPrefix("\(garment),"),
                "The row for \(garment) should name the garment it draws"
            )
        }

        let wear = child(Identifier.wear)
        XCTAssertTrue(wear.exists, "The sheet should offer to wear the look again")
        XCTAssertEqual(wear.label, Self.wearTitle)

        let delete = child(Identifier.delete)
        XCTAssertTrue(delete.exists, "The sheet should offer to delete the look")
        XCTAssertEqual(delete.label, Self.deleteTitle)

        capture("saved-look-sheet")
    }

    /// Wearing records every piece and confirms it; deleting asks first and
    /// takes only the look, because the garments belong to the closet.
    func testWearingAndDeletingFromTheSheet() {
        openSavedLook()
        child(Identifier.wear).tap()

        let worn = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", Self.wornConfirmation))
            .firstMatch
        XCTAssertTrue(
            worn.waitForExistence(timeout: 5),
            "Wearing the look should confirm it on screen"
        )
        capture("saved-look-worn")

        // The toast sits against the top edge, over the list; waiting it out
        // keeps the next tap on the look's row instead of on the toast.
        XCTAssertTrue(
            worn.waitForNonExistence(timeout: 6),
            "The worn confirmation should clear on its own"
        )

        openSavedLook()
        child(Identifier.delete).tap()

        let confirmation = app.buttons[Self.deleteTitle].firstMatch
        XCTAssertTrue(
            confirmation.waitForExistence(timeout: 5),
            "Deleting a look should ask first"
        )
        confirmation.tap()

        XCTAssertTrue(
            app.staticTexts[Self.emptyState].waitForExistence(timeout: 5),
            "The deleted look should leave the saved-outfits empty state"
        )
        capture("saved-look-deleted")

        XCTAssertTrue(
            app.buttons[Identifier.row(Seed.name)].waitForNonExistence(timeout: 5),
            "The look's row should be gone"
        )

        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts[Self.seededClosetCount].waitForExistence(timeout: 5),
            "Deleting a look must leave its garments in the closet"
        )
    }
}
