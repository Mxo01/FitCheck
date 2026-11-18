import SwiftUI
import UIKit

/// A horizontal swipe across a tab's content selects the tab beside it.
///
/// The gesture belongs to the shell, so Fit Check, the closet, the looks and
/// Settings all get it from one place and no screen carries gesture code of its
/// own. It watches and never takes: the system's bar stays untouched, no
/// `UITabBarController` delegate is replaced, and `cancelsTouchesInView` is off,
/// so every touch still reaches the view under the finger.
///
/// Watching is also why it has to stand aside deliberately. A sideways drag is
/// already spoken for in five places — the closet's chip row scrolls, a saved
/// look row swipes open its actions, the cold-sensitivity slider drags its own
/// thumb, the bar's lens follows a finger across it, and a sheet is its own
/// surface — so the delegate below refuses a swipe that starts on any of them
/// rather than competing for the drag. Nothing it refuses is cancelled or
/// delayed: the view that owns the drag keeps it whole.
///
/// Which touches those are is not decided here: `TabSwipePolicy` holds the rule
/// as traits in and verdict out, so the rule is unit-tested and this file only
/// fills the traits in from the view hierarchy it is looking at. Everything the
/// policy allows is the shell's, including the closet's grid and list — they
/// scroll vertically, not sideways, and their cards claim nothing.
///
/// The closet's garment-card drag is the one surface deliberately *not*
/// modelled. A card's press-and-drag selection is its own recogniser and takes
/// the touch before a window recogniser can be handed it, so refusing it here
/// would only mean refusing the grid around it — and that would leave the
/// closet without the swipe at all. The card keeps its drag; a swipe across the
/// closet starts on its plain bands, as the UI test does.
///
/// Under VoiceOver and Switch Control a one-finger sideways drag is how the
/// screen is read, so the recognisers stay out of it entirely and the bar
/// remains their way across.
///
/// The direction-to-tab mapping is not here: the swipe reports one step forward
/// or back, and `AppState.Tab.adjacent(by:)` is the single place that says what
/// the next tab is — including the `nil` at either end that makes it never wrap.
struct TabSwipeReader: UIViewRepresentable {
    /// One step along the bar: `1` is the next tab, `-1` the previous.
    let onSwipe: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSwipe: onSwipe) }

    func makeUIView(context: Context) -> UIView {
        let anchor = WindowAnchor()
        anchor.onWindow = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return anchor
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onSwipe = onSwipe
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSwipe: (Int) -> Void

        /// One finger, sixty points sideways: any less is a sloppy tap on a card
        /// rather than a request for another tab. The system's own swipe
        /// threshold is undocumented, so the shell states its own on top of it.
        private static let minimumTravel: CGFloat = 60

        /// Left is forward: the content leaves to the left and the tab after it
        /// arrives from the right, which is the order the bar draws.
        private static let steps: [(direction: UISwipeGestureRecognizer.Direction, step: Int)] = [
            (.left, 1),
            (.right, -1),
        ]

        private weak var window: UIWindow?
        private var swipes: [TabSwipeGestureRecognizer] = []

        init(onSwipe: @escaping (Int) -> Void) {
            self.onSwipe = onSwipe
        }

        /// One pair of recognisers per window, moved when SwiftUI hands the view
        /// to another window rather than stacked on top of the previous.
        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            detach()

            for entry in Self.steps {
                let swipe = TabSwipeGestureRecognizer(
                    target: self,
                    action: #selector(handleSwipe(_:))
                )
                swipe.direction = entry.direction
                swipe.numberOfTouchesRequired = 1
                // The touch belongs to whatever is under the finger: this must
                // neither cancel it nor hold its end back.
                swipe.cancelsTouchesInView = false
                swipe.delaysTouchesEnded = false
                swipe.delegate = self
                window.addGestureRecognizer(swipe)
                swipes.append(swipe)
            }

            self.window = window
        }

        func detach() {
            for swipe in swipes { swipe.view?.removeGestureRecognizer(swipe) }
            swipes = []
            window = nil
        }

        @objc private func handleSwipe(_ swipe: TabSwipeGestureRecognizer) {
            guard swipe.state == .ended,
                  let travel = swipe.horizontalTravel,
                  travel >= Self.minimumTravel,
                  let step = Self.steps.first(where: { $0.direction == swipe.direction })?.step
            else { return }

            onSwipe(step)
        }

        /// A scroll view's own pan shares the drag with this one: every tab's
        /// content scrolls, that pan begins on the same touch, and refusing to
        /// recognise alongside it left the swipe dead on all four tabs.
        ///
        /// Sharing is safe because anything that owns a sideways drag was
        /// already refused the touch below: this grants coexistence with a
        /// vertical scroll, never with a row or a control that wants the drag
        /// for itself.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            return true
        }

        /// Only a touch that starts on plain content is worth watching.
        ///
        /// The refusal is deliberate and up front, not left to whatever wins
        /// the race: at the end of a drag this recogniser competes with a List
        /// row, the bar's lens, a slider's thumb and the chip row's own pan,
        /// and the touch is gone before the swipe can be told apart from them.
        /// Standing aside on the first touch keeps the rosette of simultaneous
        /// recognition for the vertical scroll it is actually needed for.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard let view = touch.view else { return false }
            return TabSwipePolicy.verdict(for: Self.traits(for: view)) == .takesTheStep
        }

        /// A one-finger sideways drag reads the screen under these, so the
        /// shell's swipe would be intercepted at the reader's expense.
        private static var isReadingScreen: Bool {
            UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        }

        /// Everything the policy asks about the surface under the finger,
        /// measured from the view and the views it sits in.
        ///
        /// The saved looks are recognised by identifier rather than by type:
        /// every `List` row is a collection-view cell, and refusing the type
        /// would refuse the closet's grid and list along with them.
        private static func traits(for view: UIView) -> TabSwipePolicy.Traits {
            var traits = TabSwipePolicy.Traits(
                readsTheScreen: isReadingScreen,
                isUnderAPresentation: isUnderAPresentation(view)
            )

            var current: UIView? = view
            while let candidate = current {
                if candidate is UISlider { traits.isSlider = true }
                if candidate is UITabBar { traits.isTabBar = true }
                if candidate.accessibilityIdentifier == TabSwipePolicy.savedOutfitsListIdentifier {
                    traits.isSavedOutfitsList = true
                }
                if let scrollView = candidate as? UIScrollView,
                   scrollsHorizontally(scrollView) {
                    traits.isHorizontalScroller = true
                }
                current = candidate.superview
            }

            return traits
        }

        /// A scroll view is the finger's when it can move sideways: the closet's
        /// chip row, a paging carousel. The vertical ones — every tab's content —
        /// are not, and a sideways drag across them is still the shell's.
        private static func scrollsHorizontally(_ scrollView: UIScrollView) -> Bool {
            if scrollView.alwaysBounceHorizontal || scrollView.isPagingEnabled { return true }
            if let collection = scrollView as? UICollectionView,
               (collection.collectionViewLayout as? UICollectionViewFlowLayout)?.scrollDirection
                == .horizontal {
                return true
            }
            // A point of slack absorbs the fractional rounding a layout leaves
            // behind; a content column that is genuinely wider is not slack.
            return scrollView.contentSize.width > scrollView.bounds.width + 1
        }

        /// A sheet, a cover or an alert is presented over the tabs and owns the
        /// whole screen while it is up: a drag inside one never reaches the bar.
        private static func isUnderAPresentation(_ view: UIView) -> Bool {
            guard let root = view.window?.rootViewController else { return false }
            return root.presentedViewController != nil
        }
    }
}

/// An invisible view whose only job is to notice the window it lands in: a
/// recogniser has to live on the window to see a swipe anywhere on screen.
///
/// It takes no touches of its own, and both shell arguments share it.
final class WindowAnchor: UIView {
    var onWindow: ((UIWindow) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { onWindow?(window) }
    }
}

/// The system's swipe, with the one thing it does not publish: where the finger
/// came down, and so how far it travelled.
private final class TabSwipeGestureRecognizer: UISwipeGestureRecognizer {
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if start == nil { start = touches.first?.location(in: view) }
        super.touchesBegan(touches, with: event)
    }

    override func reset() {
        super.reset()
        start = nil
    }

    /// How far the finger travelled sideways from where it came down. `nil`
    /// before a touch lands and after `reset()`.
    var horizontalTravel: CGFloat? {
        guard let start, let view else { return nil }
        return abs(location(in: view).x - start.x)
    }
}
