import XCTest

/// A sideways swipe across a tab's content changes no tab.
///
/// The shell used to carry a window-level swipe recogniser that walked the bar
/// one tab per drag. It is gone on purpose: a deliberate sideways drag belongs
/// to the screen under the finger — a row's swipe actions, a chip row, a slider
/// — and the bar is the one way across. This guard exists so the gesture cannot
/// come back unnoticed, and it reads the app the way a person does: the bar's
/// own selected item plus the first thing the tab draws.
final class TabNavigationUITests: XCTestCase {

    /// The four tabs, in the order the bar draws them.
    private enum Tab: String {
        case home = "Fit Check"
        case closet = "Closet"
        case outfits = "Outfits"
        case settings = "Settings"

        /// The first thing the tab draws, so a selection is read off the screen
        /// and not only off the bar. The saved look is a row, so it is found by
        /// its identifier; everything else is plain text.
        var marker: String {
            switch self {
            case .home: "Ready for a Fit Check?"
            case .closet: "5 items · background removed on device"
            case .outfits: "savedLook-Everyday Layers"
            case .settings: "Appearance"
            }
        }

        var markerIsControl: Bool { self == .outfits }
    }

    /// Left is forward, right is back — the direction the old shell read as one
    /// step along the bar.
    private enum Direction {
        case forward
        case back
    }

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-uiTesting", "-seedCloset",
            "-AppleLocale", "en_US",
        ]
        app.launch()
    }

    // MARK: - Reading the shell

    private var bar: XCUIElement { app.tabBars.firstMatch }

    private func tabButton(_ tab: Tab) -> XCUIElement {
        bar.buttons[tab.rawValue].firstMatch
    }

    private func markerElement(for tab: Tab) -> XCUIElement {
        tab.markerIsControl ? app.buttons[tab.marker] : app.staticTexts[tab.marker]
    }

    /// The selected tab, read off the bar and confirmed on the screen.
    ///
    /// Both halves matter: the bar is what a person checks first, and the
    /// screen is what proves the tab behind it actually moved.
    private func assertSelected(
        _ tab: Tab,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = tabButton(tab)
        XCTAssertTrue(
            button.waitForExistence(timeout: 10),
            "The \(tab.rawValue) tab should be in the bar",
            file: file,
            line: line
        )
        XCTAssertTrue(
            button.isSelected,
            "The bar should still have \(tab.rawValue) selected",
            file: file,
            line: line
        )
        XCTAssertTrue(
            markerElement(for: tab).firstMatch.waitForExistence(timeout: 10),
            "\(tab.rawValue) should still be the tab on screen",
            file: file,
            line: line
        )
    }

    // MARK: - The swipe

    /// A fast one-finger drag from one edge of the screen to the other, along
    /// the band the tab's own marker sits on.
    ///
    /// The marker's band is the plainest content the tab has: a text label owns
    /// no gesture of its own, so the drag is delivered whole and there is no
    /// refusal to explain a quiet result away. A drag that begins on a saved
    /// look row or a garment card would start something the screen owns, and
    /// passing then would prove nothing about the shell.
    private func swipeContent(of tab: Tab, toward direction: Direction) {
        let marker = markerElement(for: tab).firstMatch
        let band = marker.frame.midY / app.frame.height
        let leading = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: band))
        let trailing = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: band))

        switch direction {
        case .forward:
            trailing.press(
                forDuration: 0.05, thenDragTo: leading,
                withVelocity: .fast, thenHoldForDuration: 0
            )
        case .back:
            leading.press(
                forDuration: 0.05, thenDragTo: trailing,
                withVelocity: .fast, thenHoldForDuration: 0
            )
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - The promise

    /// The regression guard: a fast sideways drag on the content, in both
    /// directions, leaves the selected tab exactly where it was on more than
    /// one tab — so neither a first nor a last tab can be reached by accident.
    func testASidewaysSwipeOnTheContentChangesNoTab() {
        for tab in [Tab.home, Tab.closet] {
            tabButton(tab).tap()
            assertSelected(tab)

            for direction in [Direction.forward, .back] {
                swipeContent(of: tab, toward: direction)
                assertSelected(tab)
            }

            capture("82-\(tab.rawValue)-keeps-its-tab")
        }
    }

    /// The bar still works: a tap moves to the tab beside it, with the screen
    /// following. Without this, a shell that ignored every touch would pass the
    /// guard above.
    func testTappingATabStillSwitchesTheScreen() {
        assertSelected(.home)

        for tab in [Tab.closet, .outfits, .home] {
            tabButton(tab).tap()
            assertSelected(tab)
        }

        capture("82-tap-returns-home")
    }
}
