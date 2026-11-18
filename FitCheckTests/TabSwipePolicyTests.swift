import Testing
@testable import FitCheck

/// The shell's refusal rule, argued as a value.
///
/// Each row is a surface and the verdict it has to earn: the five that already
/// answer a sideways drag keep it, plain content hands it to the shell, and the
/// reading modes take the whole screen. The reader that installs the
/// recognisers only fills these traits in, so this is where the rule is proved.
@Suite("Tab swipe policy")
struct TabSwipePolicyTests {

    /// One surface, its traits, and the verdict those traits have to produce.
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let traits: TabSwipePolicy.Traits
        let verdict: TabSwipePolicy.Verdict

        var testDescription: String { name }
    }

    /// A touch that lands on plain content: nothing under it drags sideways.
    private static let plain = TabSwipePolicy.Traits()

    static let cases: [Case] = [
        Case(
            name: "plain content takes the step",
            traits: plain,
            verdict: .takesTheStep
        ),
        Case(
            name: "a slider keeps its thumb's drag",
            traits: TabSwipePolicy.Traits(isSlider: true),
            verdict: .standsAside(.slider)
        ),
        Case(
            name: "a horizontal scroller keeps its pan",
            traits: TabSwipePolicy.Traits(isHorizontalScroller: true),
            verdict: .standsAside(.horizontalScroller)
        ),
        Case(
            name: "the tab bar keeps its lens's drag",
            traits: TabSwipePolicy.Traits(isTabBar: true),
            verdict: .standsAside(.tabBar)
        ),
        Case(
            name: "a saved look row keeps its swipe actions",
            traits: TabSwipePolicy.Traits(isSavedOutfitsList: true),
            verdict: .standsAside(.savedOutfitsList)
        ),
        Case(
            name: "a presented sheet is its own surface",
            traits: TabSwipePolicy.Traits(isUnderAPresentation: true),
            verdict: .standsAside(.presentation)
        ),
        Case(
            name: "a screen reader reads the drag instead",
            traits: TabSwipePolicy.Traits(readsTheScreen: true),
            verdict: .standsAside(.readsTheScreen)
        ),
        Case(
            name: "the screen reader outranks the control under the finger",
            traits: TabSwipePolicy.Traits(readsTheScreen: true, isSlider: true),
            verdict: .standsAside(.readsTheScreen)
        ),
        Case(
            name: "a control outranks the sheet it sits in",
            traits: TabSwipePolicy.Traits(isUnderAPresentation: true, isTabBar: true),
            verdict: .standsAside(.tabBar)
        ),
        Case(
            name: "a saved look outranks the sheet it sits in",
            traits: TabSwipePolicy.Traits(isUnderAPresentation: true, isSavedOutfitsList: true),
            verdict: .standsAside(.savedOutfitsList)
        ),
        Case(
            name: "a slider outranks the row it sits in",
            traits: TabSwipePolicy.Traits(isSlider: true, isHorizontalScroller: true),
            verdict: .standsAside(.slider)
        ),
        Case(
            name: "everything at once is still refused",
            traits: TabSwipePolicy.Traits(
                readsTheScreen: true,
                isUnderAPresentation: true,
                isSlider: true,
                isHorizontalScroller: true,
                isTabBar: true,
                isSavedOutfitsList: true
            ),
            verdict: .standsAside(.readsTheScreen)
        ),
    ]

    @Test("The shell steps only where nothing else owns the drag", arguments: cases)
    func verdict(for testCase: Case) {
        let testSubject = TabSwipePolicy.self

        #expect(testSubject.verdict(for: testCase.traits) == testCase.verdict)
    }

    /// The identifier is the agreement between the saved looks list and the
    /// reader: the view tags itself with it and the reader looks for it, so a
    /// rename on one side alone would silently give the rows back to the shell.
    @Test("The saved looks list is recognised by the identifier it carries")
    func savedOutfitsListIdentifier() {
        let testSubject = TabSwipePolicy.self

        #expect(testSubject.savedOutfitsListIdentifier == "savedOutfitsList")
    }
}
