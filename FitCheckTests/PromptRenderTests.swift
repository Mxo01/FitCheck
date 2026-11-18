import Testing
import Foundation
import SwiftData
import FoundationModels
@testable import FitCheck

// MARK: - Fixture

/// A real in-memory closet, because a garment code only exists once a
/// `GarmentSnapshot` carries a `PersistentIdentifier` — and that only comes
/// from a store. A real container is what the app has; nothing here reaches
/// Apple Intelligence or the network.
private enum Closet {

    /// The codes `Catalogue` assigns, in the order the garments are described.
    /// `g01` is the first garment added, `g03` the last.
    static let codes = ["g01", "g02", "g03"]

    /// One garment of the fixture: a top, a bottom and shoes, one per layer of
    /// a look.
    struct Definition {
        let name: String
        let category: ClothingCategory
        let warmth: Warmth
        let area: BodyArea
    }

    static let definitions: [Definition] = [
        Definition(name: "Blue Oxford Shirt", category: .tops, warmth: .light, area: .upperBody),
        Definition(name: "Navy Chinos", category: .bottoms, warmth: .light, area: .lowerBody),
        Definition(name: "Leather Boots", category: .shoes, warmth: .warm, area: .feet),
    ]

    /// The names of those garments, in the order the codes are assigned — read
    /// back from the definitions, so a code is checked against what went into
    /// the store and not against a second list.
    static let names = definitions.map(\.name)

    struct Fixture {
        /// Held so the store outlives the ids read from it.
        let container: ModelContainer
        let catalogue: OutfitGenerator.Catalogue

        /// The id behind a code, resolved the same way the generator resolves
        /// it, so an expectation never hand-writes an id.
        func id(forCode code: String) -> PersistentIdentifier? {
            catalogue.garment(for: code)?.id
        }

        /// The id of a garment in the same store that the catalogue was never
        /// built from — what a selection holds after a garment leaves the
        /// described set.
        func unlistedID() -> PersistentIdentifier {
            let context = ModelContext(container)
            let item = ClothingItem(name: "Unlisted Cap", category: .hats, warmth: .light)
            context.insert(item)
            return item.persistentModelID
        }
    }

    /// Three garments, one per layer of a look: a top, a bottom and shoes.
    static func make() throws -> Fixture {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)

        let garments = Self.definitions.map { definition -> GarmentSnapshot in
            let item = ClothingItem(
                name: definition.name,
                category: definition.category,
                warmth: definition.warmth,
                season: .autumn,
                bodyArea: definition.area,
                role: .essential,
                colours: "Navy, Stone"
            )
            context.insert(item)

            return GarmentSnapshot(
                id: item.persistentModelID,
                name: definition.name,
                category: definition.category,
                warmth: definition.warmth,
                season: .autumn,
                bodyArea: definition.area,
                role: .essential,
                colours: "Navy, Stone",
                daysSinceWorn: nil
            )
        }

        return Fixture(
            container: container,
            catalogue: OutfitGenerator.Catalogue(garments, limit: OutfitGenerator.catalogueLimit)
        )
    }
}

// MARK: - The request template

/// What Fit Check tells the model about one request.
///
/// Pure text: `render` reads the request and the catalogue and nothing else,
/// so every assertion here is a string comparison against real values. No
/// session is opened and no forecast is fetched — the weather is a value the
/// test hands in.
@Suite("Stylist prompt rendering")
struct PromptRenderTests {

    /// The copy the app promises, quoted once. These are pinned on purpose:
    /// reword one and what the model is told has moved.
    private enum Wording {
        /// Said when the wearer typed nothing.
        static let emptyAsk = "Nothing specific. Dress them for the day."
        /// Said instead of a forecast, with the temperature ban attached.
        static let placeholderWeather = "Unknown: no forecast is available. Do not mention a temperature."
        static let unknownPlace = "place unknown"
        static let nothingOnScreen = "Nothing."
        /// The wearer's own words, as they would arrive from the composer.
        static let ask = "A wedding guest, mid-afternoon"

        /// A day where no reading is a whole number, so every rounding in
        /// `describe` is exercised: 6.4 → 6, 4.6 → 5, 3.2 → 3, 9.7 → 10,
        /// 17.6 → 18, 0.35 → 35%.
        static let weather = WeatherSnapshot(
            temperature: 6.4,
            feelsLike: 4.6,
            high: 9.7,
            low: 3.2,
            precipitationChance: 0.35,
            windSpeed: 17.6,
            condition: "Overcast",
            symbolName: "cloud",
            locationName: "Milan",
            retrievedAt: Date(timeIntervalSince1970: 0)
        )
    }

    /// Asks that mean "nothing in particular": absent, empty, or only space.
    private static let emptyAsks: [String?] = [nil, "", "   \n\t "]

    /// A fixed instant, so a rendered moment never depends on the wall clock.
    /// The rendered date text is deliberately not asserted: `Date.FormatStyle`
    /// prints in the device's own time zone.
    private static let fixedMoment = Date(timeIntervalSince1970: 0)

    /// A wearer in the middle of the cold-sensitivity scale.
    private static let coldSensitivity = 50
    /// The style the Settings tab calls "Smart Casual".
    private static let preferredStyle = "Smart Casual"

    /// The language the answer is asked in: British English, the locale the
    /// prompt used to be pinned to, so no existing assertion changed shape.
    private static let language = "en_GB"

    /// A request for the template. `garments` stays empty because `render`
    /// reads the catalogue, not the request's own list: the caller has already
    /// turned them into one.
    private func request(
        occasion: String? = nil,
        weather: WeatherSnapshot = Wording.weather,
        excluding: Set<PersistentIdentifier> = []
    ) -> OutfitGenerator.Request {
        OutfitGenerator.Request(
            garments: [],
            weather: weather,
            occasion: occasion,
            coldSensitivity: Self.coldSensitivity,
            preferredStyle: Self.preferredStyle,
            lookScope: .simple,
            language: Self.language,
            excluding: excluding,
            now: Self.fixedMoment
        )
    }

    // MARK: The ask

    @Test(
        "An absent, empty or blank ask becomes the line that dresses them for the day",
        arguments: Self.emptyAsks
    )
    func emptyAskBecomesTheNothingSpecificLine(ask: String?) throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()

        let rendered = testSubject.render(request(occasion: ask), catalogue: closet.catalogue)

        #expect(rendered.contains(Wording.emptyAsk))
    }

    @Test("The wearer's own words appear verbatim, with their surrounding space trimmed")
    func askIsRenderedVerbatimAndTrimmed() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()
        let paddedAsk = "  \(Wording.ask)  \n"

        let rendered = testSubject.render(request(occasion: paddedAsk), catalogue: closet.catalogue)

        #expect(rendered.contains(Wording.ask))
        #expect(!rendered.contains(paddedAsk), "the ask went in with its surrounding whitespace")
    }

    // MARK: The weather

    @Test("A placeholder forecast forbids mentioning a temperature")
    func placeholderWeatherForbidsMentioningATemperature() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()

        let rendered = testSubject.render(request(weather: .placeholder), catalogue: closet.catalogue)

        #expect(rendered.contains(Wording.placeholderWeather))
        #expect(
            !rendered.contains("°C"),
            "a stand-in forecast carried a temperature, which the app does not know"
        )
    }

    @Test("A real forecast states the condition, both temperatures, the day's range, wind and rain")
    func realWeatherStatesEveryReading() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()

        let rendered = testSubject.render(request(), catalogue: closet.catalogue)

        #expect(rendered.contains("Overcast, 6°C (feels like 5°C)"))
        #expect(rendered.contains("today between 3°C and 10°C"))
        #expect(rendered.contains("wind 18 km/h"))
        #expect(rendered.contains("35% chance of rain"))
    }

    // MARK: The place

    @Test("The place name is said when the forecast knows one")
    func placeNameAppears() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()

        let rendered = testSubject.render(request(), catalogue: closet.catalogue)

        #expect(rendered.contains(Wording.weather.locationName))
        #expect(!rendered.contains(Wording.unknownPlace))
    }

    @Test("An unnamed place reads as unknown rather than as a gap")
    func unnamedPlaceReadsUnknown() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()
        var weather = Wording.weather
        weather.locationName = ""

        let rendered = testSubject.render(request(weather: weather), catalogue: closet.catalogue)

        #expect(rendered.contains(Wording.unknownPlace))
    }

    // MARK: What is on screen

    @Test("The garments on screen are listed by the code the model reads")
    func onScreenExclusionsAreListedByCode() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()
        #expect(closet.catalogue.codes == Closet.codes, "the fixture's codes no longer match the catalogue")

        let onScreen = [Closet.codes[1], Closet.codes[0]]
        let excluded = Set(onScreen.compactMap(closet.id(forCode:)))
        #expect(excluded.count == onScreen.count, "a fixture id failed to resolve")

        let rendered = testSubject.render(request(excluding: excluded), catalogue: closet.catalogue)

        let expectedLine = onScreen.sorted().joined(separator: ", ")
        #expect(rendered.contains("ON SCREEN NOW\n\(expectedLine)\n\n"))
    }

    @Test("Nothing on screen reads as nothing, not as an empty list")
    func emptyExclusionListReadsNothing() throws {
        let testSubject = StylistPrompt.self
        let closet = try Closet.make()

        let rendered = testSubject.render(request(), catalogue: closet.catalogue)

        #expect(rendered.contains("ON SCREEN NOW\n\(Wording.nothingOnScreen)\n\n"))
    }

    // MARK: The fixed instructions

    /// One look scope, named as the Settings tab names it, so a failure says
    /// which scope drifted.
    struct ScopeReading: Sendable, CustomStringConvertible {
        let label: String
        let scope: UserSettings.LookScope

        var description: String { label }
    }

    private static let scopes: [ScopeReading] = [
        ScopeReading(label: "Semplice", scope: .simple),
        ScopeReading(label: "Completo", scope: .complete),
    ]

    @Test("The instructions quote the same cap the schema enforces", arguments: Self.scopes)
    func instructionsQuoteTheScopeCap(reading: ScopeReading) {
        let testSubject = StylistPrompt.self

        let instructions = testSubject.instructions(for: reading.scope, language: Self.language)

        #expect(instructions.contains("At most \(reading.scope.maximumElements) garments"))
    }

    /// The two scope paragraphs are the only difference in the whole text, so
    /// reading both scopes must show each one's own wording and never the
    /// other's: a stray paste would leave a "Semplice" wearer told to complete
    /// a look by body area.
    @Test("Each scope carries its own paragraph and no other", arguments: Self.scopes)
    func eachScopeSpeaksForItself(reading: ScopeReading) throws {
        let testSubject = StylistPrompt.self
        let other = try #require(Self.scopes.first { $0.scope != reading.scope })

        let instructions = testSubject.instructions(for: reading.scope, language: Self.language)

        #expect(instructions.contains("\"\(reading.scope.rawValue)\""))
        #expect(!instructions.contains("\"\(other.scope.rawValue)\""), "the other scope's paragraph was in the same instructions")
    }

    @Test("The instructions name no garment, whatever the scope", arguments: Self.scopes)
    func instructionsLeaveTheChoiceToTheModel(reading: ScopeReading) {
        let testSubject = StylistPrompt.self

        let instructions = testSubject.instructions(for: reading.scope, language: Self.language)

        #expect(!instructions.contains("Shirt"))
        #expect(!instructions.contains("Coat"))
        #expect(!instructions.contains("code | "), "the closet listing leaked into the fixed instructions")
    }
}

// MARK: - Reading the answer back

/// The generator's pure half: the empty-closet answer and the reader that
/// turns model output into a `Look`.
///
/// The answer is built by hand — `GeneratedContent(properties:)` — so nothing
/// here needs a session, a device with Apple Intelligence, or a network.
@Suite("Generator answer reading")
struct GeneratorParsingTests {

    /// The copy that reaches the wearer, and the answers built by hand.
    private enum Wording {
        /// What the home tab says when the closet holds nothing.
        static let emptyCloset = "Your closet is empty, so there is nothing to build a look from yet."
        static let ask = "Something warm"
        /// A code that is not in the closet: the reader must drop it.
        static let inventedCode = "g99"
        static let title = "Rainy Tuesday"
        static let message = "The wool layer suits the damp morning."
        static let paddedTitle = "  \(title)  "
        static let paddedMessage = "\n  \(message)\t\n"
        /// What the framework's own wording looks like when passed through.
        static let failureReason = "Apple Intelligence is busy. Give it a moment and try again."
        /// The framework's own detail, carried inside a hand-built error. Never
        /// shown: `ModelUnavailability` maps the case, not the detail.
        static let frameworkDetail = "stub failure detail"

        /// The sentences `ModelUnavailability` writes for the framework errors
        /// that carry no wording of their own. Pinned because they are what
        /// the wearer reads instead of a look.
        static let contextWindow = "There was too much to weigh up at once. Try again, or trim the closet."
        static let declined = "Apple Intelligence declined this one. Try describing the day differently."
        static let unsupportedLanguage = "Apple Intelligence doesn't support this language yet."
        static let unreadable = "Apple Intelligence answered with something Fit Check couldn't read. Try again."
        static let concurrentRequest = "Another request is still running. Try again in a moment."
    }

    /// The language the answer is asked in. The empty-closet guard runs before
    /// any prompt is written, so only the value has to be present.
    private static let language = "en_GB"

    /// One reason the model is out of reach, with the title, the sentence and
    /// the retry the screen promises for it. All three are pinned: they are what
    /// the wearer reads instead of a look.
    struct UnavailabilityReading: Sendable, CustomStringConvertible {
        let label: String
        let unavailability: ModelUnavailability
        let title: String
        let message: String
        let isRetryable: Bool

        var description: String { label }
    }

    private static let unavailabilities: [UnavailabilityReading] = [
        UnavailabilityReading(
            label: "device not eligible",
            unavailability: .deviceNotEligible,
            title: "Apple Intelligence isn't available",
            message: "Fit Check builds every outfit on this iPhone's own model, and this device doesn't support it.",
            isRetryable: false
        ),
        UnavailabilityReading(
            label: "not enabled",
            unavailability: .notEnabled,
            title: "Apple Intelligence is switched off",
            message: "Turn it on in Settings › Apple Intelligence & Siri, then come back and try again.",
            isRetryable: true
        ),
        UnavailabilityReading(
            label: "model not ready",
            unavailability: .modelNotReady,
            title: "Apple Intelligence is still preparing",
            message: "The model is still downloading in the background. This usually takes a few minutes.",
            isRetryable: true
        ),
        // A failure carries the framework's own sentence, so the message here is
        // the reason that went in.
        UnavailabilityReading(
            label: "request failed",
            unavailability: .failed(Wording.failureReason),
            title: "Couldn't style a look",
            message: Wording.failureReason,
            isRetryable: true
        ),
    ]

    /// One framework error and the reason it has to become. The error is built
    /// at the point of use: `GenerationError` is not `Sendable`, and the table
    /// itself has to be for the test to take it as an argument.
    struct FailureReading: Sendable, CustomStringConvertible {
        let label: String
        let error: @Sendable () -> LanguageModelSession.GenerationError
        let expected: ModelUnavailability

        var description: String { label }
    }

    /// Every case the framework can hand back. `rateLimited` is the one the
    /// app sees most, and the two that share an answer are listed separately:
    /// a case folded away from its neighbour would otherwise go unnoticed.
    private static let failures: [FailureReading] = [
        FailureReading(
            label: "assets unavailable",
            error: { .assetsUnavailable(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .modelNotReady
        ),
        FailureReading(
            label: "context window exceeded",
            error: { .exceededContextWindowSize(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.contextWindow)
        ),
        FailureReading(
            label: "guardrail violation",
            error: { .guardrailViolation(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.declined)
        ),
        FailureReading(
            label: "refusal",
            error: {
                .refusal(
                    .init(transcriptEntries: []),
                    .init(debugDescription: Wording.frameworkDetail)
                )
            },
            expected: .failed(Wording.declined)
        ),
        FailureReading(
            label: "unsupported language",
            error: { .unsupportedLanguageOrLocale(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.unsupportedLanguage)
        ),
        FailureReading(
            label: "rate limited",
            error: { .rateLimited(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.failureReason)
        ),
        FailureReading(
            label: "concurrent requests",
            error: { .concurrentRequests(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.concurrentRequest)
        ),
        FailureReading(
            label: "unsupported guide",
            error: { .unsupportedGuide(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.unreadable)
        ),
        FailureReading(
            label: "decoding failure",
            error: { .decodingFailure(.init(debugDescription: Wording.frameworkDetail)) },
            expected: .failed(Wording.unreadable)
        ),
    ]

    // MARK: The empty closet

    /// The guard runs before anything is asked of the model, which is why this
    /// test can prove it without one: on a device with no Apple Intelligence the
    /// same request would otherwise come back `.unavailable`.
    @Test("An empty closet answers with an empty, incomplete look and no model call")
    func emptyClosetAnswersWithoutTheModel() async {
        let testSubject = OutfitGenerator.self

        let outcome = await testSubject.generate(
            OutfitGenerator.Request(
                garments: [],
                weather: .placeholder,
                occasion: Wording.ask,
                coldSensitivity: 50,
                preferredStyle: "Smart Casual",
                lookScope: .complete,
                language: Self.language
            )
        )

        guard case .look(let look) = outcome else {
            Issue.record("An empty closet must answer with a look, not an unavailability")
            return
        }

        #expect(look.ids.isEmpty)
        #expect(!look.isComplete)
        #expect(look.title.isEmpty)
        #expect(look.message == Wording.emptyCloset)
    }

    // MARK: Reading the answer

    @Test("Repeated codes collapse, unknown codes drop, and the order the model gave is kept")
    func lookReadsCodesBackIntoGarments() throws {
        let testSubject = OutfitGenerator.self
        let closet = try Closet.make()

        let codes: [String] = [Closet.codes[1], Closet.codes[0], Closet.codes[1], Wording.inventedCode]
        let content = GeneratedContent(properties: [
            OutfitGenerator.Key.garments: codes,
            OutfitGenerator.Key.isComplete: true,
            OutfitGenerator.Key.title: Wording.paddedTitle,
            OutfitGenerator.Key.message: Wording.paddedMessage,
        ])

        let look = testSubject.look(from: content, catalogue: closet.catalogue)

        let expectedIDs = [Closet.codes[1], Closet.codes[0]].compactMap(closet.id(forCode:))
        #expect(look.ids == expectedIDs, "the repeated code was drawn twice, or one was dropped")
        #expect(look.isComplete)
        #expect(look.title == Wording.title)
        #expect(look.message == Wording.message)
    }

    @Test("An answer missing its properties reads as an empty, incomplete look")
    func missingPropertiesReadAsEmpty() throws {
        let testSubject = OutfitGenerator.self
        let closet = try Closet.make()

        let content = GeneratedContent(properties: [
            OutfitGenerator.Key.title: Wording.paddedTitle,
        ])

        let look = testSubject.look(from: content, catalogue: closet.catalogue)

        #expect(look.ids.isEmpty)
        #expect(!look.isComplete)
        #expect(look.title == Wording.title)
        #expect(look.message.isEmpty)
    }

    @Test("A look's title and message are trimmed of the whitespace around them")
    func textIsTrimmed() throws {
        let testSubject = OutfitGenerator.self
        let closet = try Closet.make()

        let content = GeneratedContent(properties: [
            OutfitGenerator.Key.title: "\n \(Wording.title) ",
            OutfitGenerator.Key.message: "  \(Wording.message)  \n",
        ])

        let look = testSubject.look(from: content, catalogue: closet.catalogue)

        #expect(look.title == Wording.title)
        #expect(look.message == Wording.message)
    }

    // MARK: What an unreachable model says

    @Test("Each reason carries the title, the sentence and the retry it promises", arguments: Self.unavailabilities)
    func reasonSaysWhatIsWrong(reading: UnavailabilityReading) {
        let testSubject = reading.unavailability

        #expect(testSubject.title == reading.title)
        #expect(testSubject.message == reading.message)
        #expect(testSubject.isRetryable == reading.isRetryable)
    }

    /// The reason the closure carries is what the wearer reads, so a failure is
    /// never a title with nothing under it.
    @Test("A failed request keeps the framework's own wording")
    func failureCarriesItsReason() {
        let testSubject = ModelUnavailability.failed(Wording.failureReason)

        #expect(testSubject.message == Wording.failureReason)
    }

    @Test("The four reasons stay distinguishable")
    func reasonsReadDifferently() {
        let testSubject = Self.unavailabilities.map(\.unavailability)

        #expect(Set(testSubject.map(\.title)).count == testSubject.count, "two reasons share a title")
        #expect(Set(testSubject.map(\.message)).count == testSubject.count, "two reasons share a message")
    }

    /// The framework's errors arrive as framework errors; the wearer never sees
    /// one. Whatever the case, it has to come out as a sentence and, because
    /// the model may be reachable a moment later, with a retry attached.
    @Test("Each framework error becomes the reason the wearer is shown", arguments: Self.failures)
    func eachFrameworkErrorMapsToItsReason(reading: FailureReading) {
        let testSubject = ModelUnavailability(reading.error())

        #expect(testSubject == reading.expected)
        #expect(testSubject.isRetryable, "a failed request did not offer Try again")
    }

    // MARK: The schema the answer must fit

    /// The schema is not advice the model may ignore: it is built per request
    /// from the codes in this closet, so a code the wearer does not own is a
    /// token the sampler cannot emit. The encoding is what a session is handed,
    /// so it is what these assertions read.
    @Test("The schema offers every code in the closet and nothing else")
    func schemaOffersOnlyTheCloset() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue

        let encoded = String(decoding: try JSONEncoder().encode(testSubject.schema()), as: UTF8.self)

        for code in testSubject.codes {
            #expect(encoded.contains("\"\(code)\""), "the schema left out \(code)")
        }
        #expect(!encoded.contains(Wording.inventedCode), "the schema offered a code the closet does not hold")
    }

    /// One number, two effects: the instructions quote the cap and the schema
    /// enforces it, so a bare `schema()` has to mean the same cap a wearer on
    /// "Semplice" gets, and the other scope has to produce a different bound.
    @Test("The bare call caps the answer at the Semplice limit")
    func bareSchemaUsesTheSimpleCap() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let bare = try encoder.encode(testSubject.schema())
        let simple = try encoder.encode(
            testSubject.schema(maximumElements: UserSettings.LookScope.simpleMaximumElements)
        )
        let complete = try encoder.encode(
            testSubject.schema(maximumElements: UserSettings.LookScope.completeMaximumElements)
        )

        #expect(bare == simple, "a bare call no longer means the Semplice cap")
        #expect(bare != complete, "the two caps produced the same schema")
    }
}

// MARK: - The garments the generator sees

/// What the generator is handed instead of a SwiftData model, and how the
/// catalogue gives it back.
///
/// The store is real and in memory — a `PersistentIdentifier` only comes from
/// one — and nothing here opens a session or fetches a forecast.
@Suite("Garment snapshots and catalogue codes")
struct GarmentCatalogueTests {

    /// A garment with every field recorded, so one the snapshot failed to carry
    /// shows up as a mismatch instead of as `nil` on both sides.
    private enum Recorded {
        static let name = "Wool Overcoat"
        static let category = ClothingCategory.outerwear
        static let warmth = Warmth.heavy
        static let season = Season.winter
        static let bodyArea = BodyArea.wholeBody
        static let role = GarmentRole.layer
        static let colours = "Charcoal, Camel"
        /// A real wear, far enough back that the count is not zero.
        static let wornDaysAgo = 5
    }

    /// A garment saved before the classifier could read anything off the
    /// photograph: the season and the covered area were never recorded, so the
    /// stylist judges the garment from its category and name. The role is not
    /// part of that gap — the category decides it.
    private enum Unrecorded {
        static let name = "Plain T-shirt"
        static let category = ClothingCategory.tops
        static let warmth = Warmth.light
    }

    /// The listing as the model reads it: a header, then one row per described
    /// garment. The column order is pinned because it is the only thing that
    /// tells the model which value means what.
    private enum Listing {
        static let header = "code | category | name | colours | warmth | season | covers | role | last worn"
        static let column = " | "
        static let unrecorded = "unrecorded"
        static let never = "never"

        static func daysAgo(_ days: Int) -> String { "\(days) days ago" }

        /// The rows under the header, so an assertion never counts the header
        /// as a garment.
        static func rows(of catalogue: OutfitGenerator.Catalogue) -> [String] {
            Array(catalogue.listing.split(separator: "\n").dropFirst().map(String.init))
        }
    }

    /// A real store, held for as long as the ids read out of it.
    private func makeStore() throws -> (container: ModelContainer, context: ModelContext) {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return (container, ModelContext(container))
    }

    // MARK: The snapshot

    @MainActor
    @Test("A snapshot carries off every field of the garment it was taken from")
    func snapshotCarriesEveryField() throws {
        let testSubject = GarmentSnapshot.self
        let store = try makeStore()
        let lastWorn = try #require(
            Calendar.current.date(byAdding: .day, value: -Recorded.wornDaysAgo, to: .now),
            "the calendar refused a date in the past"
        )
        let item = ClothingItem(
            name: Recorded.name,
            category: Recorded.category,
            warmth: Recorded.warmth,
            season: Recorded.season,
            bodyArea: Recorded.bodyArea,
            role: Recorded.role,
            colours: Recorded.colours,
            lastWornDate: lastWorn
        )
        store.context.insert(item)

        let snapshot = testSubject.init(item)

        #expect(snapshot.id == item.persistentModelID, "the snapshot pointed at a different row")
        #expect(snapshot.name == Recorded.name)
        #expect(snapshot.category == Recorded.category)
        #expect(snapshot.warmth == Recorded.warmth)
        #expect(snapshot.season == Recorded.season)
        #expect(snapshot.bodyArea == Recorded.bodyArea)
        #expect(snapshot.role == Recorded.role)
        #expect(snapshot.colours == Recorded.colours)
        #expect(
            snapshot.daysSinceWorn == Recorded.wornDaysAgo,
            "the wear did not come across as a whole number of days"
        )
    }

    @MainActor
    @Test("An unrecorded garment snapshots its readings as unset and its category's role")
    func unrecordedGarmentSnapshotsAsUnset() throws {
        let testSubject = GarmentSnapshot.self
        let store = try makeStore()
        let item = ClothingItem(
            name: Unrecorded.name,
            category: Unrecorded.category,
            warmth: Unrecorded.warmth
        )
        store.context.insert(item)

        let snapshot = testSubject.init(item)

        #expect(snapshot.name == Unrecorded.name)
        #expect(snapshot.category == Unrecorded.category)
        #expect(snapshot.warmth == Unrecorded.warmth)
        #expect(snapshot.season == nil, "an unset season came across as a reading")
        #expect(snapshot.bodyArea == nil, "an unset body area came across as a reading")
        #expect(
            snapshot.role == Unrecorded.category.role,
            "an untouched role did not come across as the one its category implies"
        )
        #expect(snapshot.colours.isEmpty)
        #expect(snapshot.daysSinceWorn == nil, "a garment never worn reported a day count")
    }

    // MARK: The listing

    /// Unrecorded is a fact the model is told, not a gap it fills with a
    /// default: it reads "unrecorded" as "judge this garment from its category
    /// and name". The role is not unrecorded — the category decides it — so the
    /// model reads the part the garment plays even when nobody has described it.
    @MainActor
    @Test("A garment nobody described is listed as unrecorded, with the role its category implies")
    func unrecordedGarmentIsListedAsUnrecorded() throws {
        let testSubject = OutfitGenerator.Catalogue.self
        let store = try makeStore()
        let item = ClothingItem(
            name: Unrecorded.name,
            category: Unrecorded.category,
            warmth: Unrecorded.warmth
        )
        store.context.insert(item)

        let catalogue = testSubject.init(
            [GarmentSnapshot(item)],
            limit: OutfitGenerator.catalogueLimit
        )

        let expected = [
            "g01",
            Unrecorded.category.label,
            Unrecorded.name,
            Listing.unrecorded,
            Unrecorded.warmth.label,
            Listing.unrecorded,
            Listing.unrecorded,
            Unrecorded.category.role.label,
            Listing.never,
        ].joined(separator: Listing.column)

        #expect(catalogue.listing.hasPrefix(Listing.header), "the header no longer leads the listing")
        #expect(Listing.rows(of: catalogue) == [expected])
    }

    /// The stylist favours what has not been worn, so how long ago it was has
    /// to be in the row — and a garment never worn must not read as worn now.
    @MainActor
    @Test("Last worn reads as a number of days, and as never for a garment not yet worn")
    func lastWornReadsAsDaysOrNever() throws {
        let testSubject = OutfitGenerator.Catalogue.self
        let store = try makeStore()
        let lastWorn = try #require(
            Calendar.current.date(byAdding: .day, value: -Recorded.wornDaysAgo, to: .now),
            "the calendar refused a date in the past"
        )
        let worn = ClothingItem(
            name: Recorded.name,
            category: Recorded.category,
            warmth: Recorded.warmth,
            lastWornDate: lastWorn
        )
        let unworn = ClothingItem(
            name: Unrecorded.name,
            category: Unrecorded.category,
            warmth: Unrecorded.warmth
        )
        store.context.insert(worn)
        store.context.insert(unworn)

        let catalogue = testSubject.init(
            [GarmentSnapshot(worn), GarmentSnapshot(unworn)],
            limit: OutfitGenerator.catalogueLimit
        )

        let rows = Listing.rows(of: catalogue)
        #expect(rows.count == 2, "the listing does not carry one row per garment")
        #expect(rows[0].hasSuffix(Listing.column + Listing.daysAgo(Recorded.wornDaysAgo)))
        #expect(rows[1].hasSuffix(Listing.column + Listing.never))
    }

    /// The cap is a context-window limit, not a styling one: beyond it a
    /// garment is not described and gets no code, so the sampler cannot emit
    /// it.
    @MainActor
    @Test("Past the cap a garment is neither described nor given a code")
    func pastTheCapAGarmentGetsNoCode() throws {
        let testSubject = OutfitGenerator.Catalogue.self
        let cap = 2
        let store = try makeStore()
        let snapshots = Closet.definitions.map { definition -> GarmentSnapshot in
            let item = ClothingItem(
                name: definition.name,
                category: definition.category,
                warmth: definition.warmth
            )
            store.context.insert(item)
            return GarmentSnapshot(item)
        }
        let undescribed = try #require(
            Closet.codes.dropFirst(cap).first,
            "the fixture is no longer as long as the cap it is measured against"
        )

        let catalogue = testSubject.init(snapshots, limit: cap)

        #expect(catalogue.describedCount == cap)
        #expect(catalogue.codes == Array(Closet.codes.prefix(cap)))
        #expect(Listing.rows(of: catalogue).count == cap)
        #expect(
            catalogue.garment(for: undescribed) == nil,
            "a garment past the cap was given a code the model could emit"
        )
    }

    // MARK: Reading a code back

    @Test("Each code resolves to the garment described under it")
    func knownCodeResolvesToItsGarment() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue
        var resolvedIDs: [PersistentIdentifier] = []

        for (index, code) in Closet.codes.enumerated() {
            let resolved = try #require(
                testSubject.garment(for: code),
                "a fixture code resolved to nothing"
            )
            #expect(resolved.name == Closet.names[index])
            resolvedIDs.append(resolved.id)
        }

        #expect(
            Set(resolvedIDs).count == Closet.codes.count,
            "two codes resolved to the same garment"
        )
    }

    @Test("A code the catalogue never assigned resolves to nothing")
    func unknownCodeResolvesToNothing() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue

        // `g00` matters: the codes start at `g01`, so an off-by-one would
        // otherwise alias the first garment.
        #expect(testSubject.garment(for: "g00") == nil)
        #expect(testSubject.garment(for: "g99") == nil)
        #expect(testSubject.garment(for: "") == nil)
    }

    @Test("Exclusion codes come back sorted, whatever order the ids arrived in")
    func exclusionCodesComeBackSorted() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue
        let onScreen = [Closet.codes[2], Closet.codes[0]]
        let ids = Set(onScreen.compactMap(closet.id(forCode:)))
        #expect(ids.count == onScreen.count, "a fixture id failed to resolve")

        #expect(testSubject.codes(for: ids) == onScreen.sorted())
        #expect(testSubject.codes(for: []).isEmpty, "nothing on screen produced a code")
    }

    @Test("An id outside the catalogue contributes no code")
    func idOutsideTheCatalogueContributesNoCode() throws {
        let closet = try Closet.make()
        let testSubject = closet.catalogue
        let code = Closet.codes[0]
        let inside = try #require(closet.id(forCode: code), "a fixture id failed to resolve")

        let resolved = testSubject.codes(for: [inside, closet.unlistedID()])

        #expect(
            resolved == [code],
            "an id the catalogue never described came back as a code"
        )
    }
}

// MARK: - Where these suites stop

// Three paths in `OutfitGenerator.swift` are deliberately not exercised here:
//
// - `ModelUnavailability.current` reads `SystemLanguageModel.default.availability`.
//   That answer belongs to the machine running the test, not to this code: on a
//   simulator it is one fixed value, so asserting it would pin the device
//   instead of the mapping.
// - The `LanguageModelSession` call inside `generate` needs a live on-device
//   model, and so do the two `catch` arms under it — a request only fails once
//   one was made. Everything around it is covered above: the empty-closet guard
//   runs before it, and `look(from:)` reads the answer after it.
// - The `@unknown default` arm of `ModelUnavailability(_:)` stands for a reason
//   the framework adds later. No value exists to hand it, which is what the arm
//   is for. Every case that does exist is mapped in `failures`.
//
// No test in this file touches the network: the forecast is always a value
// handed in.
