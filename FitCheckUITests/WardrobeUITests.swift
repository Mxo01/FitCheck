import XCTest

/// The garment detail sheet against the seeded closet: the fields it lets a
/// person correct, and the one it deliberately keeps out of their hands.
final class WardrobeUITests: XCTestCase {

    /// The five garments `-seedCloset` inserts (see `FitCheckApp.seedGarments`).
    ///
    /// The wardrobe views publish no identifiers, so a grid cell is found by
    /// its garment name, which the thumbnail carries as its accessibility
    /// label. The name is matched inside the cell's composed label rather than
    /// as the whole of it: the category caption merges into the same label.
    private static let seededGarmentNames = [
        "Denim Jacket", "Beige Sweater", "White Tee", "Dark Trousers", "White Sneakers",
    ]

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // The row titles are asserted in English, so the launch pins the
        // language instead of inheriting whatever the simulator carries.
        app.launchArguments += [
            "-uiTesting",
            "-seedCloset",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        app.launch()

        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["5 items · background removed on device"]
                .waitForExistence(timeout: 10),
            "The seeded closet should load before a garment is tapped"
        )
    }

    /// Warmth is inferred and stays inferred: the sheet offers what a person
    /// can judge by eye — Season and Covers — and no Warmth row at all.
    func testDetailSheetShowsSeasonAndCoversWithoutWarmth() {
        let firstCell = app.buttons
            .matching(NSPredicate(
                format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@ "
                    + "OR label CONTAINS %@ OR label CONTAINS %@",
                argumentArray: Self.seededGarmentNames
            ))
            .firstMatch
        XCTAssertTrue(
            firstCell.waitForExistence(timeout: 5),
            "The first garment cell should be tappable in the grid"
        )
        firstCell.tap()

        XCTAssertTrue(
            app.buttons["Delete garment"].waitForExistence(timeout: 5),
            "Tapping the first garment should open its detail sheet"
        )
        XCTAssertTrue(
            app.staticTexts["Season"].exists,
            "Season stays editable in the detail sheet"
        )
        XCTAssertTrue(
            app.staticTexts["Covers"].exists,
            "Covers stays editable in the detail sheet"
        )
        XCTAssertFalse(
            app.staticTexts["Warmth"].exists,
            "Warmth is inferred, so the detail sheet offers no control for it"
        )
    }
}
