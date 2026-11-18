import Testing
import Foundation
import SwiftData
import UIKit
import FoundationModels
@testable import FitCheck

// MARK: - Category glyphs

/// The stand-in shown until a garment has a cut-out.
@Suite("Category glyphs")
struct CategoryGlyphTests {

    /// An SF Symbol name that stops resolving draws nothing at all, so the
    /// tile would quietly go blank. Anything Apple renames gets caught here
    /// rather than on someone's screen.
    @Test("Every named symbol exists on this system", arguments: ClothingCategory.allCases)
    func symbolsResolve(category: ClothingCategory) throws {
        guard let name = category.symbolName else {
            // SF Symbols has nothing for these four, so they are drawn by
            // hand. Anything else losing its symbol is a mistake.
            #expect([.bottoms, .scarves, .belts, .socks].contains(category))
            return
        }
        #expect(
            UIImage(systemName: name) != nil,
            "\(name) no longer resolves, so \(category.label) would render empty"
        )
    }
}

// MARK: - Warmth

/// The insulation scale the stylist model judges a garment against.
///
/// It used to carry a fifth level, "All season", which answered a question
/// about the year while sitting in a scale about degrees — and gave the model a
/// way to skip judging warmth at all. The four that remain are the promise; the
/// retired spelling is still *read* from stores and exports written while it
/// existed, and reading it as the lightest level is the rule that keeps those
/// garments in the closet.
@Suite("Warmth scale")
struct WarmthScaleTests {

    /// One level and the word it stores, in the order the vocabulary lists them.
    /// The stored word is pinned because it is what the model answers with and
    /// what an export writes.
    struct Level: Sendable, CustomStringConvertible {
        let level: Warmth
        let rawValue: String

        var description: String { rawValue }
    }

    private static let levels = [
        Level(level: .light, rawValue: "Light"),
        Level(level: .midLayer, rawValue: "Mid layer"),
        Level(level: .warm, rawValue: "Warm"),
        Level(level: .heavy, rawValue: "Heavy"),
    ]

    /// A stored string and the level it names, or nothing when the app has no
    /// case for it.
    struct StoredReading: Sendable, CustomStringConvertible {
        let label: String
        let stored: String?
        let reads: Warmth?

        var description: String { label }
    }

    private static let storedReadings = [
        StoredReading(label: "the lightest level", stored: Warmth.light.rawValue, reads: .light),
        StoredReading(label: "a mid layer", stored: Warmth.midLayer.rawValue, reads: .midLayer),
        StoredReading(label: "a warm piece", stored: Warmth.warm.rawValue, reads: .warm),
        StoredReading(label: "the heaviest level", stored: Warmth.heavy.rawValue, reads: .heavy),
        StoredReading(
            label: "the retired all-season level",
            stored: Warmth.legacyAllSeason,
            reads: .light
        ),
        StoredReading(label: "a word the app never wrote", stored: "Scorching", reads: nil),
        StoredReading(label: "no stored value at all", stored: nil, reads: nil),
    ]

    @Test("The scale is the four levels a garment can be read as, and nothing else")
    func scaleIsTheFourLevels() {
        let testSubject = Warmth.allCases

        #expect(testSubject == Self.levels.map(\.level))
        #expect(testSubject.map(\.rawValue) == Self.levels.map(\.rawValue))
    }

    /// "All season" was a value the model could answer with, and an answer that
    /// skips the judgement entirely. It must not come back as a case.
    @Test("No level stores the retired \"All season\"")
    func noLevelStoresTheRetiredWord() {
        let testSubject = Warmth.allCases.map(\.rawValue)

        #expect(!testSubject.contains(Warmth.legacyAllSeason))
    }

    @Test("A stored value reads as the level it names", arguments: Self.storedReadings)
    func storedValueReadsAsItsLevel(reading: StoredReading) {
        let testSubject = Warmth.self

        #expect(
            testSubject.read(reading.stored) == reading.reads,
            "\(reading.label) did not read as \(String(describing: reading.reads))"
        )
    }
}

// MARK: - Season

/// The stretch of the year a garment is worth suggesting in — the five bands
/// the classifier's guide pins, read off the photograph beside the warmth.
@Suite("Season bands")
struct SeasonBandTests {

    /// One band and the word it stores, in the order the vocabulary lists them.
    struct Band: Sendable, CustomStringConvertible {
        let season: Season
        let rawValue: String

        var description: String { rawValue }
    }

    private static let bands = [
        Band(season: .spring, rawValue: "Spring"),
        Band(season: .summer, rawValue: "Summer"),
        Band(season: .autumn, rawValue: "Autumn"),
        Band(season: .winter, rawValue: "Winter"),
        Band(season: .yearRound, rawValue: "Year-round"),
    ]

    @Test("The bands are the five the guide offers, and nothing else")
    func bandsAreTheFiveTheGuideOffers() {
        let testSubject = Season.allCases

        #expect(testSubject == Self.bands.map(\.season))
        #expect(testSubject.map(\.rawValue) == Self.bands.map(\.rawValue))
    }

    @Test("Every band reads back from the word it stores", arguments: Self.bands)
    func bandReadsBackFromItsWord(band: Band) {
        #expect(Season(rawValue: band.rawValue) == band.season)
    }
}

// MARK: - Model

@MainActor
@Suite("ClothingItem")
struct ClothingItemTests {

    /// Builds an in-memory container so items get a real persistent id.
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    /// The language the captions below are asserted in.
    ///
    /// Pinned rather than inherited: a label follows the interface language,
    /// so an assertion that reads the machine's own would pass in London and
    /// fail in Milan while the product was right in both.
    private static let english = Localization.english

    @Test("Category and warmth round-trip through their raw storage")
    func rawStorageRoundTrip() throws {
        let item = ClothingItem(name: "Wool Coat", category: .outerwear, warmth: .heavy)

        #expect(item.category == .outerwear)
        #expect(item.warmth == .heavy)

        item.category = .tops
        item.warmth = .light
        #expect(item.categoryRaw == "Tops")
        #expect(item.warmthRaw == "Light")
    }

    /// A raw value that no longer maps to a case must not trap — a schema
    /// change should never make the closet unopenable. The stored level here is
    /// deliberately not the fallback, so the assertion cannot pass on the value
    /// the item was built with.
    @Test("Unknown raw values fall back instead of trapping")
    func unknownRawValueFallsBack() {
        let item = ClothingItem(name: "Mystery", category: .tops, warmth: .heavy)
        item.categoryRaw = "Umbrellas"
        item.warmthRaw = "Scorching"

        #expect(item.category == .tops)
        #expect(item.warmth == .light)
    }

    /// A closet written while the scale still carried "All season" keeps its
    /// garment: the wearer chose a level, so the retired spelling reads as the
    /// least insulated one instead of becoming the unknown-value fallback.
    @Test("A stored warmth written as the retired \"All season\" reads as Light")
    func retiredWarmthReadsAsLight() {
        let item = ClothingItem(name: "Jeans", category: .bottoms, warmth: .heavy)
        item.warmthRaw = Warmth.legacyAllSeason

        #expect(item.warmth == .light)
    }

    @Test("Last-worn label reads Never, Today, or a date")
    func lastWornLabel() {
        let never = ClothingItem(name: "New Tee", category: .tops, warmth: .light)
        #expect(never.lastWornLabel(Self.english) == "Never")

        let today = ClothingItem(
            name: "Jeans", category: .bottoms, warmth: .light, lastWornDate: .now
        )
        #expect(today.lastWornLabel(Self.english) == "Today")

        let past = ClothingItem(
            name: "Boots", category: .shoes, warmth: .warm,
            lastWornDate: Date(timeIntervalSinceNow: -60 * 60 * 24 * 10)
        )
        #expect(past.lastWornLabel(Self.english) != "Today")
        #expect(past.lastWornLabel(Self.english) != "Never")
    }

    /// After a failed segmentation the user can keep the untouched capture.
    /// That leaves `imageData` empty, and the closet used to read only that
    /// field — showing a placeholder tile for a garment whose photo was
    /// already stored.
    @Test("A garment with only an original photo still has something to display")
    func displayFallsBackToOriginal() {
        let original = Data([0xDE, 0xAD, 0xBE, 0xEF])
        let item = ClothingItem(
            name: "Fiori",
            category: .tops,
            warmth: .light,
            imageData: nil,
            originalImageData: original
        )

        #expect(item.displayImageData == original)
    }

    @Test("A cut-out takes precedence over the original photo")
    func cutoutPreferredOverOriginal() {
        let cutout = Data([1, 2, 3])
        let original = Data([4, 5, 6])
        let item = ClothingItem(
            name: "Denim Jacket",
            category: .outerwear,
            warmth: .midLayer,
            imageData: cutout,
            originalImageData: original
        )

        #expect(item.displayImageData == cutout)
    }

    @Test("A garment with no photo at all has nothing to display")
    func noPhotoYieldsNil() {
        let item = ClothingItem(name: "Bare", category: .tops, warmth: .light)
        #expect(item.displayImageData == nil)
    }

    /// Image blobs survive a round-trip through the store, so the closet can
    /// decode them on a later launch.
    @Test("Image data round-trips through SwiftData")
    func imageDataPersists() throws {
        let context = try makeContext()
        let bytes = Data(repeating: 0xAB, count: 4096)

        let item = ClothingItem(
            name: "Wool Coat",
            category: .outerwear,
            warmth: .heavy,
            imageData: bytes
        )
        context.insert(item)
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<ClothingItem>()).first)
        #expect(fetched.displayImageData == bytes)
    }

    @Test("Outfit orders its items by layering order regardless of insertion")
    func outfitOrdering() throws {
        let context = try makeContext()
        let shoes = ClothingItem(name: "Sneakers", category: .shoes, warmth: .light)
        let top = ClothingItem(name: "Tee", category: .tops, warmth: .light)
        let coat = ClothingItem(name: "Coat", category: .outerwear, warmth: .heavy)
        for item in [shoes, top, coat] { context.insert(item) }

        let outfit = Outfit(name: "Test", items: [shoes, top, coat])
        context.insert(outfit)

        #expect(outfit.orderedItems.map(\.category) == [.outerwear, .tops, .shoes])
    }
}

// MARK: - Outfit catalogue

@Suite("Outfit catalogue")
struct OutfitCatalogueTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func snapshot(
        _ context: ModelContext,
        _ name: String,
        _ category: ClothingCategory,
        _ warmth: Warmth,
        colours: String = "",
        daysSinceWorn: Int? = nil
    ) -> GarmentSnapshot {
        let item = ClothingItem(name: name, category: category, warmth: warmth, colours: colours)
        context.insert(item)
        return GarmentSnapshot(
            id: item.persistentModelID,
            name: name,
            category: category,
            warmth: warmth,
            colours: colours,
            daysSinceWorn: daysSinceWorn
        )
    }

    /// The schema is built from these codes, so a collision or a gap would let
    /// the model name a garment the wearer doesn't own.
    @Test("Every garment gets its own code, and codes map back to it")
    func codesRoundTrip() throws {
        let context = try makeContext()
        let closet = [
            snapshot(context, "White Tee", .tops, .light),
            snapshot(context, "Blue Jeans", .bottoms, .light),
            snapshot(context, "Sneakers", .shoes, .light),
        ]
        let catalogue = OutfitGenerator.Catalogue(closet, limit: 60)

        #expect(catalogue.codes.count == closet.count)
        #expect(Set(catalogue.codes).count == closet.count)

        for garment in closet {
            let code = catalogue.codes(for: [garment.id]).first
            #expect(code != nil)
            #expect(catalogue.garment(for: code ?? "")?.name == garment.name)
        }
    }

    @Test("An unknown code resolves to nothing")
    func unknownCodeIsRejected() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [snapshot(context, "White Tee", .tops, .light)],
            limit: 60
        )
        #expect(catalogue.garment(for: "g99") == nil)
    }

    /// Everything the model needs to judge a garment has to survive into the
    /// prompt — colour above all, which the old scoring never saw.
    @Test("The listing carries colour, warmth and how long ago it was worn")
    func listingDescribesTheGarment() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [
                snapshot(context, "Merino Crew", .tops, .warm, colours: "Rust", daysSinceWorn: 9),
                snapshot(context, "Linen Shirt", .tops, .light, colours: "Ecru", daysSinceWorn: nil),
                snapshot(context, "Black Jeans", .bottoms, .light, colours: "Charcoal", daysSinceWorn: 1),
            ],
            limit: 60
        )
        let listing = catalogue.listing

        #expect(listing.contains("Rust"))
        #expect(listing.contains("Warm"))
        #expect(listing.contains("9 days ago"))
        #expect(listing.contains("| never"))
        #expect(listing.contains("1 days ago"))
        // Header plus one row per garment.
        #expect(listing.split(separator: "\n").count == 4)
    }

    @Test("A garment with no recorded colour still gets a row")
    func missingColourIsNamed() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [snapshot(context, "Mystery Coat", .outerwear, .heavy)],
            limit: 60
        )
        #expect(catalogue.listing.contains("Mystery Coat | unrecorded"))
    }

    /// Nothing is filled in for the model: an unset attribute is said to be
    /// unset, and judging the garment without it is the model's job.
    @Test("Unrecorded attributes are named as such, not guessed")
    func unsetAttributesAreSaid() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [snapshot(context, "Old Boots", .shoes, .warm, colours: "Tan")],
            limit: 60
        )
        #expect(catalogue.listing.contains("Old Boots | Tan | Warm | unrecorded | unrecorded | unrecorded | never"))
    }

    /// A prompt that outgrows the context window fails the whole request, so
    /// the cap is a hard requirement rather than a preference.
    @Test("A closet larger than the cap is trimmed to fit the prompt")
    func oversizeClosetIsCapped() throws {
        let context = try makeContext()
        let closet = (1...80).map {
            snapshot(context, "Tee \($0)", .tops, .light)
        }
        let catalogue = OutfitGenerator.Catalogue(closet, limit: 60)

        #expect(catalogue.describedCount == 60)
        #expect(catalogue.codes.count == 60)
    }

    @Test("The schema builds for a real closet")
    func schemaBuilds() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [
                snapshot(context, "White Tee", .tops, .light),
                snapshot(context, "Blue Jeans", .bottoms, .light),
            ],
            limit: 60
        )
        #expect(throws: Never.self) { try catalogue.schema() }
    }
}

// MARK: -

@Suite("Reading the model's answer")
struct OutfitOutcomeTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func closet(_ context: ModelContext) -> [GarmentSnapshot] {
        [
            ("White Tee", ClothingCategory.tops, Warmth.light),
            ("Blue Jeans", .bottoms, .light),
            ("Sneakers", .shoes, .light),
        ].map { name, category, warmth in
            let item = ClothingItem(name: name, category: category, warmth: warmth)
            context.insert(item)
            return GarmentSnapshot(
                id: item.persistentModelID,
                name: name,
                category: category,
                warmth: warmth,
                daysSinceWorn: nil
            )
        }
    }

    private func answer(
        garments: [String],
        isComplete: Bool = true,
        title: String = "Grey Day Basics",
        message: String = "A calm sentence about the weather."
    ) -> GeneratedContent {
        GeneratedContent(properties: [
            OutfitGenerator.Key.garments: garments,
            OutfitGenerator.Key.isComplete: isComplete,
            OutfitGenerator.Key.title: title,
            OutfitGenerator.Key.message: message,
        ])
    }

    @Test("Chosen codes become garment ids, in the order the model put them on")
    func mapsCodesToGarments() throws {
        let context = try makeContext()
        let pool = closet(context)
        let catalogue = OutfitGenerator.Catalogue(pool, limit: 60)

        let look = OutfitGenerator.look(
            from: answer(garments: ["g01", "g02", "g03"]),
            catalogue: catalogue
        )

        #expect(look.ids == pool.map(\.id))
        #expect(look.isComplete)
        #expect(look.title == "Grey Day Basics")
        #expect(look.message == "A calm sentence about the weather.")
    }

    /// The schema restricts the vocabulary but not repetition, and the same
    /// garment twice would draw a duplicate tile in the collage.
    @Test("A code repeated by the model is only worn once")
    func duplicatesAreCollapsed() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let look = OutfitGenerator.look(
            from: answer(garments: ["g01", "g01", "g02", "g03"]),
            catalogue: catalogue
        )
        #expect(look.ids.count == 3)
    }

    /// Defence in depth: the schema should make this impossible, so if one
    /// ever arrives it is dropped rather than crashing the collage.
    @Test("A code outside the closet is discarded")
    func strayCodeIsDropped() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let look = OutfitGenerator.look(
            from: answer(garments: ["g01", "g02", "g03", "g77"]),
            catalogue: catalogue
        )
        #expect(look.ids.count == 3)
    }

    /// Whether the closet can finish the look is the model's call. The app
    /// reads the verdict as given and keeps the garments for "Show a partial
    /// look".
    @Test("An incomplete verdict is taken as given, with the partial look kept")
    func incompleteVerdictIsTheModels() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let look = OutfitGenerator.look(
            from: answer(
                garments: ["g01", "g02"],
                isComplete: false,
                message: "Your closet has no shoes for the rain."
            ),
            catalogue: catalogue
        )

        #expect(!look.isComplete)
        #expect(look.ids.count == 2)
        #expect(look.message == "Your closet has no shoes for the rain.")
    }
}

// MARK: - Prompt template

@Suite("Stylist prompt")
struct StylistPromptTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func garment(_ context: ModelContext, _ name: String, _ category: ClothingCategory) -> GarmentSnapshot {
        let item = ClothingItem(name: name, category: category, warmth: .light)
        context.insert(item)
        return GarmentSnapshot(id: item.persistentModelID, name: name, category: category, warmth: .light, daysSinceWorn: nil)
    }

    private var weather: WeatherSnapshot {
        WeatherSnapshot(
            temperature: 6.2, feelsLike: 3.6, high: 9, low: 2,
            precipitationChance: 0.4, windSpeed: 18,
            condition: "Drizzle", symbolName: "cloud.drizzle",
            locationName: "Milan", retrievedAt: .now
        )
    }

    /// The language the answer is asked in: British English, so the date
    /// assertions below read the shape they always read.
    private static let language = "en_GB"

    /// 8:12 on Wednesday 14 October 2026, in the device's own time zone.
    private var morning: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 8, minute: 12))!
    }

    /// The template's whole job: the wearer's words go in verbatim, and every
    /// fact the model needs to judge the moment rides along with them.
    @Test("The request is enriched with time, place, weather, wearer and closet")
    func everyFactIsInThePrompt() throws {
        let context = try makeContext()
        let tee = garment(context, "White Tee", .tops)
        let closet = [tee, garment(context, "Blue Jeans", .bottoms)]
        let request = OutfitGenerator.Request(
            garments: closet,
            weather: weather,
            occasion: "  cena con amici  ",
            coldSensitivity: 20,
            preferredStyle: "Smart Casual",
            lookScope: .simple,
            language: Self.language,
            excluding: [tee.id],
            now: morning
        )
        let catalogue = OutfitGenerator.Catalogue(closet, limit: 60)
        let prompt = StylistPrompt.render(request, catalogue: catalogue)

        #expect(prompt.contains("REQUEST\ncena con amici\n"))
        #expect(prompt.contains("Wednesday"))
        #expect(prompt.contains("14 October 2026"))
        #expect(prompt.contains("at 8:12"))
        #expect(prompt.contains("Milan"))
        #expect(prompt.contains("Drizzle, 6°C (feels like 4°C)"))
        #expect(prompt.contains("between 2°C and 9°C"))
        #expect(prompt.contains("40% chance of rain"))
        #expect(prompt.contains("smart casual"))
        #expect(prompt.contains("at 20 on a scale"))
        #expect(prompt.contains("ON SCREEN NOW\ng01\n"))
        #expect(prompt.contains(catalogue.listing))
    }

    /// Invented numbers must never reach the model as if they were a reading.
    @Test("No forecast and no ask are said plainly")
    func missingFactsAreSaid() throws {
        let context = try makeContext()
        let closet = [garment(context, "White Tee", .tops)]
        let request = OutfitGenerator.Request(
            garments: closet,
            weather: .placeholder,
            occasion: nil,
            coldSensitivity: 50,
            preferredStyle: "Casual",
            lookScope: .simple,
            language: Self.language,
            now: morning
        )
        let prompt = StylistPrompt.render(request, catalogue: .init(closet, limit: 60))

        #expect(prompt.contains("Nothing specific"))
        #expect(prompt.contains("no forecast is available"))
        #expect(prompt.contains("place unknown"))
        #expect(!prompt.contains("16°C"))
        #expect(prompt.contains("ON SCREEN NOW\nNothing."))
    }
}

// MARK: -

@Suite("Apple Intelligence unavailable")
struct ModelUnavailabilityTests {

    /// Fit Check has no second way to dress someone, so this copy is the whole
    /// of what the user gets. It must never be blank.
    @Test("Every reason has something to say", arguments: [
        ModelUnavailability.deviceNotEligible,
        .notEnabled,
        .modelNotReady,
        .failed("The request ran out of context."),
    ])
    func reasonsAreSpoken(_ reason: ModelUnavailability) {
        #expect(!reason.title.isEmpty)
        #expect(!reason.message.isEmpty)
    }

    /// An ineligible iPhone will never succeed, so offering "Try again" would
    /// be a button that lies.
    @Test("Only a reason that could change offers a retry")
    func retryIsOfferedHonestly() {
        #expect(ModelUnavailability.deviceNotEligible.isRetryable == false)
        #expect(ModelUnavailability.notEnabled.isRetryable)
        #expect(ModelUnavailability.modelNotReady.isRetryable)
        #expect(ModelUnavailability.failed("boom").isRetryable)
    }

    @Test("The framework's own wording is passed through")
    func failureCarriesItsReason() {
        let reason = ModelUnavailability.failed("Exceeded the context window.")
        #expect(reason.message == "Exceeded the context window.")
    }
}

// MARK: -

@Suite("Generation guards")
struct GenerationGuardTests {

    /// The language the answer would be asked in. The guard runs before any
    /// prompt is written, so only the value has to be present.
    private static let language = "en_GB"

    /// There is no catalogue to send, so this must not cost a model request.
    @Test("An empty closet is an incomplete look without asking the model")
    func emptyClosetShortCircuits() async {
        let outcome = await OutfitGenerator.generate(
            .init(
                garments: [],
                weather: .placeholder,
                occasion: nil,
                coldSensitivity: 50,
                preferredStyle: "Smart Casual",
                lookScope: .simple,
                language: Self.language
            )
        )

        guard case .look(let look) = outcome else {
            Issue.record("Expected an incomplete look, got \(outcome)")
            return
        }
        // Checked before the model's availability: an empty closet asks for
        // a garment on every device, rather than blaming Apple Intelligence.
        #expect(!look.isComplete)
        #expect(look.ids.isEmpty)
        #expect(!look.message.isEmpty)
    }
}

// MARK: - Settings

@MainActor
@Suite("UserSettings")
struct UserSettingsTests {

    /// Each test gets its own defaults domain so nothing leaks between them.
    private func makeDefaults() -> UserDefaults {
        let suite = UserDefaults(suiteName: "FitCheckTests-\(UUID().uuidString)")!
        return suite
    }

    @Test("Reminder defaults to 07:30")
    func reminderDefault() {
        let settings = UserSettings(defaults: makeDefaults())
        #expect(settings.reminderMinutes == 7 * 60 + 30)
        #expect(settings.reminderTime == "07:30")
    }

    /// The reminder key changed meaning from a slot index to minutes past
    /// midnight. Reading the old key would turn a stored `2` into 00:02, so
    /// the new unit must live under its own key.
    @Test("A stale reminder-index value does not leak in as minutes")
    func reminderKeyMigration() {
        let defaults = makeDefaults()
        defaults.set(2, forKey: "settings.reminderTimeIndex")

        let settings = UserSettings(defaults: defaults)
        #expect(settings.reminderTime == "07:30", "Old index key must not be read as minutes")
    }

    @Test("Reminder time round-trips through the DatePicker's Date binding")
    func reminderDateRoundTrip() {
        let settings = UserSettings(defaults: makeDefaults())
        settings.reminderDate = Calendar.current.date(
            bySettingHour: 6, minute: 45, second: 0, of: .now
        )!

        #expect(settings.reminderMinutes == 6 * 60 + 45)
        #expect(settings.reminderTime == "06:45")
    }

    @Test("Cold sensitivity maps onto the three labels")
    func sensitivityLabels() {
        let settings = UserSettings(defaults: makeDefaults())

        settings.coldSensitivity = 0
        #expect(settings.sensitivityLabel == "Runs cold")
        settings.coldSensitivity = 50
        #expect(settings.sensitivityLabel == "Normal")
        settings.coldSensitivity = 100
        #expect(settings.sensitivityLabel == "Runs hot")
    }

    @Test("Settings persist across instances")
    func persistence() {
        let defaults = makeDefaults()
        let first = UserSettings(defaults: defaults)
        first.coldSensitivity = 100
        first.preferredStyle = .formal
        first.reminderDate = Calendar.current.date(
            bySettingHour: 8, minute: 0, second: 0, of: .now
        )!

        let second = UserSettings(defaults: defaults)
        #expect(second.coldSensitivity == 100)
        #expect(second.preferredStyle == .formal)
        #expect(second.reminderTime == "08:00")
    }
}

// MARK: - Weather

@Suite("WeatherSnapshot")
struct WeatherSnapshotTests {

    private func snapshot(retrievedAt: Date) -> WeatherSnapshot {
        WeatherSnapshot(
            temperature: 14, feelsLike: 12, high: 17, low: 11,
            precipitationChance: 0.2, windSpeed: 11,
            condition: "Overcast", symbolName: "cloud",
            locationName: "Pisa, Italy", retrievedAt: retrievedAt
        )
    }

    @Test("Readings older than three hours are flagged stale")
    func stalenessThreshold() {
        #expect(!snapshot(retrievedAt: .now).isStale)
        #expect(snapshot(retrievedAt: Date(timeIntervalSinceNow: -4 * 3600)).isStale)
    }

    @Test("Summary formats for the saved-outfit meta line")
    func summaryFormatting() {
        #expect(snapshot(retrievedAt: .now).summary == "14°C overcast")
    }

    /// The app must stay usable when the forecast can't be read, so the
    /// placeholder has to be flagged — code that quotes a temperature checks
    /// this before speaking.
    @Test("The placeholder snapshot is marked as such")
    func placeholderIsFlagged() {
        #expect(WeatherSnapshot.placeholder.isPlaceholder)
        #expect(!snapshot(retrievedAt: .now).isPlaceholder)
    }
}

// MARK: - Open-Meteo

/// WeatherKit handed over wording and an SF Symbol ready-made; Open-Meteo
/// reports a WMO code, so that translation is now ours to get right.
@Suite("Open-Meteo sky codes")
struct SkyCodeTests {

    @Test("Clear sky follows the time of day")
    func clearSkyFollowsDaylight() {
        #expect(OpenMeteo.Sky(code: 0, isDay: true).symbolName == "sun.max")
        #expect(OpenMeteo.Sky(code: 0, isDay: false).symbolName == "moon.stars")
        #expect(OpenMeteo.Sky(code: 2, isDay: false).symbolName == "cloud.moon")
    }

    @Test("Codes map to the wording the summary line reads")
    func wording() {
        #expect(OpenMeteo.Sky(code: 3, isDay: true).label == "Overcast")
        #expect(OpenMeteo.Sky(code: 65, isDay: true).label == "Heavy rain")
        #expect(OpenMeteo.Sky(code: 95, isDay: true).symbolName == "cloud.bolt.rain")
    }

    /// A code nobody anticipated must still render a pill rather than an empty
    /// space where the conditions go.
    @Test("An unknown code still produces a symbol")
    func unknownCode() {
        let sky = OpenMeteo.Sky(code: 4242, isDay: true)
        #expect(sky.symbolName == "cloud")
        #expect(sky.label == "Unknown")
    }
}

// MARK: - Garment description

@Suite("Describing a captured garment")
struct GarmentDescriptionTests {

    private func solidImage(_ color: UIColor, side: CGFloat = 64) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    /// The schema is what stops the model naming a category the app has never
    /// heard of. If the enums and the guides drift apart, this is where it shows.
    ///
    /// The role is not one of the fields: it follows from the category, so
    /// asking the model for it only invited an answer the review screen had to
    /// undo.
    @Test("The schema offers exactly the values the app knows, for all four fields")
    func schemaMatchesTheEnums() {
        let schema = String(describing: GarmentDescription.generationSchema)

        for category in ClothingCategory.allCases {
            #expect(schema.contains(category.rawValue))
        }
        for warmth in Warmth.allCases {
            #expect(schema.contains(warmth.rawValue))
        }
        for season in Season.allCases {
            #expect(schema.contains(season.rawValue))
        }
        for area in BodyArea.allCases {
            #expect(schema.contains(area.rawValue))
        }
        for role in GarmentRole.allCases {
            #expect(
                !schema.contains(role.rawValue),
                "the schema asks for the role \(role.rawValue), which the category already decides"
            )
        }
    }

    /// Two regions side by side, so a share reads as the fraction of the
    /// garment one colour covers. `leftFraction` of the width goes to `left`.
    private func split(
        _ left: UIColor,
        _ right: UIColor,
        leftFraction: CGFloat,
        side: CGFloat = 64
    ) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let boundary = side * leftFraction
            left.setFill()
            context.fill(CGRect(x: 0, y: 0, width: boundary, height: side))
            right.setFill()
            context.fill(CGRect(x: boundary, y: 0, width: side - boundary, height: side))
        }
    }

    /// Colours leave the segmenter as measurements. Naming them is the model's
    /// job, so what comes out here has to be a value, not a word.
    @Test("Sampling a garment yields hex values, not colour names")
    func swatchesAreRawValues() {
        let swatches = GarmentSegmenter.dominantSwatches(in: solidImage(.red))

        #expect(!swatches.isEmpty)
        for swatch in swatches {
            #expect(swatch.hasPrefix("#"))
            #expect(swatch.count == 7)
        }
    }

    /// The share is what separates the garment's own colour from a highlight or
    /// a shadow, so it is a fraction of the visible pixels: three quarters of
    /// the image in one colour has to read as three quarters.
    @Test("Each measured colour carries the share of the garment it covers")
    func sharesAreFractionsOfTheGarment() {
        let testSubject = GarmentSegmenter.self

        let shares = testSubject.colourShares(in: split(.red, .blue, leftFraction: 0.75))

        #expect(shares.count >= 2, "two colours rendered \(shares.count) share(s)")
        for share in shares {
            #expect(share.hex.hasPrefix("#"), "\(share.hex) is not a hex value")
            #expect(share.hex.count == 7, "\(share.hex) is not a full hex value")
        }

        let total = shares.reduce(0) { $0 + $1.share }
        #expect(abs(total - 1) < 0.05, "the shares add up to \(total), not the visible area")

        if let leading = shares.first {
            #expect(
                abs(leading.share - 0.75) < 0.06,
                "the colour that fills three quarters measured \(leading.share)"
            )
        }
    }

    /// Transparency is the surface the garment was laid on, not part of it: a
    /// cut-out is mostly transparent, and counting its clear pixels among the
    /// garment's would report every colour as a fraction of the frame.
    @Test("Transparent pixels are left out of the share")
    func transparentPixelsAreNotGarment() throws {
        let testSubject = GarmentSegmenter.self

        let shares = testSubject.colourShares(in: split(.red, .clear, leftFraction: 0.5))

        let leading = try #require(shares.first, "an opaque half produced no colour")
        #expect(
            leading.share > 0.9,
            "the opaque half is \(leading.share) of the visible area, so the clear half was counted"
        )
        let total = shares.reduce(0) { $0 + $1.share }
        #expect(abs(total - 1) < 0.05, "the shares add up to \(total), not the visible area")
    }

    /// `dominantSwatches` is the same measurement without the shares: the two
    /// cannot drift into different answers about the garment's colour.
    @Test("The swatch list is the measured colours, in the same order")
    func swatchesAreTheMeasuredColours() {
        let testSubject = GarmentSegmenter.self
        let image = split(.red, .blue, leftFraction: 0.75)

        let swatches = testSubject.dominantSwatches(in: image)
        let shares = testSubject.colourShares(in: image)

        #expect(swatches == shares.map(\.hex), "the swatches and the measured colours disagree")
    }

    /// The limit is a cap, not a promise: a garment asked for one colour reports
    /// the one that covers most of it.
    @Test("The limit caps the colours reported, most of the garment first")
    func limitKeepsTheLargestColour() {
        let testSubject = GarmentSegmenter.self
        let image = split(.red, .blue, leftFraction: 0.75)

        let capped = testSubject.colourShares(in: image, limit: 1)
        let measured = testSubject.colourShares(in: image)

        #expect(capped.count == 1, "a limit of one reported \(capped.count) colours")
        #expect(
            capped.map(\.hex) == measured.prefix(1).map(\.hex),
            "the cap did not keep the colour covering most of the garment"
        )
    }

    @Test("A flat colour is reported as itself")
    func flatColourRoundTrips() throws {
        let swatches = GarmentSegmenter.dominantSwatches(in: solidImage(.red))
        let hex = try #require(swatches.first)

        // Rendering and averaging move the value a little; the channel that
        // dominates must still dominate.
        let red = Int(hex.dropFirst().prefix(2), radix: 16) ?? 0
        let green = Int(hex.dropFirst(3).prefix(2), radix: 16) ?? 0
        let blue = Int(hex.dropFirst(5).prefix(2), radix: 16) ?? 0

        #expect(red > 200)
        #expect(green < 60)
        #expect(blue < 60)
    }

    @Test("An image with nothing in it samples nothing")
    func emptyImageYieldsNothing() {
        let clear = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { _ in }
        #expect(GarmentSegmenter.dominantSwatches(in: clear).isEmpty)
    }

    /// The add-garment flow routes on this code, and the error screen switches
    /// its copy on it.
    @Test("A model failure carries the code the capture screen reads")
    func failureCodeIsStable() {
        #expect(ClassificationError.modelUnavailable(.notEnabled).code == "ai_unavailable")
    }
}

// MARK: - Category roles

/// The role a garment plays in a look, which is the one thing that follows
/// from what the garment is.
@Suite("Category roles")
struct CategoryRoleTests {

    /// The whole mapping in one table: every category the closet sorts by, and
    /// the role a garment of that kind plays unless the wearer overrides it.
    /// Read against `allCases` rather than listed as the loop's only source, so
    /// a category the table has never heard of fails here.
    private static let expectedRoles: [ClothingCategory: GarmentRole] = [
        .outerwear: .layer,
        .tops: .essential,
        .bottoms: .essential,
        .shoes: .essential,
        .hats: .accessory,
        .scarves: .accessory,
        .glasses: .accessory,
        .jewellery: .accessory,
        .belts: .accessory,
        .socks: .accessory,
    ]

    @Test("Every category plays the role its kind implies", arguments: ClothingCategory.allCases)
    func categoryPlaysItsRole(category: ClothingCategory) throws {
        let testSubject = ClothingCategory.self

        let expected = try #require(
            Self.expectedRoles[category],
            "\(category.rawValue) is in the closet but not in the expected roles"
        )
        let resolved = try #require(
            testSubject.init(rawValue: category.rawValue),
            "\(category.rawValue) no longer reads back as the category it names"
        )

        #expect(
            resolved.role == expected,
            "\(category.rawValue) reads as \(resolved.role.label), not \(expected.label)"
        )
    }

    /// The other direction: a role the table keeps for a category that no longer
    /// exists would hide a removal behind a leftover expectation.
    @Test("The expected roles name exactly the categories the closet sorts by")
    func theTableCoversEveryCategory() {
        let testSubject = ClothingCategory.self

        #expect(
            Set(Self.expectedRoles.keys) == Set(testSubject.allCases),
            "the expected roles and the categories no longer name the same cases"
        )
    }
}

// MARK: - Per-garment attributes

@Suite("Garment attributes come off the garment")
struct GarmentAttributeTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    /// The category is the default, not the whole answer: two things in one
    /// category can play different parts in a look. A parka reads as the layer
    /// its category implies; a wool waistcoat worn as decoration over a shirt
    /// does not, and the garment keeps that choice.
    @Test("Two garments in one category can hold different roles")
    func roleIsPerGarmentNotPerCategory() throws {
        let context = try makeContext()
        let waistcoat = ClothingItem(
            name: "Wool Waistcoat", category: .outerwear, warmth: .midLayer,
            season: .autumn, bodyArea: .upperBody, role: .accessory
        )
        let parka = ClothingItem(
            name: "Down Parka", category: .outerwear, warmth: .heavy,
            season: .winter, bodyArea: .upperBody, role: .layer
        )
        context.insert(waistcoat)
        context.insert(parka)

        #expect(waistcoat.category == parka.category)
        #expect(waistcoat.role == .accessory)
        #expect(parka.role == .layer)
    }

    @Test("Season and body area round-trip through their raw storage")
    func attributesRoundTrip() throws {
        let context = try makeContext()
        let item = ClothingItem(
            name: "Linen Shirt", category: .tops, warmth: .light,
            season: .summer, bodyArea: .upperBody, role: .essential
        )
        context.insert(item)

        item.season = .winter
        item.bodyArea = .lowerBody
        item.role = .layer

        #expect(item.seasonRaw == "Winter")
        #expect(item.bodyAreaRaw == "Lower body")
        #expect(item.roleRaw == "Layer")
        #expect(item.season == .winter)
        #expect(item.bodyArea == .lowerBody)
        #expect(item.role == .layer)
    }

    /// Same guard as category and warmth: a value the app no longer knows must
    /// not make the closet unopenable. A role is the one optional field that
    /// still answers — an unknown override is no override, so the category's
    /// own role stands in.
    @Test("An unrecognised stored value reads as unset, or as the role its category implies")
    func unknownValuesFallBack() throws {
        let context = try makeContext()
        let item = ClothingItem(name: "Mystery", category: .tops, warmth: .light)
        context.insert(item)

        item.seasonRaw = "Monsoon"
        item.bodyAreaRaw = "Elbow"
        item.roleRaw = "Centrepiece"

        #expect(item.season == nil)
        #expect(item.bodyArea == nil)
        #expect(
            item.role == .essential,
            "an unknown role read as \(String(describing: item.role)), not its category's"
        )
    }

    /// A garment saved before the role existed stores no override at all.
    /// Nothing stands in for the season or the covered area, but the role is
    /// decided by what the garment is — a pair of shoes is an essential even
    /// when no photograph has been read.
    @Test("A garment with no stored role plays the part its category implies")
    func unsetAttributesStayUnset() throws {
        let context = try makeContext()
        let shoes = ClothingItem(name: "Old Boots", category: .shoes, warmth: .warm)
        context.insert(shoes)

        #expect(shoes.season == nil)
        #expect(shoes.bodyArea == nil)
        #expect(shoes.roleRaw == nil, "an untouched role was stored as an override")
        #expect(shoes.role == .essential)
    }

    @Test("Days since worn count calendar days, not 24-hour periods")
    func daysSinceWornIsCalendarDays() throws {
        let calendar = Calendar.current
        let lastNight = calendar.date(
            byAdding: .minute, value: -1, to: calendar.startOfDay(for: .now)
        )!
        let item = ClothingItem(name: "Tee", category: .tops, warmth: .light, lastWornDate: lastNight)
        #expect(item.daysSinceWorn == 1)

        item.markWorn()
        #expect(item.daysSinceWorn == 0)
        #expect(item.wornCount == 1)
    }

    /// A saved look showed three tiles and silently lost the fourth, because
    /// the ordering only walked the four layered categories.
    @Test("A saved look keeps its accessories in the ordered list")
    func accessoriesSurviveOrdering() throws {
        let context = try makeContext()
        let garments = [
            ClothingItem(name: "Tee", category: .tops, warmth: .light, bodyArea: .upperBody),
            ClothingItem(name: "Jeans", category: .bottoms, warmth: .light, bodyArea: .lowerBody),
            ClothingItem(name: "Sneakers", category: .shoes, warmth: .light, bodyArea: .feet),
            ClothingItem(name: "Wool Scarf", category: .scarves, warmth: .warm,
                         season: .winter, bodyArea: .neck, role: .accessory),
        ]
        for garment in garments { context.insert(garment) }

        let outfit = Outfit(name: "Cold Walk", items: garments)
        context.insert(outfit)

        #expect(outfit.orderedItems.count == 4)
        // The layered ones still lead, so the collage stacks correctly.
        #expect(outfit.orderedItems.prefix(3).map(\.category) == [.tops, .bottoms, .shoes])
        #expect(outfit.orderedItems.last?.category == .scarves)
    }
}
