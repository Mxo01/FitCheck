import XCTest

/// Exercises the closet against a seeded store — the grid, the detail sheet,
/// selection, and both deletion paths.
final class ClosetUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-seedCloset"]
        app.launch()

        app.tabBars.buttons["Closet"].firstMatch.tap()
        // No title and no Select button to wait on: the count line is what
        // says the seeded garments have loaded.
        XCTAssertTrue(
            app.staticTexts["5 items · background removed on device"]
                .waitForExistence(timeout: 10)
        )
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSeededGarmentsAppear() {
        XCTAssertTrue(app.staticTexts["5 items · background removed on device"].exists)
        capture("closet-grid-seeded")
    }

    /// Selection is entered by press-and-hold, not by a button — and the hold
    /// must select the garment it started on rather than just flipping the
    /// mode. A release that also counted as a tap would toggle it straight
    /// back off, leaving "0 selected".
    func testPressAndHoldStartsSelection() {
        XCTAssertFalse(app.buttons["Select"].exists, "The Select button is gone")

        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Denim Jacket"].firstMatch.press(forDuration: 0.9)

        XCTAssertTrue(
            app.staticTexts["1 selected"].waitForExistence(timeout: 5),
            "Holding a garment should select exactly that one"
        )
        XCTAssertTrue(
            app.buttons["Cancel"].exists,
            "The selection toolbar should replace the tab bar"
        )
        capture("closet-hold-to-select")

        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["5 items · background removed on device"]
                .waitForExistence(timeout: 5),
            "Cancel should leave selection mode"
        )
    }

    /// Keeping the finger down after the hold and dragging on adds every
    /// garment it crosses — the reason each cell publishes its frame.
    func testDraggingAfterTheHoldSelectsMore() {
        app.buttons["List layout"].firstMatch.tap()

        // Newest first, so this drag runs down the first three rows.
        app.staticTexts["White Sneakers"].firstMatch.press(
            forDuration: 0.7,
            thenDragTo: app.staticTexts["White Tee"].firstMatch,
            withVelocity: .slow,
            thenHoldForDuration: 0.3
        )

        XCTAssertTrue(
            app.staticTexts["3 selected"].waitForExistence(timeout: 5),
            "The drag should pick up the rows it passes over"
        )
        capture("closet-drag-to-select")
    }

    /// The selection toolbar stands in for the tab bar, so it belongs where
    /// the tab bar was — not floating above it with a band of dead space
    /// underneath.
    func testSelectionToolbarLandsWhereTheTabBarWas() {
        // The tab bar *element* runs to the bottom of the screen, so it says
        // nothing about where the floating pill is drawn. Its items do.
        let tabItem = app.tabBars.buttons["Closet"].firstMatch.frame

        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Denim Jacket"].firstMatch.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))

        let action = app.buttons["Cancel"].firstMatch.frame
        XCTAssertEqual(
            action.maxY, tabItem.maxY, accuracy: 4,
            "The toolbar's actions should sit where the tab bar's items did"
        )
    }

    /// A normal tap must still open the detail sheet — the hold's release is
    /// the only tap that gets swallowed.
    func testTapStillOpensTheDetailSheet() {
        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["White Tee"].firstMatch.tap()

        XCTAssertTrue(
            app.buttons["Delete garment"].waitForExistence(timeout: 5),
            "Tapping a garment should open its detail sheet"
        )
    }

    func testListLayoutShowsGarmentNames() {
        app.buttons["List layout"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Denim Jacket"].waitForExistence(timeout: 5),
            "List layout should show garment names"
        )
        capture("closet-list-layout")
    }

    /// Emptying a category is a different nothing from an empty closet, and it
    /// needs a way back: the chip that caused it is easy to miss.
    func testEmptyingAFilteredCategoryExplainsItself() {
        app.buttons["Outerwear"].firstMatch.tap()
        app.staticTexts["1 item · background removed on device"]
            .waitForExistence(timeout: 5)

        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Denim Jacket"].firstMatch.press(forDuration: 0.9)

        // Wait for the hold to land before acting on it. Assuming it had made
        // this flaky under load: the rest of the test ran against a selection
        // that wasn't there yet.
        XCTAssertTrue(
            app.staticTexts["1 selected"].waitForExistence(timeout: 5),
            "The hold should select the only outerwear garment"
        )
        app.buttons["Delete selected garments"].firstMatch.tap()
        app.buttons["Delete 1"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["No garments in this category"].waitForExistence(timeout: 5),
            "An emptied filter should say so, not claim the closet is empty"
        )
        XCTAssertFalse(
            app.staticTexts["Your closet is empty"].exists,
            "Four garments remain in other categories"
        )
        capture("closet-empty-filter")

        app.buttons["Show all garments"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["4 items · background removed on device"]
                .waitForExistence(timeout: 5),
            "Clearing the filter should bring the rest back"
        )
    }

    func testCategoryFilterNarrowsTheGrid() {
        app.buttons["Shoes"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["1 item · background removed on device"]
                .waitForExistence(timeout: 5),
            "Filtering to Shoes should leave one garment"
        )
        capture("closet-filtered")
    }

    /// The detail sheet is presented above the root, so its confirmation used
    /// to render behind the sheet — the trash button did nothing and the
    /// garment could never be deleted from here.
    func testDeletingAGarmentFromTheDetailSheet() {
        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Denim Jacket"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Colour palette"].waitForExistence(timeout: 5)
                || app.buttons["Done"].waitForExistence(timeout: 5),
            "Detail sheet should open"
        )
        capture("detail-sheet")

        app.buttons["Delete garment"].firstMatch.tap()

        // The confirmation must be reachable from inside the sheet.
        XCTAssertTrue(
            app.buttons["Delete Garment"].waitForExistence(timeout: 5),
            "Confirmation should appear above the sheet"
        )
        capture("detail-delete-confirm")

        app.buttons["Delete Garment"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["4 items · background removed on device"]
                .waitForExistence(timeout: 5),
            "The garment should be gone from the closet"
        )
        capture("closet-after-delete")
    }

    func testCancellingTheDeleteKeepsTheGarment() {
        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Beige Sweater"].firstMatch.tap()
        app.buttons["Delete garment"].firstMatch.tap()

        XCTAssertTrue(app.buttons["Delete Garment"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()

        // Raising the alert closes the detail sheet, so cancelling lands back
        // in the closet — with the garment untouched.
        XCTAssertTrue(
            app.staticTexts["5 items · background removed on device"]
                .waitForExistence(timeout: 5),
            "Nothing should have been deleted"
        )
        XCTAssertTrue(
            app.staticTexts["Beige Sweater"].exists,
            "The garment should still be listed"
        )
    }

    func testBulkDeleteRemovesSelectedGarments() {
        app.buttons["List layout"].firstMatch.tap()
        app.staticTexts["Denim Jacket"].firstMatch.press(forDuration: 0.9)

        XCTAssertTrue(
            app.buttons["Cancel"].waitForExistence(timeout: 5),
            "Selection toolbar should replace the tab bar"
        )
        // No Select All any more: the rest are picked up one at a time.
        for name in ["Beige Sweater", "White Tee", "Dark Trousers", "White Sneakers"] {
            app.staticTexts[name].firstMatch.tap()
        }
        XCTAssertTrue(
            app.staticTexts["5 selected"].waitForExistence(timeout: 5),
            "All five garments should be selected"
        )
        capture("closet-selection")

        app.buttons["Delete selected garments"].firstMatch.tap()

        XCTAssertTrue(
            app.buttons["Delete 5"].waitForExistence(timeout: 5),
            "Confirmation should name how many garments go"
        )
        app.buttons["Delete 5"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Your closet is empty"].waitForExistence(timeout: 5),
            "Bulk delete should empty the closet"
        )
        capture("closet-after-bulk-delete")
    }

    /// Saved looks are deleted with the system's trailing swipe; the row
    /// carries no delete button of its own any more.
    func testSwipingASavedOutfitDeletesIt() {
        app.tabBars.buttons["Outfits"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["Everyday Layers"].waitForExistence(timeout: 5),
            "The seeded look should be listed"
        )
        capture("outfits-seeded")

        app.cells.firstMatch.swipeLeft()
        XCTAssertTrue(
            app.buttons["Delete"].waitForExistence(timeout: 5),
            "Swiping left should reveal Delete"
        )
        capture("outfits-swipe-revealed")

        app.buttons["Delete"].firstMatch.tap()

        // Deleting a saved look asks first, like every other destructive path.
        XCTAssertTrue(
            app.buttons["Delete Outfit"].waitForExistence(timeout: 5),
            "The swipe should raise the same confirmation"
        )
        app.buttons["Delete Outfit"].firstMatch.tap()

        XCTAssertTrue(
            app.staticTexts["No saved outfits"].waitForExistence(timeout: 5),
            "The look should be gone"
        )
    }
}
