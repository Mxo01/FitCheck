import Testing
import Foundation
import SwiftData
@testable import FitCheck

/// The saved-outfits store carries two promises: tapping the heart twice files
/// one row, and removing a look reports whether there was still something to
/// remove. A real in-memory store is used because SwiftData's own behaviour —
/// persistent ids, relationship fetches, saves — is part of what is tested.
@Suite("Saved outfit library")
@MainActor
struct OutfitLibraryTests {

    private enum Fixture {
        static let lookName = "Grey Day Basics"
        static let otherLookName = "Rainy Tuesday"
        static let weather = "9°C drizzle"
        static let palette = "Charcoal, Oatmeal"
    }

    private var testSubject: OutfitLibrary.Type { OutfitLibrary.self }

    /// One store per test, so ids and rows never leak between them.
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func garment(_ name: String, _ category: ClothingCategory) -> ClothingItem {
        ClothingItem(name: name, category: category, warmth: .allSeason)
    }

    /// Inserts the garments and saves, the order the closet works in: by the
    /// time a look is filed every garment already has a permanent id.
    private func keep(_ items: [ClothingItem], in context: ModelContext) throws {
        for item in items { context.insert(item) }
        try context.save()
    }

    private func rows(in context: ModelContext) throws -> [Outfit] {
        try context.fetch(FetchDescriptor<Outfit>())
    }

    private func fileLook(
        _ items: [ClothingItem],
        in context: ModelContext,
        name: String = Fixture.lookName
    ) throws -> Outfit {
        try #require(
            testSubject.save(
                items,
                name: name,
                weatherSummary: Fixture.weather,
                in: context
            )
        )
    }

    // MARK: Filing a look

    @Test("Saving the same look twice files one row and hands back the same id")
    func savingTwiceIsOneSave() throws {
        let context = ModelContext(try makeContainer())
        let look = [garment("White Tee", .tops), garment("Blue Jeans", .bottoms)]
        try keep(look, in: context)

        let first = try fileLook(look, in: context)
        let second = try fileLook(look, in: context)

        let filed = try rows(in: context)
        #expect(filed.count == 1)
        #expect(first.persistentModelID == second.persistentModelID)
    }

    /// The model can put the same pieces on in a different order after a
    /// redraw, and that is not a new look: identity is the set of garments.
    @Test("The same garments in another order are still one saved look")
    func orderDoesNotMakeANewLook() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        let jeans = garment("Blue Jeans", .bottoms)
        let sneakers = garment("Sneakers", .shoes)
        try keep([tee, jeans, sneakers], in: context)

        let first = try fileLook([tee, jeans, sneakers], in: context)
        let second = try fileLook([sneakers, jeans, tee], in: context)

        let filed = try rows(in: context)
        #expect(filed.count == 1)
        #expect(first.persistentModelID == second.persistentModelID)
    }

    @Test("Adding a garment files a second look and leaves the first alone")
    func addedGarmentIsANewLook() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        let jeans = garment("Blue Jeans", .bottoms)
        let sneakers = garment("Sneakers", .shoes)
        try keep([tee, jeans], in: context)

        let first = try fileLook([tee, jeans], in: context)
        try keep([sneakers], in: context)
        let second = try fileLook([tee, jeans, sneakers], in: context, name: Fixture.otherLookName)

        let filed = try rows(in: context)
        #expect(filed.count == 2)
        #expect(first.persistentModelID != second.persistentModelID)
        #expect(first.name == Fixture.lookName)
        #expect(first.items.count == 2)
    }

    /// An outfit row holding no garments is not a look, so nothing is filed.
    @Test("An empty look saves nothing")
    func emptyLookIsNotSaved() throws {
        let context = ModelContext(try makeContainer())

        let saved = testSubject.save(
            [],
            name: Fixture.lookName,
            weatherSummary: Fixture.weather,
            in: context
        )

        #expect(saved == nil)
        let filed = try rows(in: context)
        #expect(filed.isEmpty)
    }

    // MARK: Finding a look before saving

    /// This is the lookup the heart makes before filing, so it must name the
    /// same row `save` would keep from adding.
    @Test("A look already filed is found by its garments alone")
    func existingFindsTheFiledRow() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        let jeans = garment("Blue Jeans", .bottoms)
        try keep([tee, jeans], in: context)
        let filed = try fileLook([tee, jeans], in: context)

        let found = testSubject.existing(matching: [jeans, tee], in: context)

        #expect(found?.persistentModelID == filed.persistentModelID)
    }

    @Test("A look never filed has nothing matching it")
    func existingFindsNothingForAnUnsavedLook() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        let jeans = garment("Blue Jeans", .bottoms)
        let sneakers = garment("Sneakers", .shoes)
        try keep([tee, jeans, sneakers], in: context)
        try fileLook([tee, jeans], in: context)

        #expect(testSubject.existing(matching: [tee, sneakers], in: context) == nil)
    }

    /// An empty garment set matches an empty set, so without its own guard the
    /// lookup would claim the first saved look.
    @Test("An empty look matches nothing, even with looks saved")
    func emptyLookMatchesNothing() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        try keep([tee], in: context)
        try fileLook([tee], in: context)

        #expect(testSubject.existing(matching: [], in: context) == nil)
    }

    // MARK: Removing a look

    @Test("Removing a saved look deletes it once, then says there was nothing left")
    func removeDeletesOnceThenReportsNothing() throws {
        let context = ModelContext(try makeContainer())
        let look = [garment("White Tee", .tops), garment("Blue Jeans", .bottoms)]
        try keep(look, in: context)
        let filed = try fileLook(look, in: context)
        // Captured before the delete: a discarded model read afterwards traps.
        let id = filed.persistentModelID

        #expect(testSubject.remove(id, in: context))
        let remaining = try rows(in: context)
        #expect(remaining.isEmpty)
        #expect(!testSubject.remove(id, in: context))
    }

    /// The Outfits tab can delete the same row while the look is on screen;
    /// the heart then asks to remove an id that is not a saved look.
    @Test("An id that is not a saved look removes nothing and stays quiet")
    func removeUnknownIdIsFalse() throws {
        let context = ModelContext(try makeContainer())
        let tee = garment("White Tee", .tops)
        let jeans = garment("Blue Jeans", .bottoms)
        try keep([tee, jeans], in: context)
        try fileLook([tee, jeans], in: context)

        #expect(!testSubject.remove(tee.persistentModelID, in: context))
        let remaining = try rows(in: context)
        #expect(remaining.count == 1)
    }

    // MARK: Edits made on the garment

    /// The detail sheet edits the model directly and saves on disappear, so
    /// the change must be in the store itself, not just in the on-screen row.
    @Test("An edited name and palette are what a fresh read returns")
    func editsReachTheStore() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let coat = ClothingItem(name: "Wool Coat", category: .outerwear, warmth: .heavy)
        context.insert(coat)
        try context.save()

        coat.name = "Grey Wool Coat"
        coat.colours = Fixture.palette
        try context.save()

        let fresh = ModelContext(container)
        let fetched = try #require(try fresh.fetch(FetchDescriptor<ClothingItem>()).first)
        #expect(fetched.name == "Grey Wool Coat")
        #expect(fetched.colours == Fixture.palette)
    }

    /// A cleared palette stays cleared: the detail sheet shows "Not detected"
    /// as a placeholder, and the app must never write that guess into the
    /// store as if the model had read it.
    @Test("A cleared palette stays empty through save and fetch")
    func emptyPaletteIsNeverFilledIn() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let shirt = ClothingItem(
            name: "Linen Shirt", category: .tops, warmth: .light, colours: "Ecru"
        )
        context.insert(shirt)
        try context.save()

        shirt.colours = ""
        try context.save()

        let fresh = ModelContext(container)
        let fetched = try #require(try fresh.fetch(FetchDescriptor<ClothingItem>()).first)
        #expect(fetched.colours == "")
    }
}
