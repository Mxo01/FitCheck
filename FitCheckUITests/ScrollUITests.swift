import XCTest

/// The pages that hold a lot of content have to scroll.
///
/// This exists because they stopped: a `LongPressGesture` attached to the
/// closet cells silently killed the scroll view, because SwiftUI holds the
/// touch while it decides whether the press wins and a flick is over before
/// that resolves. Nothing else caught it — every other test looks at the top
/// of the screen.
final class ScrollUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // The demo closet, purely for volume: 39 garments is well past a
        // screenful in either layout.
        app.launchArguments += ["-uiTesting", "-seedDemo"]
        app.launch()
    }

    /// Compares what is on screen rather than naming a garment, so the check
    /// survives any change to the seed.
    private func visibleLabels() -> [String] {
        app.staticTexts.allElementsBoundByIndex.map { $0.label }
    }

    func testTheClosetGridScrolls() {
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["39 items · background removed on device"]
            .waitForExistence(timeout: 10))

        // Grid cells are images with no labels, so nothing useful changes in
        // the accessibility tree. The count line scrolls with the content, so
        // where it sits is the measurement.
        let countLine = app.staticTexts["39 items · background removed on device"]
        let before = countLine.frame.minY
        for _ in 0..<4 { app.swipeUp() }

        XCTAssertLessThan(countLine.frame.minY, before - 50, "The grid must scroll")
    }

    func testTheClosetListScrolls() {
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.buttons["List layout"].waitForExistence(timeout: 10))
        app.buttons["List layout"].firstMatch.tap()

        let before = visibleLabels()
        for _ in 0..<4 { app.swipeUp() }

        XCTAssertNotEqual(before, visibleLabels(), "The list must scroll")
    }

    /// And the last garment must be reachable, not parked under the floating
    /// tab bar.
    func testTheBottomOfTheClosetIsReachable() {
        app.tabBars.buttons["Closet"].firstMatch.tap()
        XCTAssertTrue(app.buttons["List layout"].waitForExistence(timeout: 10))
        app.buttons["List layout"].firstMatch.tap()

        for _ in 0..<14 { app.swipeUp() }

        let oldest = app.staticTexts["Relaxed Cotton T-Shirt"]
        XCTAssertTrue(oldest.exists, "Scrolling should reach the oldest garment")
        XCTAssertTrue(oldest.isHittable, "…and it should not sit under the tab bar")
    }

    func testTheOutfitsTabScrolls() {
        app.tabBars.buttons["Outfits"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Office Monday"].waitForExistence(timeout: 10))

        // Four saved looks no longer fit on one screen, so the last one starts
        // below the fold: the swipe is part of the check now, because reaching
        // it is what proves the list scrolls rather than merely renders.
        let last = app.staticTexts["Saturday Errands"]
        var swipes = 0
        while !last.isHittable, swipes < 4 {
            app.swipeUp()
            swipes += 1
        }

        XCTAssertTrue(last.exists)
        XCTAssertTrue(last.isHittable, "The last saved look must not sit under the tab bar")
    }
}
