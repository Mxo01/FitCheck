import Testing
import Foundation
import SwiftData
@testable import FitCheck

// MARK: - The caps, and the schema built on them

/// The two look scopes, their caps, and the schema that enforces them.
///
/// The numbers live in `Cap`, stated once. Every other assertion reads
/// `LookScope` itself: a test that re-typed "5" and "10" beside each check
/// would pin the duplication this change removed instead of the agreement it
/// introduced.
@Suite("Look scope caps")
struct LookScopeTests {

    /// The two caps as values, so neither is written twice in this file.
    private enum Cap {
        static let simple = 5
        static let complete = 10
    }

    /// One scope with the cap it promises, and the label a failure prints.
    ///
    /// Nested rather than file-scoped so the name stays inside this suite, and
    /// internal rather than private because a test takes one as its parameter.
    struct CapReading: Sendable, CustomStringConvertible {
        let label: String
        let scope: UserSettings.LookScope
        let cap: Int

        var description: String { label }
    }

    private static let capReadings = [
        CapReading(label: "Semplice", scope: .simple, cap: Cap.simple),
        CapReading(label: "Completo", scope: .complete, cap: Cap.complete),
    ]

    /// The two constants are where both published caps live, and nothing else
    /// in this file states them again.
    @Test("The constants hold the two published caps")
    func constantsHoldTheCaps() {
        let testSubject = UserSettings.LookScope.self

        #expect(testSubject.simpleMaximumElements == Cap.simple)
        #expect(testSubject.completeMaximumElements == Cap.complete)
    }

    /// The constants are the source of truth, and each case reads its own:
    /// `.simple` cannot answer with the Completo number, or a request and the
    /// schema would disagree with the sentence the model reads.
    @Test("Each scope answers with the constant named for it")
    func scopeAnswersWithItsNamedConstant() {
        #expect(UserSettings.LookScope.simple.maximumElements == UserSettings.LookScope.simpleMaximumElements)
        #expect(UserSettings.LookScope.complete.maximumElements == UserSettings.LookScope.completeMaximumElements)
    }

    /// If the two ever met, the scope would be a label with no effect — the one
    /// thing the feature exists to prevent.
    @Test("The two caps differ, so the scopes do too")
    func capsDiffer() {
        #expect(UserSettings.LookScope.simple.maximumElements != UserSettings.LookScope.complete.maximumElements)
    }

    @Test("Every scope answers with the cap it declares", arguments: Self.capReadings)
    func maximumElementsMatchesTheDeclaredCap(reading: CapReading) {
        let testSubject = reading.scope

        #expect(testSubject.maximumElements == reading.cap)
    }

    /// Built per scope, because the cap is what the schema puts on the answer.
    /// Nothing here reaches Apple Intelligence: a schema is a value, and the
    /// only thing being proved is that it can be built at either number.
    @Test("A full closet builds a schema at either cap", arguments: UserSettings.LookScope.allCases)
    func schemaBuildsAtEitherCap(scope: UserSettings.LookScope) throws {
        let testSubject = try makeCatalogue()

        #expect(testSubject.describedCount == OutfitGenerator.catalogueLimit)
        #expect(throws: Never.self) { try testSubject.schema(maximumElements: scope.maximumElements) }
    }

    /// The default is the Semplice cap, which is what a caller that passes no
    /// number means. The value itself is not readable off a built schema, so
    /// this pins the path rather than the width of the array it produced.
    @Test("A bare schema call builds on the Semplice default")
    func bareSchemaUsesTheSimpleDefault() throws {
        let testSubject = try makeCatalogue()

        #expect(throws: Never.self) { try testSubject.schema() }
    }

    // MARK: - Fixture

    /// A real sixty-garment closet, the size `OutfitGenerator.catalogueLimit`
    /// allows, so the schema is built against a vocabulary as large as the app
    /// ever sends. The garments are real `GarmentSnapshot`s from a real
    /// in-memory store: their persistent ids are what the codes map to.
    private func makeCatalogue() throws -> OutfitGenerator.Catalogue {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let categories = ClothingCategory.allCases
        let warmthLevels = Warmth.allCases
        let seasons = Season.allCases
        let areas = BodyArea.allCases
        let roles = GarmentRole.allCases

        let garments = (0..<OutfitGenerator.catalogueLimit).map { index -> GarmentSnapshot in
            let category = categories[index % categories.count]
            let warmth = warmthLevels[index % warmthLevels.count]
            let season = seasons[index % seasons.count]
            let bodyArea = areas[index % areas.count]
            let role = roles[index % roles.count]
            let name = "\(category.label) \(index + 1)"

            let item = ClothingItem(
                name: name,
                category: category,
                warmth: warmth,
                season: season,
                bodyArea: bodyArea,
                role: role,
                colours: "Indigo, Stone"
            )
            context.insert(item)

            return GarmentSnapshot(
                id: item.persistentModelID,
                name: name,
                category: category,
                warmth: warmth,
                season: season,
                bodyArea: bodyArea,
                role: role,
                colours: "Indigo, Stone",
                daysSinceWorn: index
            )
        }

        return OutfitGenerator.Catalogue(garments, limit: OutfitGenerator.catalogueLimit)
    }
}

// MARK: - What the stylist is told

/// The one paragraph that differs between the two scopes.
///
/// Pure text, no model and no store: `instructions(for:)` is a function of the
/// scope and nothing else, which is why these can be plain string assertions.
@Suite("Stylist prompt scope")
struct StylistPromptScopeTests {

    /// The phrases the two products promise, quoted once. They are copy pinned
    /// on purpose — reword one and the promise in the Settings tab has moved.
    private enum Wording {
        /// Semplice: no accessory unless the day asks for one.
        static let accessoryRule = "An accessory belongs only when the weather demands it"
        static let accessoriesOut = "Otherwise leave accessories out entirely"
        /// Completo: one garment per area, so two never cover the same ground.
        static let onePerArea = "one piece per area"
        static let noOverlap = "never cover the same area"
    }

    /// The areas the Completo paragraph names, read from the domain type rather
    /// than re-typed as prose. `waist` and `whole body` are deliberately left
    /// out: the prompt asks for the areas the closet can dress and leaves the
    /// rest to the model's reading, so they are not part of the promise.
    private static let namedAreas: [BodyArea] = [
        .head, .eyes, .neck, .upperBody, .lowerBody, .hands, .feet,
    ]

    /// The ears are not a `BodyArea` of their own — the prompt folds them into
    /// the head — so the word is spelled here.
    private static let ears = "ears"

    /// The language the answer is asked in. British English is the locale the
    /// prompt used to be pinned to, so these assertions read the same text they
    /// always did.
    private static let language = "en_GB"

    /// Same scope, same text: nothing in the instructions reads the clock, the
    /// closet or the wearer, and a prompt that drifted per request would make
    /// every look a coin toss.
    @Test("The same scope always reads the same", arguments: UserSettings.LookScope.allCases)
    func instructionsArePure(scope: UserSettings.LookScope) {
        let testSubject = StylistPrompt.self

        let first = testSubject.instructions(for: scope, language: Self.language)
        let second = testSubject.instructions(for: scope, language: Self.language)

        #expect(first == second)
        #expect(!first.isEmpty)
    }

    /// The whole point: two products, not two effort levels.
    @Test("The two scopes are told different things")
    func scopesDiffer() {
        let testSubject = StylistPrompt.self

        let simple = testSubject.instructions(for: .simple, language: Self.language)
        let complete = testSubject.instructions(for: .complete, language: Self.language)

        #expect(simple != complete)
    }

    /// The cap the instruction quotes is the cap the schema enforces: the
    /// expectation is built from `maximumElements`, so changing the number
    /// moves the test with it instead of breaking it.
    @Test("Each scope is told the cap its schema enforces", arguments: UserSettings.LookScope.allCases)
    func instructionsStateTheCap(scope: UserSettings.LookScope) {
        let testSubject = StylistPrompt.self

        #expect(testSubject.instructions(for: scope, language: Self.language).contains("At most \(scope.maximumElements) garments"))
    }

    /// Completo dresses the wearer area by area, which only means anything if
    /// the areas are actually named and repeats within one are forbidden.
    @Test("Completo names every body area and forbids a duplicate within one")
    func completeNamesTheAreas() {
        let testSubject = StylistPrompt.instructions(for: .complete, language: Self.language)

        for area in Self.namedAreas {
            #expect(
                testSubject.contains(area.label.lowercased()),
                "Completo no longer names \(area.label.lowercased()), so the model is not told to cover it"
            )
        }
        #expect(testSubject.contains(Self.ears), "Completo no longer folds the ears into the head")
        #expect(testSubject.contains(Wording.noOverlap))
        #expect(testSubject.contains(Wording.onePerArea))
    }

    /// The converse, so the two products stay distinguishable: Semplice is the
    /// essentials and stops, and carrying the area list would make it Completo.
    @Test("Semplice carries no area list")
    func simpleDoesNotNameTheAreas() {
        let testSubject = StylistPrompt.instructions(for: .simple, language: Self.language)

        for area in Self.namedAreas {
            #expect(
                !testSubject.contains(area.label.lowercased()),
                "Semplice now names \(area.label.lowercased()), so the two scopes read alike"
            )
        }
        #expect(!testSubject.contains(Self.ears))
        #expect(!testSubject.contains(Wording.noOverlap))
        #expect(!testSubject.contains(Wording.onePerArea))
    }

    /// Semplice does not ban accessories, it makes them conditional: an
    /// accessory only when the weather asks, never to fill a count.
    @Test("Semplice allows an accessory only when the weather asks for one")
    func simpleGatesAccessoriesOnTheWeather() {
        let testSubject = StylistPrompt.instructions(for: .simple, language: Self.language)

        #expect(testSubject.contains(Wording.accessoryRule))
        #expect(testSubject.contains(Wording.accessoriesOut))
    }
}
