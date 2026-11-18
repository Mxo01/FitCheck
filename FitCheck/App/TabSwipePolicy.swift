import Foundation

/// What the shell does with a sideways swipe, decided from the surface it
/// began on rather than from the recogniser that saw it.
///
/// The rule is traits in, verdict out. Every question it asks is a value — is
/// this a slider, does the scroll view under it move sideways, is a sheet up —
/// so the unit target can argue with it directly, and the reader that holds the
/// UIKit recognisers is left with nothing but plumbing: fill a `Traits`, ask
/// the policy, forward the step when the answer is `takesTheStep`.
///
/// The refusals are deliberate and up front rather than left to whichever
/// gesture wins the race. A sideways drag is already spoken for on the saved
/// looks list (a row opens its own actions), the tab bar (its lens follows a
/// finger across it), a slider (the thumb is dragged), and any horizontal
/// scroller — the closet's chip row, a carousel. Anything else is the shell's,
/// including the closet's grid and list: they scroll vertically, so a sideways
/// drag across them asks for another tab.
///
/// The closet garment card is outside this rule rather than refused by it. Its
/// press-and-drag starts selection and takes the touch before a window
/// recogniser is offered it, so it needs no trait and no verdict could give the
/// drag back. A swipe across the closet starts on its plain bands instead.
enum TabSwipePolicy {

    /// The surface under the finger, as far as this rule is concerned.
    ///
    /// Every field is an observation, never a decision: the reader fills them in
    /// and the verdict is worked out in one place.
    struct Traits: Equatable, Sendable {
        /// VoiceOver or Switch Control is running: a one-finger sideways drag
        /// reads the screen, so nothing on it belongs to the shell.
        var readsTheScreen = false
        /// A sheet, a cover or an alert is presented over the tabs.
        var isUnderAPresentation = false
        /// The touch starts on a control that drags its own thumb.
        var isSlider = false
        /// A scroll view between the touch and the window can move sideways.
        var isHorizontalScroller = false
        /// The touch starts on the tab bar.
        var isTabBar = false
        /// The touch starts inside the saved looks list, whose rows carry
        /// swipe actions. Observed by identifier, never by cell type: the
        /// closet's grid and list are built from the same kinds of cell.
        var isSavedOutfitsList = false
    }

    /// What the shell does with a swipe that began on these traits.
    enum Verdict: Equatable, Sendable {
        /// Nothing under the finger claims a sideways drag: one step.
        case takesTheStep
        /// Something already answers this drag, and keeps it whole.
        case standsAside(Reason)
    }

    /// Which surface the shell stood aside for.
    enum Reason: Equatable, Sendable, CaseIterable {
        case readsTheScreen
        case slider
        case horizontalScroller
        case tabBar
        case savedOutfitsList
        case presentation
    }

    /// The identifier the saved looks list carries, so the reader can recognise
    /// its rows from the hierarchy without knowing how `List` builds them, and
    /// the list itself does not have to leak a `UICollectionViewCell` type test.
    static let savedOutfitsListIdentifier = "savedOutfitsList"

    /// The rule, in one order.
    ///
    /// The order is precedence, not performance: a touch can sit on several of
    /// these at once — a slider inside a presented sheet, a row under a screen
    /// reader — and the verdict names the one that made the shell stand aside.
    /// The screen reader comes first because it is the reason no drag on the
    /// screen is the shell's at all; the surfaces follow in the order a finger
    /// would meet them, and the presentation last because it is the widest.
    static func verdict(for traits: Traits) -> Verdict {
        if traits.readsTheScreen { return .standsAside(.readsTheScreen) }
        if traits.isSlider { return .standsAside(.slider) }
        if traits.isHorizontalScroller { return .standsAside(.horizontalScroller) }
        if traits.isTabBar { return .standsAside(.tabBar) }
        if traits.isSavedOutfitsList { return .standsAside(.savedOutfitsList) }
        if traits.isUnderAPresentation { return .standsAside(.presentation) }
        return .takesTheStep
    }
}
