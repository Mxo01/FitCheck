import Testing
import Foundation
import SwiftData
import UIKit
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

// MARK: - Warmth banding

@Suite("Warmth")
struct WarmthTests {

    @Test("Colder temperatures demand higher warmth ranks")
    func bandsShiftWithTemperature() {
        let freezing = Warmth.suited(toFeelsLike: 0)
        let mild = Warmth.suited(toFeelsLike: 14)
        let hot = Warmth.suited(toFeelsLike: 30)

        #expect(freezing.lowerBound > mild.lowerBound)
        #expect(mild.lowerBound > hot.lowerBound)
        #expect(freezing.contains(Warmth.heavy.rank))
        #expect(hot.contains(Warmth.light.rank))
    }

    @Test("Heavy garments are excluded from hot-weather bands")
    func heavyExcludedWhenHot() {
        #expect(!Warmth.suited(toFeelsLike: 30).contains(Warmth.heavy.rank))
    }
}

// MARK: - Generation

@MainActor
@Suite("OutfitGenerator")
struct OutfitGeneratorTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func weather(feelsLike: Double) -> WeatherSnapshot {
        WeatherSnapshot(
            temperature: feelsLike, feelsLike: feelsLike,
            high: feelsLike + 3, low: feelsLike - 3,
            precipitationChance: 0.2, windSpeed: 11,
            condition: "Overcast", symbolName: "cloud",
            locationName: "Pisa, Italy", retrievedAt: .now
        )
    }

    private func snapshot(
        _ context: ModelContext,
        _ name: String,
        _ category: ClothingCategory,
        _ warmth: Warmth,
        daysSinceWorn: Int? = nil
    ) -> GarmentSnapshot {
        let item = ClothingItem(name: name, category: category, warmth: warmth)
        context.insert(item)
        return GarmentSnapshot(
            id: item.persistentModelID,
            name: name,
            category: category,
            warmth: warmth,
            daysSinceWorn: daysSinceWorn
        )
    }

    private func request(
        _ garments: [GarmentSnapshot],
        feelsLike: Double = 14,
        coldSensitivity: Int = 50,
        occasion: String? = nil,
        condition: String = "Overcast"
    ) -> OutfitGenerator.Request {
        var conditions = weather(feelsLike: feelsLike)
        conditions.condition = condition
        return .init(
            garments: garments,
            weather: conditions,
            occasion: occasion,
            coldSensitivity: coldSensitivity,
            preferredStyle: "Smart Casual"
        )
    }

    /// A closet with one of everything, so each test only has to vary the day.
    private func fullCloset(_ context: ModelContext) -> [GarmentSnapshot] {
        [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
            snapshot(context, "Wool Scarf", .scarves, .warm),
            snapshot(context, "Beanie", .hats, .warm),
            snapshot(context, "Sunglasses", .glasses, .light),
            snapshot(context, "Gold Necklace", .jewellery, .light),
            snapshot(context, "Leather Belt", .belts, .allSeason),
            snapshot(context, "Wool Socks", .socks, .warm),
        ]
    }

    private func categories(of outcome: GenerationOutcome, in pool: [GarmentSnapshot]) -> Set<ClothingCategory> {
        guard case .outfit(let ids, _) = outcome else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: pool.map { ($0.id, $0) })
        return Set(ids.compactMap { byID[$0]?.category })
    }

    // MARK: Skipping

    /// Skip has to move on. Handing back the look the user just skipped is
    /// the same as the button doing nothing.
    @Test("Excluding the current look picks different garments")
    func skipAvoidsTheCurrentLook() async throws {
        let context = try makeContext()
        let closet = [
            snapshot(context, "White Tee", .tops, .light),
            snapshot(context, "Grey Tee", .tops, .light),
            snapshot(context, "Blue Jeans", .bottoms, .allSeason),
            snapshot(context, "Black Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
            snapshot(context, "Brogues", .shoes, .allSeason),
        ]

        let first = await OutfitGenerator.generate(request(closet, feelsLike: 18))
        guard case .outfit(let firstIDs, _) = first else {
            Issue.record("Expected an outfit")
            return
        }

        var skipped = request(closet, feelsLike: 18)
        skipped.excluding = Set(firstIDs)
        let second = await OutfitGenerator.generate(skipped)
        guard case .outfit(let secondIDs, _) = second else {
            Issue.record("Expected an outfit")
            return
        }

        #expect(Set(firstIDs).isDisjoint(with: Set(secondIDs)))
        #expect(secondIDs.count == firstIDs.count)
    }

    /// With one garment per category there is nothing else to offer, and a
    /// repeated look beats an incomplete one.
    @Test("A closet with no alternatives still returns a complete look")
    func skipFallsBackWhenNothingElseFits() async throws {
        let context = try makeContext()
        let closet = [
            snapshot(context, "Only Tee", .tops, .light),
            snapshot(context, "Only Jeans", .bottoms, .allSeason),
            snapshot(context, "Only Sneakers", .shoes, .allSeason),
        ]

        var skipped = request(closet, feelsLike: 18)
        skipped.excluding = Set(closet.map(\.id))
        let outcome = await OutfitGenerator.generate(skipped)

        guard case .outfit(let ids, _) = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
    }

    // MARK: Accessories

    /// The whole point of the accessory rules: a mild day with nothing asked
    /// for produces a plain outfit, not a pile of extras.
    @Test("A mild, unremarkable day suggests no accessories at all")
    func mildDayHasNoAccessories() async throws {
        let context = try makeContext()
        let closet = fullCloset(context)

        let outcome = await OutfitGenerator.generate(request(closet, feelsLike: 19))
        let picked = categories(of: outcome, in: closet)

        #expect(picked.isSuperset(of: Set(ClothingCategory.essentials)))
        #expect(picked.allSatisfy { $0.role != .accessory })
    }

    @Test("Cold pulls in a scarf, and colder still a hat")
    func coldSuggestsWarmAccessories() async throws {
        let context = try makeContext()
        let closet = fullCloset(context)

        let chilly = categories(of: await OutfitGenerator.generate(request(closet, feelsLike: 10)), in: closet)
        #expect(chilly.contains(.scarves))
        #expect(chilly.contains(.socks))
        #expect(!chilly.contains(.hats), "10°C is scarf weather, not hat weather")

        let freezing = categories(of: await OutfitGenerator.generate(request(closet, feelsLike: 2)), in: closet)
        #expect(freezing.contains(.hats))
        #expect(freezing.contains(.scarves))
    }

    @Test("Sunglasses need a bright sky and a mild day, not just one of the two")
    func glassesNeedSunAndWarmth() async throws {
        let context = try makeContext()
        let closet = fullCloset(context)

        let bright = categories(of: await OutfitGenerator.generate(
            request(closet, feelsLike: 22, condition: "Clear")
        ), in: closet)
        #expect(bright.contains(.glasses))

        let brightAndCold = categories(of: await OutfitGenerator.generate(
            request(closet, feelsLike: 4, condition: "Clear")
        ), in: closet)
        #expect(!brightAndCold.contains(.glasses))

        let dull = categories(of: await OutfitGenerator.generate(
            request(closet, feelsLike: 22, condition: "Overcast")
        ), in: closet)
        #expect(!dull.contains(.glasses))
    }

    @Test("The occasion is what asks for jewellery and a belt")
    func occasionDrivesDressAccessories() async throws {
        let context = try makeContext()
        let closet = fullCloset(context)

        let dinner = categories(of: await OutfitGenerator.generate(
            request(closet, feelsLike: 18, occasion: "Dinner with friends")
        ), in: closet)
        #expect(dinner.contains(.jewellery))
        #expect(!dinner.contains(.belts))

        let office = categories(of: await OutfitGenerator.generate(
            request(closet, feelsLike: 18, occasion: "Office day")
        ), in: closet)
        #expect(office.contains(.belts))
        #expect(!office.contains(.jewellery))
    }

    /// Accessories must never stand in for a missing essential — a closet of
    /// scarves and rings is still a closet with nothing to wear.
    @Test("Accessories alone never make a complete outfit")
    func accessoriesDoNotCompleteALook() async throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Wool Scarf", .scarves, .warm),
            snapshot(context, "Beanie", .hats, .warm),
            snapshot(context, "Gold Necklace", .jewellery, .light),
        ]

        let outcome = await OutfitGenerator.generate(request(garments, feelsLike: 2))
        guard case .noMatch(let missing) = outcome else {
            Issue.record("Expected noMatch, got \(outcome)")
            return
        }
        #expect(Set(missing) == Set(ClothingCategory.essentials))
    }

    @Test("A closet missing an essential category yields noMatch, not a partial outfit")
    func missingEssentialsYieldsNoMatch() async throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            // No shoes.
        ]

        let outcome = await OutfitGenerator.generate(request(garments))

        guard case .noMatch(let missing) = outcome else {
            Issue.record("Expected noMatch, got \(outcome)")
            return
        }
        #expect(missing == [.shoes])
    }

    @Test("A complete closet produces one garment per essential category")
    func completeClosetProducesOutfit() async throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
        ]

        let outcome = await OutfitGenerator.generate(request(garments))

        guard case .outfit(let ids, let reason) = outcome else {
            Issue.record("Expected outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
        #expect(!reason.isEmpty)
    }

    /// Outerwear is optional by design — forcing a coat into mild weather was
    /// the behaviour this guards against.
    @Test("Outerwear is skipped in mild weather but included when cold")
    func outerwearIsWeatherDependent() async throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
            snapshot(context, "Wool Coat", .outerwear, .heavy),
        ]

        let mild = await OutfitGenerator.generate(request(garments, feelsLike: 22))
        let cold = await OutfitGenerator.generate(request(garments, feelsLike: 2))

        guard case .outfit(let mildIDs, _) = mild,
              case .outfit(let coldIDs, _) = cold else {
            Issue.record("Expected outfits for both temperatures")
            return
        }
        #expect(mildIDs.count == 3, "A 22°C day should not include a heavy coat")
        #expect(coldIDs.count == 4, "A 2°C day should layer outerwear")
    }

    @Test("Warmth fit outranks recency when picking within a category")
    func warmthBeatsRecency() async throws {
        let context = try makeContext()
        // The light tee was worn today; the warm knit hasn't been worn in a
        // month. At 2°C the knit must still win on warmth.
        let garments = [
            snapshot(context, "Light Tee", .tops, .light, daysSinceWorn: 30),
            snapshot(context, "Warm Knit", .tops, .warm, daysSinceWorn: 0),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            snapshot(context, "Boots", .shoes, .warm),
        ]
        let knitID = garments[1].id

        let outcome = await OutfitGenerator.generate(request(garments, feelsLike: 2))

        guard case .outfit(let ids, _) = outcome else {
            Issue.record("Expected outfit, got \(outcome)")
            return
        }
        #expect(ids.contains(knitID), "Expected the warm knit despite being worn today")
    }

    /// Someone who runs cold should be dressed as if it were colder than the
    /// thermometer says.
    @Test("Cold sensitivity shifts the chosen warmth band")
    func coldSensitivityShiftsSelection() async throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
            snapshot(context, "Sneakers", .shoes, .allSeason),
            snapshot(context, "Jacket", .outerwear, .midLayer),
        ]

        // 18°C is just above the band that calls for a layer.
        let runsHot = await OutfitGenerator.generate(
            request(garments, feelsLike: 18, coldSensitivity: 100)
        )
        let runsCold = await OutfitGenerator.generate(
            request(garments, feelsLike: 18, coldSensitivity: 0)
        )

        guard case .outfit(let hotIDs, _) = runsHot,
              case .outfit(let coldIDs, _) = runsCold else {
            Issue.record("Expected outfits for both sensitivities")
            return
        }
        #expect(coldIDs.count >= hotIDs.count)
    }

    @Test("Partial look returns whatever fits without demanding completeness")
    func partialLookIgnoresMissingCategories() throws {
        let context = try makeContext()
        let garments = [
            snapshot(context, "Tee", .tops, .light),
            snapshot(context, "Jeans", .bottoms, .allSeason),
        ]

        let ids = OutfitGenerator.partial(request(garments))
        #expect(ids.count == 2)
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

// MARK: - Generation without a forecast

@MainActor
@Suite("Generation without weather")
struct PlaceholderWeatherTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    /// Regression guard: generation used to bail out entirely when WeatherKit
    /// returned nothing, which made the whole app unusable on an unsigned
    /// build.
    @Test("A closet still produces a look when no forecast is available")
    func generatesAgainstPlaceholder() async throws {
        let context = try makeContext()
        let garments = [
            ("Tee", ClothingCategory.tops, Warmth.light),
            ("Jeans", .bottoms, .allSeason),
            ("Sneakers", .shoes, .allSeason),
        ].map { name, category, warmth -> GarmentSnapshot in
            let item = ClothingItem(name: name, category: category, warmth: warmth)
            context.insert(item)
            return GarmentSnapshot(item)
        }

        let outcome = await OutfitGenerator.generate(
            .init(
                garments: garments,
                weather: .placeholder,
                occasion: nil,
                coldSensitivity: 50,
                preferredStyle: "Smart Casual"
            )
        )

        guard case .outfit(let ids, let reason) = outcome else {
            Issue.record("Expected an outfit, got \(outcome)")
            return
        }
        #expect(ids.count == 3)
        // The rationale must not quote the stand-in's invented temperature.
        #expect(!reason.contains("16°C"))
        #expect(reason.lowercased().contains("aren't available"))
    }
}
