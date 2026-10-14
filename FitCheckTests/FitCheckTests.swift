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
    /// change should never make the closet unopenable.
    @Test("Unknown raw values fall back instead of trapping")
    func unknownRawValueFallsBack() {
        let item = ClothingItem(name: "Mystery", category: .tops, warmth: .light)
        item.categoryRaw = "Umbrellas"
        item.warmthRaw = "Scorching"

        #expect(item.category == .tops)
        #expect(item.warmth == .allSeason)
    }

    @Test("Last-worn label reads Never, Today, or a date")
    func lastWornLabel() {
        let never = ClothingItem(name: "New Tee", category: .tops, warmth: .light)
        #expect(never.lastWornLabel == "Never")

        let today = ClothingItem(
            name: "Jeans", category: .bottoms, warmth: .allSeason, lastWornDate: .now
        )
        #expect(today.lastWornLabel == "Today")

        let past = ClothingItem(
            name: "Boots", category: .shoes, warmth: .warm,
            lastWornDate: Date(timeIntervalSinceNow: -60 * 60 * 24 * 10)
        )
        #expect(past.lastWornLabel != "Today")
        #expect(past.lastWornLabel != "Never")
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
            warmth: .allSeason,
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
        let shoes = ClothingItem(name: "Sneakers", category: .shoes, warmth: .allSeason)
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
            snapshot(context, "Blue Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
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
                snapshot(context, "Black Jeans", .bottoms, .allSeason, colours: "Charcoal", daysSinceWorn: 1),
            ],
            limit: 60
        )
        let listing = catalogue.listing

        #expect(listing.contains("Rust"))
        #expect(listing.contains("Warm"))
        #expect(listing.contains("worn 9 days ago"))
        #expect(listing.contains("never worn"))
        #expect(listing.contains("worn yesterday"))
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
        #expect(catalogue.listing.contains("unrecorded colour"))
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

    /// Cutting purely by age once left a closet with no shoes in the prompt
    /// because its only pair was among the oldest garments.
    @Test("The cap never drops the only garment for a part of the body")
    func capKeepsEveryPartOfTheBody() throws {
        let context = try makeContext()
        // Newest first, as the home tab orders them: eighty tees, then the
        // closet's only trousers and shoes at the very end.
        let closet = (1...80).map { snapshot(context, "Tee \($0)", .tops, .light) }
            + [
                snapshot(context, "Old Chinos", .bottoms, .allSeason),
                snapshot(context, "Old Boots", .shoes, .warm),
            ]
        let catalogue = OutfitGenerator.Catalogue(closet, limit: 60)
        let described = catalogue.codes.compactMap { catalogue.garment(for: $0)?.name }

        #expect(catalogue.describedCount == 60)
        #expect(described.contains("Old Chinos"))
        #expect(described.contains("Old Boots"))
        #expect(catalogue.closetGaps.isEmpty)
    }

    @Test("A gap is read off the whole closet, not off the model")
    func gapsComeFromTheCloset() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [
                snapshot(context, "White Tee", .tops, .light),
                snapshot(context, "Blue Jeans", .bottoms, .allSeason),
                // Socks sit on the feet but are an accessory: not shoes.
                snapshot(context, "Wool Socks", .socks, .warm),
            ],
            limit: 60
        )
        #expect(catalogue.closetGaps == [.shoes])
    }

    @Test("The schema builds for a real closet")
    func schemaBuilds() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(
            [
                snapshot(context, "White Tee", .tops, .light),
                snapshot(context, "Blue Jeans", .bottoms, .allSeason),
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
            ("Blue Jeans", .bottoms, .allSeason),
            ("Sneakers", .shoes, .allSeason),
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
        rationale: String = "A calm sentence about the weather."
    ) -> GeneratedContent {
        GeneratedContent(properties: [
            OutfitGenerator.Key.garments: garments,
            OutfitGenerator.Key.rationale: rationale,
        ])
    }

    @Test("Chosen codes become garment ids, in the order the model layered them")
    func mapsCodesToGarments() throws {
        let context = try makeContext()
        let pool = closet(context)
        let catalogue = OutfitGenerator.Catalogue(pool, limit: 60)

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g02", "g03"]),
            catalogue: catalogue
        )

        guard case .outfit(let ids, let reason) = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
        #expect(ids == pool.map(\.id))
        #expect(reason == "A calm sentence about the weather.")
    }

    /// The schema restricts the vocabulary but not repetition, and the same
    /// garment twice would draw a duplicate tile in the collage.
    @Test("A code repeated by the model is only worn once")
    func duplicatesAreCollapsed() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g01", "g02", "g03"]),
            catalogue: catalogue
        )

        guard case .outfit(let ids, _) = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
    }

    /// Defence in depth: the schema should make this impossible, so if one
    /// ever arrives it is dropped rather than crashing the collage.
    @Test("A code outside the closet is discarded")
    func strayCodeIsDropped() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g02", "g03", "g77"]),
            catalogue: catalogue
        )

        guard case .outfit(let ids, _) = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
    }

    /// The closet has no shoes, so no complete look exists — and the model
    /// still said what it would wear, so "Show a partial look" needs no
    /// second request.
    @Test("A closet with a gap yields noMatch, carrying the partial look with it")
    func gapBecomesNoMatchWithPartial() throws {
        let context = try makeContext()
        let shoeless = Array(closet(context).prefix(2))
        let catalogue = OutfitGenerator.Catalogue(shoeless, limit: 60)

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g02"]),
            catalogue: catalogue
        )

        guard case .noMatch(let missing, let partial) = outcome else {
            Issue.record("Expected noMatch, got \(outcome)")
            return
        }
        #expect(missing == [.shoes])
        #expect(partial.count == 2)
    }

    /// The closet can dress someone, so leaving the shoes out is the model
    /// falling short. Shown as an outfit, it was a look with bare feet and a
    /// confident rationale.
    @Test("An incomplete choice from a complete closet is never shown as an outfit")
    func incompleteChoiceIsNotAnOutfit() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g02"]),
            catalogue: catalogue
        )

        guard case .unavailable(let reason) = outcome else {
            Issue.record("Expected a retryable failure, got \(outcome)")
            return
        }
        #expect(reason.isRetryable)
    }

    @Test("Choosing nothing from a complete closet is a failed attempt, not an outfit")
    func emptyChoiceIsNotAnOutfit() throws {
        let context = try makeContext()
        let catalogue = OutfitGenerator.Catalogue(closet(context), limit: 60)

        let outcome = OutfitGenerator.outcome(from: answer(garments: []), catalogue: catalogue)

        guard case .unavailable = outcome else {
            Issue.record("Expected a failed attempt, got \(outcome)")
            return
        }
    }

    @Test("A dress covers the upper and lower body at once")
    @MainActor
    func wholeBodyGarmentCompletesTheLook() throws {
        let context = try makeContext()
        let dress = ClothingItem(name: "Slip Dress", category: .tops, warmth: .light, bodyArea: .wholeBody)
        let shoes = ClothingItem(name: "Loafers", category: .shoes, warmth: .allSeason)
        context.insert(dress)
        context.insert(shoes)
        let catalogue = OutfitGenerator.Catalogue(
            [GarmentSnapshot(dress), GarmentSnapshot(shoes)],
            limit: 60
        )

        let outcome = OutfitGenerator.outcome(
            from: answer(garments: ["g01", "g02"]),
            catalogue: catalogue
        )

        guard case .outfit = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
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

    /// There is no catalogue to send, so this must not cost a model request.
    @Test("An empty closet is a no-match without asking the model")
    func emptyClosetShortCircuits() async {
        let outcome = await OutfitGenerator.generate(
            .init(
                garments: [],
                weather: .placeholder,
                occasion: nil,
                coldSensitivity: 50,
                preferredStyle: "Smart Casual"
            )
        )

        guard case .noMatch(let missing, let partial) = outcome else {
            Issue.record("Expected noMatch, got \(outcome)")
            return
        }
        // Checked before the model's availability: an empty closet asks for
        // a garment on every device, rather than blaming Apple Intelligence.
        #expect(missing.isEmpty)
        #expect(partial.isEmpty)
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
    @Test("The schema offers exactly the values the app knows, for all five fields")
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
            #expect(schema.contains(role.rawValue))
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

    /// The point of moving role onto the garment: two things in one category
    /// can play different parts in a look. A switch over `ClothingCategory`
    /// could not express this, which is why it is gone.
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
        #expect(waistcoat.role != parka.role)
        #expect(waistcoat.isAccessory)
        #expect(!parka.isAccessory)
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
    /// not make the closet unopenable.
    @Test("An unrecognised stored value falls back instead of trapping")
    func unknownValuesFallBack() throws {
        let context = try makeContext()
        let item = ClothingItem(name: "Mystery", category: .tops, warmth: .light)
        context.insert(item)

        item.seasonRaw = "Monsoon"
        item.bodyAreaRaw = "Elbow"
        item.roleRaw = "Centrepiece"

        #expect(item.season == .yearRound)
        #expect(item.bodyArea == .upperBody)
        #expect(item.role == .essential)
    }

    /// A fixed default made every garment saved before these fields existed
    /// an essential that covers the upper body — shoes and scarves included —
    /// and the stylist is told to trust these columns.
    @Test("A garment with nothing recorded reads as what its category implies")
    func unsetAttributesFollowTheCategory() throws {
        let context = try makeContext()
        let shoes = ClothingItem(name: "Old Boots", category: .shoes, warmth: .warm)
        let scarf = ClothingItem(name: "Old Scarf", category: .scarves, warmth: .warm)
        context.insert(shoes)
        context.insert(scarf)

        #expect(shoes.seasonRaw == nil)
        #expect(shoes.bodyArea == .feet)
        #expect(shoes.role == .essential)
        #expect(scarf.bodyArea == .neck)
        #expect(scarf.role == .accessory)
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
            ClothingItem(name: "Jeans", category: .bottoms, warmth: .allSeason, bodyArea: .lowerBody),
            ClothingItem(name: "Sneakers", category: .shoes, warmth: .allSeason, bodyArea: .feet),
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
