import Testing
import Foundation
import SwiftData
@testable import FitCheck

/// These tests never ask the stylist for a look, so the seam only has to be
/// satisfied: this answer is never reached by any of them.
private struct SilentGenerator: OutfitGenerating {
    func generate(_ request: OutfitGenerator.Request) async -> GenerationOutcome {
        .unavailable(.notEnabled)
    }
}

/// Which of the two looks holds the garment a test deletes.
enum Holder: Sendable {
    /// A piece only the complete look holds.
    case onScreen
    /// A piece only the partial look holds.
    case partial
}

/// The home tab keeps two looks alive — the one on screen and the partial one
/// the model would wear anyway — and everything in them has already been
/// shown. Generating again is a skip, so those pieces have to leave the pool.
/// The dialog is the other promise: a destructive removal waits for a yes.
/// Both live in `AppState` so both are tested here rather than through a view.
@MainActor
@Suite("App state")
struct AppStateTests {

    private enum Fixture {
        static let message = "“Wool Coat” will be removed from your closet."
        static let action = "Delete Garment"
        /// Tee, jeans, sneakers and boots: the two pieces the looks share are
        /// counted once.
        static let distinctPiecesShown = 4
        static let runsBeforeAnyAnswer = 0
        static let runsAfterOneYes = 1
        /// What the model said about a look that is about to be discarded.
        static let modelWords = "A crisp look for a cold morning."
        static let lookTitle = "Cold Morning Layers"
        static let query = "something for the office"
    }

    /// Records what a confirmation actually ran, so "nothing yet" and "exactly
    /// once" are both readable from the same test.
    private final class ActionLog {
        private(set) var count = 0

        func record() { count += 1 }
    }

    private struct Looks {
        let tee: ClothingItem
        let jeans: ClothingItem
        let sneakers: ClothingItem
        let boots: ClothingItem
        let scarf: ClothingItem

        var onScreen: [ClothingItem] { [tee, jeans, sneakers] }
        var partial: [ClothingItem] { [tee, jeans, boots] }
    }

    /// A persistent id only exists once a garment has a store, so the closet is
    /// a real in-memory container even though no row is ever asserted on.
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func garment(
        _ context: ModelContext, _ name: String, _ category: ClothingCategory
    ) -> ClothingItem {
        let item = ClothingItem(name: name, category: category, warmth: .allSeason)
        context.insert(item)
        return item
    }

    /// The model's usual answer: a complete look worn now, and the near-miss it
    /// would fall back on — sharing a top and a pair of jeans, which is what
    /// makes the exclusion a union rather than two lists.
    private func makeLooks(_ context: ModelContext) -> Looks {
        Looks(
            tee: garment(context, "White Tee", .tops),
            jeans: garment(context, "Blue Jeans", .bottoms),
            sneakers: garment(context, "Sneakers", .shoes),
            boots: garment(context, "Chelsea Boots", .shoes),
            scarf: garment(context, "Wool Scarf", .scarves)
        )
    }

    // MARK: - Exclusion

    @Test("A skip excludes exactly the look on screen")
    func skipExcludesTheLookOnScreen() throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.currentOutfit = looks.onScreen
        app.homeState = .outfit

        #expect(testSubject.exclusionSet == Set(looks.onScreen.map(\.persistentModelID)))
        // A garment the look never reached is still fair game.
        #expect(!testSubject.exclusionSet.contains(looks.scarf.persistentModelID))
    }

    /// `noMatch` is the model saying the closet can't finish the look: its
    /// selection lands in `partialOutfit` and `currentOutfit` stays empty.
    /// Excluding only the empty one handed the same pieces straight back on a
    /// skip, which reads as a button that does nothing.
    @Test("A partial look is excluded too, so a skip cannot hand it back")
    func skipExcludesThePartialLook() throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.partialOutfit = looks.partial
        app.homeState = .noMatch

        #expect(app.currentOutfit.isEmpty)
        #expect(testSubject.exclusionSet == Set(looks.partial.map(\.persistentModelID)))
    }

    /// "Show a partial look" leaves both looks alive at once, and they share
    /// pieces. One merged set is what the generator is given, so a shared
    /// garment can't be excluded twice or silently dropped.
    @Test("Both looks become one set, with the shared pieces counted once")
    func bothLooksAreOneSet() throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.currentOutfit = looks.onScreen
        app.partialOutfit = looks.partial
        app.homeState = .outfit

        #expect(
            testSubject.exclusionSet
                == Set((looks.onScreen + looks.partial).map(\.persistentModelID))
        )
        #expect(testSubject.exclusionSet.count == Fixture.distinctPiecesShown)
        #expect(!testSubject.exclusionSet.contains(looks.scarf.persistentModelID))
    }

    /// A garment deleted from the closet must leave whatever the home tab still
    /// holds: a SwiftData model read after its row is gone traps, and the
    /// deletion runs through `forget` first for exactly that reason.
    @Test(
        "Deleting a garment drops it from the exclusion set",
        arguments: [Holder.onScreen, .partial]
    )
    func forgettingRemovesTheGarment(_ holder: Holder) throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.currentOutfit = looks.onScreen
        app.partialOutfit = looks.partial
        app.homeState = .outfit

        let victim: ClothingItem
        switch holder {
        case .onScreen: victim = looks.sneakers
        case .partial: victim = looks.boots
        }
        let before = testSubject.exclusionSet

        app.forget([victim.persistentModelID])

        #expect(!testSubject.exclusionSet.contains(victim.persistentModelID))
        #expect(testSubject.exclusionSet.count < before.count)
        #expect(app.currentOutfit.allSatisfy { $0.persistentModelID != victim.persistentModelID })
        #expect(app.partialOutfit.allSatisfy { $0.persistentModelID != victim.persistentModelID })
    }

    /// The detail sheet holds the garment itself, and a SwiftData model read
    /// after its row is gone traps — the sheet has to close with the garment.
    @Test("Deleting the garment whose detail is open closes the sheet")
    func forgettingClosesTheDetailSheet() throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.detailItem = looks.scarf

        app.forget([looks.scarf.persistentModelID])

        #expect(testSubject.detailItem == nil)
    }

    // MARK: - Confirmation

    /// Asking is not agreeing: the dialog can sit unanswered for as long as the
    /// wearer likes, and the garment has to still be there.
    @Test("Showing the question performs nothing")
    func pendingConfirmationRunsNothing() {
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        let log = ActionLog()

        app.confirm(message: Fixture.message, action: Fixture.action) { log.record() }

        #expect(log.count == Fixture.runsBeforeAnyAnswer)
        #expect(testSubject.confirmation?.message == Fixture.message)
        #expect(testSubject.confirmation?.actionTitle == Fixture.action)
    }

    /// Tapping "Cancel" clears the confirmation from the view's own binding.
    @Test("Dismissing the question performs nothing")
    func dismissedConfirmationRunsNothing() {
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        let log = ActionLog()

        app.confirm(message: Fixture.message, action: Fixture.action) { log.record() }
        testSubject.confirmation = nil

        #expect(log.count == Fixture.runsBeforeAnyAnswer)
        #expect(testSubject.confirmation == nil)
    }

    /// The action belongs to the question it was asked with, so answering
    /// closes the question and the same answer can't be replayed.
    @Test("Saying yes runs the action once and closes the question")
    func acceptingRunsTheActionOnce() {
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        let log = ActionLog()

        app.confirm(message: Fixture.message, action: Fixture.action) { log.record() }

        testSubject.acceptConfirmation()
        #expect(log.count == Fixture.runsAfterOneYes)
        #expect(testSubject.confirmation == nil)

        // A stale alert tapped twice must not delete two garments.
        testSubject.acceptConfirmation()
        #expect(log.count == Fixture.runsAfterOneYes)
    }

    // MARK: - Starting over

    /// "Start over" is the only way back to the composer, so it has to drop
    /// everything the last look left behind — both looks, the model's words,
    /// the saved id and anything the generator would exclude next time.
    @Test("Starting over empties the home tab back to the composer")
    func resetClearsEverythingTheLookHeld() throws {
        let context = try makeContext()
        let looks = makeLooks(context)
        let app = AppState(generator: SilentGenerator())
        let testSubject = app
        app.homeState = .unavailable
        app.currentOutfit = looks.onScreen
        app.partialOutfit = looks.partial
        app.aiReason = Fixture.modelWords
        app.lookTitle = Fixture.lookTitle
        app.query = Fixture.query
        app.savedOutfitID = looks.tee.persistentModelID
        app.modelUnavailability = .notEnabled

        testSubject.reset()

        #expect(testSubject.homeState == .composer)
        #expect(testSubject.currentOutfit.isEmpty)
        #expect(testSubject.partialOutfit.isEmpty)
        #expect(testSubject.aiReason.isEmpty)
        #expect(testSubject.lookTitle.isEmpty)
        #expect(testSubject.query.isEmpty)
        #expect(testSubject.savedOutfitID == nil)
        #expect(testSubject.modelUnavailability == nil)
        #expect(testSubject.exclusionSet.isEmpty)
    }
}

/// The bar walks in one direction and has two ends, not a ring: a swipe asks
/// for one step and the tab answers with the neighbour the bar draws beside it,
/// or with nothing at all past the first and the last. The mapping lives here so
/// the gesture layer only ever reports a step.
@Suite("Tab adjacency")
struct TabAdjacencyTests {

    @Test(
        "One step forward lands on the tab the bar draws next",
        arguments: [
            (AppState.Tab.home, AppState.Tab.closet),
            (.closet, .outfits),
            (.outfits, .settings),
        ]
    )
    func forward(from tab: AppState.Tab, to neighbour: AppState.Tab) {
        let testSubject = tab
        #expect(testSubject.adjacent(by: 1) == neighbour)
    }

    @Test(
        "One step back lands on the tab the bar draws before it",
        arguments: [
            (AppState.Tab.settings, AppState.Tab.outfits),
            (.outfits, .closet),
            (.closet, .home),
        ]
    )
    func back(from tab: AppState.Tab, to neighbour: AppState.Tab) {
        let testSubject = tab
        #expect(testSubject.adjacent(by: -1) == neighbour)
    }

    /// No wrap: the ends are ends, and nothing is invented past them.
    @Test(
        "The first and the last tab have no neighbour past their end",
        arguments: [
            (AppState.Tab.home, -1),
            (AppState.Tab.settings, 1),
        ]
    )
    func edges(tab: AppState.Tab, step: Int) {
        let testSubject = tab
        #expect(testSubject.adjacent(by: step) == nil)
    }
}
