import Testing
import CoreGraphics
@testable import FitCheck

// MARK: - Fitted detent

/// Where a content-fitted sheet stops fitting its content: the height it
/// presents, and the ceiling past which it presents `.large` instead.
///
/// `FittedDetent.height(forContent:minimum:available:)` is pure and takes the
/// available height as an argument — the reason the decision can be made
/// without a screen. So there is no view body, no scene and no simulator
/// geometry here: only numbers going in and a detent height coming out, with
/// `nil` meaning `.large`.
@Suite("Fitted sheet detent")
struct FittedDetentTests {

    /// The height a sheet has to fit inside, in points.
    ///
    /// Passed in rather than read off the device, which is what the API is
    /// shaped for: nothing below depends on which iPhone the tests run on.
    private enum Screen {
        /// A portrait Pro Max, rounded.
        static let tall: CGFloat = 1000
        /// A portrait iPhone SE, rounded.
        static let short: CGFloat = 600
    }

    /// The floor a sheet is never presented below.
    private enum Floor {
        /// The default `fittedDetent` applies when a caller names none.
        static let standard: CGFloat = 160
        /// A caller's own floor, taller than the content it is applied to.
        static let raised: CGFloat = 300
    }

    /// The tallest height that still fits, computed the way the code computes
    /// it: the fraction is read from `FittedDetent.ceilingFraction`, which is
    /// internal and reachable through `@testable import`. The percentage
    /// itself is deliberately written nowhere in this file, so moving the
    /// constant moves these boundary assertions with it.
    private func ceiling(in available: CGFloat) -> CGFloat {
        available * FittedDetent.ceilingFraction
    }

    /// One reading: a measurement, a floor and a screen, with a label a
    /// failure prints.
    struct FittingCase: Sendable, CustomStringConvertible {
        let label: String
        let content: CGFloat
        let minimum: CGFloat
        let available: CGFloat

        var description: String { label }
    }

    private static let fittingCases = [
        FittingCase(
            label: "content above the floor",
            content: 400, minimum: Floor.standard, available: Screen.tall
        ),
        FittingCase(
            label: "content below the floor",
            content: 80, minimum: Floor.standard, available: Screen.tall
        ),
        FittingCase(
            label: "content exactly on the floor",
            content: Floor.standard, minimum: Floor.standard, available: Screen.tall
        ),
    ]

    /// The sheet takes its content's height, with the floor as a bottom limit —
    /// never the raw measurement, which a half-laid-out screen can report as
    /// zero.
    @Test("Content below the ceiling presents at its own height", arguments: Self.fittingCases)
    func fittingContentPresentsItsHeight(reading: FittingCase) throws {
        let testSubject = FittedDetent.self

        let height = try #require(
            testSubject.height(
                forContent: reading.content,
                minimum: reading.minimum,
                available: reading.available
            )
        )

        #expect(height == max(reading.content, reading.minimum))
    }

    /// The boundary is inclusive. At exactly the ceiling the sheet still takes
    /// its content's height; one point past it the last row would have nowhere
    /// to scroll, so it goes `.large`.
    @Test("A sheet exactly at the ceiling still fits, one point past it does not")
    func theCeilingIsInclusive() throws {
        let testSubject = FittedDetent.self
        let available = Screen.tall
        let ceiling = ceiling(in: available)

        let atCeiling = try #require(
            testSubject.height(
                forContent: ceiling, minimum: Floor.standard, available: available
            )
        )
        let pastCeiling = testSubject.height(
            forContent: ceiling + 1, minimum: Floor.standard, available: available
        )

        #expect(atCeiling == ceiling)
        #expect(pastCeiling == nil)
    }

    /// A floor is a promise to the caller, so it beats a shorter measurement —
    /// but it is not a licence to grow past the ceiling: a floor taller than
    /// the screen has nothing left to scroll either, so it asks for `.large`
    /// like any other oversize height.
    @Test("A floor taller than the content wins, and is itself capped")
    func theFloorWinsAndIsCapped() throws {
        let testSubject = FittedDetent.self
        let available = Screen.tall
        let floorPastTheCeiling = ceiling(in: available) + 1

        let raised = try #require(
            testSubject.height(
                forContent: 100, minimum: Floor.raised, available: available
            )
        )
        let overCeiling = testSubject.height(
            forContent: 100, minimum: floorPastTheCeiling, available: available
        )

        #expect(raised == Floor.raised)
        #expect(overCeiling == nil)
    }

    /// One screen with nothing known about its height yet, with the label a
    /// failure prints.
    struct UnlaidScreen: Sendable, CustomStringConvertible {
        let label: String
        let available: CGFloat

        var description: String { label }
    }

    private static let unlaidScreens = [
        UnlaidScreen(label: "zero", available: 0),
        UnlaidScreen(label: "negative", available: -Screen.tall),
    ]

    /// A scene that has not laid out reports zero, and a negative height is no
    /// more usable. Neither is evidence that the content is too tall, so the
    /// answer is the fitted height — the one answer that cannot clip — even for
    /// a measurement far past any real ceiling.
    @Test("A screen that has not laid out presents the fitted height", arguments: Self.unlaidScreens)
    func unlaidScreenStillPresentsItsContent(_ screen: UnlaidScreen) throws {
        let testSubject = FittedDetent.self
        // Several screens' worth, so this cannot pass by the content happening
        // to fit inside the ceiling.
        let content = Screen.tall * 4

        let height = try #require(
            testSubject.height(
                forContent: content, minimum: Floor.standard, available: screen.available
            )
        )

        #expect(height == content)
    }

    /// The reason the ceiling is a fraction rather than a number: the same
    /// content is comfortably inside a tall screen and past the ceiling of a
    /// short one, so one constant fixed in points could not serve both.
    @Test("The same content fits a tall screen and goes large on a short one")
    func theCeilingFollowsTheScreen() {
        let testSubject = FittedDetent.self
        let content = (ceiling(in: Screen.tall) + ceiling(in: Screen.short)) / 2

        let onTallScreen = testSubject.height(
            forContent: content, minimum: Floor.standard, available: Screen.tall
        )
        let onShortScreen = testSubject.height(
            forContent: content, minimum: Floor.standard, available: Screen.short
        )

        #expect(onTallScreen == content)
        #expect(onShortScreen == nil)
    }

    /// The fraction has to stay a fraction. At zero nothing ever fits and every
    /// sheet is `.large`; above one a `.height` detent could still be taller
    /// than the screen, which is the clipping this ceiling exists to prevent.
    /// Read from the constant, never restated here.
    @Test("The ceiling fraction stays a proper fraction")
    func theCeilingFractionIsAProperFraction() {
        let testSubject = FittedDetent.self

        #expect(testSubject.ceilingFraction > 0)
        #expect(testSubject.ceilingFraction <= 1)
    }
}
