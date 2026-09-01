import XCTest

/// Focused checks on the Settings controls that carry state.
final class SettingsUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Start from a clean in-memory closet and a throwaway defaults
        // domain, so the suite doesn't assert against leftover state.
        app.launchArguments += ["-uiTesting"]
        app.launch()
        app.tabBars.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 10))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTimePickerOpensAWheel() {
        app.datePickers.firstMatch.tap()

        // The compact style expands into a wheel; pickerWheels only exist once
        // it is open.
        XCTAssertTrue(
            app.pickerWheels.firstMatch.waitForExistence(timeout: 5),
            "Tapping the time should open a scrollable wheel"
        )
        capture("settings-time-wheel")
    }

    func testAppearanceSwitchesToLight() {
        app.buttons["Light"].firstMatch.tap()
        capture("settings-light-mode")

        XCTAssertTrue(
            app.staticTexts["Appearance"].exists,
            "Settings should stay on screen after switching appearance"
        )
    }
}
