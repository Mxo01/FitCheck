import Foundation
import SwiftData
import Testing
@testable import FitCheck

// MARK: - Fixture

/// The fixed facts both suites below share: one instant, one forecast.
///
/// The date is pinned from components rather than from a timestamp, so it is
/// 14 October 2026 in whatever time zone the simulator runs in — a wall clock
/// is the one thing a date assertion must not depend on. October is chosen
/// because the two languages spell its name differently ("ottobre" against
/// "October"), which is what makes "the prompt follows the language" visible.
private enum Fixture {

    /// 14 October 2026, 08:12 local time.
    static func moment() throws -> Date {
        var components = DateComponents()
        components.year = 2_026
        components.month = 10
        components.day = 14
        components.hour = 8
        components.minute = 12
        components.second = 0

        let calendar = Calendar(identifier: .gregorian)
        return try #require(
            calendar.date(from: components),
            "the calendar refused the pinned date"
        )
    }

    /// A real reading, so the prompt states one rather than the "unknown" line.
    static let weather = WeatherSnapshot(
        temperature: 6,
        feelsLike: 5,
        high: 10,
        low: 3,
        precipitationChance: 0.2,
        windSpeed: 12,
        condition: "Overcast",
        symbolName: "cloud",
        locationName: "Milan",
        retrievedAt: Date(timeIntervalSince1970: 0)
    )

    /// The header the prompt writes above the moment. Pinned because it is the
    /// line the date assertions read the moment out of.
    static let momentHeader = "WHEN AND WHERE"
}

// MARK: - Reading the text back

/// Turns a rendered prompt or caption into the one fact an assertion is about.
///
/// The full sentence is deliberately never pinned: `Date.FormatStyle` owns the
/// word order and the punctuation, and a test that restated it would fail on a
/// formatting tweak that changed nothing the app promises. What is pinned is
/// the language's own spelling of the month, which is the locale's data.
private enum Probe {

    /// The line under the moment's header: "<date>, <place>".
    static func momentLine(of prompt: String) -> String? {
        let lines = prompt
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        guard let header = lines.firstIndex(of: Fixture.momentHeader),
              lines.indices.contains(header + 1)
        else { return nil }

        return lines[header + 1]
    }

    /// A month's name in a locale, as Foundation spells it there.
    ///
    /// Read through `DateFormatter` rather than `Date.FormatStyle` so the
    /// expectation comes from Foundation's locale data and not from the code
    /// under test: the promise is that the caption follows the locale, not
    /// that it calls one particular API. `style` is a `DateFormatter` pattern —
    /// "MMMM" for a full name, "MMM" for the abbreviation the caption uses.
    static func monthName(of date: Date, in locale: Locale, style: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = style
        return letters(of: formatter.string(from: date))
    }

    /// Letters only, lowercased: a trailing abbreviation period and a capital
    /// are formatting details, not the language being checked.
    static func letters(of text: String) -> String {
        text.filter(\.isLetter).lowercased()
    }

    /// The prompt as lines, kept with their empty ones so a line count is the
    /// prompt's own and not the split's.
    static func lines(of text: String) -> [String] {
        text.components(separatedBy: "\n")
    }

    /// The lines two prompts do not share, paired by position.
    ///
    /// Index-based rather than a whole-string comparison against a copy: what
    /// matters is that the language sentence is the *only* line that moves, and
    /// a copy of the prompt would have to be kept in step with every reworded
    /// paragraph to say the same thing. Only meaningful once the two prompts
    /// are known to have the same number of lines.
    static func differingLines(of first: String, from second: String) -> [(first: String, second: String)] {
        var differences: [(first: String, second: String)] = []
        for (firstLine, secondLine) in zip(lines(of: first), lines(of: second)) where firstLine != secondLine {
            differences.append((firstLine, secondLine))
        }
        return differences
    }
}

// MARK: - Dates

/// The two places a date reaches a person — the stylist's prompt and a saved
/// look's caption — and that both follow the language that was resolved, not
/// the device's own.
@Suite("Localized date formatting")
struct LocalizedDateFormattingTests {

    /// One language, and the one it must not be confused with.
    struct LanguageReading: Sendable, CustomStringConvertible {
        let label: String
        let code: String
        let otherCode: String

        var description: String { label }
    }

    /// Both catalog languages, so neither is asserted on its own and the two
    /// cannot quietly become the same text.
    private static let languages = [
        LanguageReading(label: "Italian", code: "it", otherCode: "en"),
        LanguageReading(label: "English", code: "en", otherCode: "it"),
    ]

    /// The closet is empty on purpose: the moment lives in the request, and no
    /// garment has to exist for the prompt to be rendered.
    private var emptyCloset: OutfitGenerator.Catalogue {
        OutfitGenerator.Catalogue([], limit: OutfitGenerator.catalogueLimit)
    }

    private func request(language: String, now: Date) -> OutfitGenerator.Request {
        OutfitGenerator.Request(
            garments: [],
            weather: Fixture.weather,
            occasion: nil,
            coldSensitivity: 50,
            preferredStyle: "Smart Casual",
            lookScope: .complete,
            language: language,
            now: now
        )
    }

    private func render(language: String, now: Date) -> String {
        StylistPrompt.render(request(language: language, now: now), catalogue: emptyCloset)
    }

    // MARK: The prompt

    @Test("The moment is written in the language the answer is asked in", arguments: Self.languages)
    func momentFollowsTheAnswerLanguage(reading: LanguageReading) throws {
        let testSubject = StylistPrompt.self
        let now = try Fixture.moment()

        let rendered = testSubject.render(request(language: reading.code, now: now), catalogue: emptyCloset)
        let moment = try #require(
            Probe.momentLine(of: rendered),
            "the prompt no longer says when and where"
        )

        let ownMonth = Probe.monthName(of: now, in: Locale(identifier: reading.code), style: "MMMM")
        let otherMonth = Probe.monthName(of: now, in: Locale(identifier: reading.otherCode), style: "MMMM")

        #expect(
            Probe.letters(of: moment).contains(ownMonth),
            "the moment is not written in \(reading.label): \(moment)"
        )
        #expect(
            !Probe.letters(of: moment).contains(otherMonth),
            "the moment carries the other language's month: \(moment)"
        )
    }

    @Test("The same instant reads differently in Italian and in English")
    func momentDiffersBetweenLanguages() throws {
        let now = try Fixture.moment()

        let italian = try #require(
            Probe.momentLine(of: render(language: "it", now: now)),
            "the Italian prompt no longer says when and where"
        )
        let english = try #require(
            Probe.momentLine(of: render(language: "en", now: now)),
            "the English prompt no longer says when and where"
        )

        #expect(italian != english, "the same instant was written identically in both languages")
    }

    // MARK: The saved look's caption

    /// Deleting a garment nullifies rather than cascades, so a look can be
    /// built here with no pieces at all: the caption reads its own date.
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    @Test("A saved look's caption dates itself in the language on screen")
    func captionFollowsTheInterfaceLanguage() throws {
        let context = try makeContext()
        let now = try Fixture.moment()
        let testSubject = Outfit(name: "Test Look", createdAt: now)
        context.insert(testSubject)

        let italian = Localization(code: "it", modelLanguage: "it")
        let english = Localization.english

        let italianLabel = testSubject.metaLabel(italian)
        let englishLabel = testSubject.metaLabel(english)

        let italianMonth = Probe.monthName(of: now, in: Locale(identifier: "it"), style: "MMM")
        let englishMonth = Probe.monthName(of: now, in: Locale(identifier: "en"), style: "MMM")

        #expect(
            Probe.letters(of: italianLabel).contains(italianMonth),
            "the Italian caption does not date itself in Italian: \(italianLabel)"
        )
        #expect(
            !Probe.letters(of: italianLabel).contains(englishMonth),
            "the Italian caption carries the English month: \(italianLabel)"
        )
        #expect(
            Probe.letters(of: englishLabel).contains(englishMonth),
            "the English caption does not date itself in English: \(englishLabel)"
        )
        #expect(italianLabel != englishLabel, "both languages produced the same caption")
    }
}

// MARK: - The language the model is asked for

/// The instructions carry the language, and a language Apple Intelligence
/// cannot speak falls back to English with the screen told about it.
///
/// Nothing here reaches the model: the language check is injected, which is
/// what `Localization.init(code:modelSupports:)` exists for.
@Suite("Localization prompt")
struct LocalizationPromptTests {

    /// One scope, one language, and the word the instructions have to use for
    /// it. Pinned because it is the sentence the model follows.
    struct InstructionReading: Sendable, CustomStringConvertible {
        let label: String
        let scope: UserSettings.LookScope
        let language: String
        let name: String
        let otherName: String

        var description: String { label }
    }

    private static let instructionReadings = [
        InstructionReading(
            label: "Completo, Italian",
            scope: .complete,
            language: "it",
            name: "Italian",
            otherName: "English"
        ),
        InstructionReading(
            label: "Completo, English",
            scope: .complete,
            language: "en",
            name: "English",
            otherName: "Italian"
        ),
        InstructionReading(
            label: "Semplice, Italian",
            scope: .simple,
            language: "it",
            name: "Italian",
            otherName: "English"
        ),
        InstructionReading(
            label: "Semplice, English",
            scope: .simple,
            language: "en",
            name: "English",
            otherName: "Italian"
        ),
    ]

    /// The copy the instructions carry whatever the language: the stylist's
    /// role and the cap the schema enforces. A spot check, not a full diff.
    private static let roleOpening = "You are the stylist for Fit Check"

    private static func capSentence(for scope: UserSettings.LookScope) -> String {
        "At most \(scope.maximumElements) garments"
    }

    // MARK: The sentence that names the language

    @Test("The instructions say which language the answer must be written in", arguments: Self.instructionReadings)
    func instructionsNameTheAnswerLanguage(reading: InstructionReading) {
        let testSubject = StylistPrompt.self

        let instructions = testSubject.instructions(for: reading.scope, language: reading.language)

        #expect(
            instructions.contains("Write the title and the message in \(reading.name)"),
            "\(reading.label): the answer's language is not named"
        )
        #expect(
            !instructions.contains("Write the title and the message in \(reading.otherName)"),
            "\(reading.label): the instructions ask for the other language"
        )
    }

    /// The instructions stay English; only the sentence naming the answer's
    /// language changes with it. A translated prompt per request would be a
    /// second thing to keep true, and this is what pins that it isn't one.
    @Test("The two languages produce the same instructions apart from that one sentence")
    func onlyTheLanguageSentenceDiffers() throws {
        let testSubject = StylistPrompt.self
        let scope = UserSettings.LookScope.complete

        let italianText = testSubject.instructions(for: scope, language: "it")
        let englishText = testSubject.instructions(for: scope, language: "en")

        #expect(italianText.contains(Self.roleOpening), "the Italian instructions lost the stylist's role")
        #expect(englishText.contains(Self.roleOpening), "the English instructions lost the stylist's role")
        #expect(
            italianText.contains(Self.capSentence(for: scope)),
            "the Italian instructions lost the scope's cap"
        )
        #expect(
            englishText.contains(Self.capSentence(for: scope)),
            "the English instructions lost the scope's cap"
        )

        let italian = Probe.lines(of: italianText)
        let english = Probe.lines(of: englishText)
        try #require(
            italian.count == english.count,
            "the two languages no longer write the same number of lines"
        )

        let differences = Probe.differingLines(of: italianText, from: englishText)
        #expect(
            differences.count == 1,
            "\(differences.count) lines differ between the languages, not just the one naming it"
        )

        let difference = try #require(differences.first, "the two languages produced identical instructions")
        #expect(difference.first.contains("in Italian"), "the differing line does not name Italian")
        #expect(difference.second.contains("in English"), "the differing line does not name English")
    }

    // MARK: A language outside the table

    /// A code the prompt's own table does not carry, and the English name the
    /// sentence above has to end up with.
    ///
    /// The table holds the two catalog languages because they are the ones the
    /// app ships. A code it has never seen is not a look to be dropped: the
    /// name is asked of `Locale`, and a code no language carries comes back as
    /// itself rather than as a guess.
    struct UnlistedLanguageReading: Sendable, CustomStringConvertible {
        let label: String
        let code: String
        let name: String

        var description: String { label }
    }

    private static let unlistedLanguages = [
        UnlistedLanguageReading(label: "French, a language with no catalog", code: "fr", name: "French"),
        UnlistedLanguageReading(label: "A code no language carries", code: "zz", name: "zz"),
    ]

    @Test("A language the table does not carry is named by the system", arguments: Self.unlistedLanguages)
    func unlistedLanguageIsNamedByTheSystem(reading: UnlistedLanguageReading) {
        let testSubject = StylistPrompt.self

        #expect(
            testSubject.languageName(for: reading.code) == reading.name,
            "\(reading.label): \(reading.code) was named \(testSubject.languageName(for: reading.code))"
        )

        let instructions = testSubject.instructions(for: .complete, language: reading.code)
        #expect(
            instructions.contains("Write the title and the message in \(reading.name)"),
            "\(reading.label): the answer's language is not named"
        )
    }

    // MARK: The fallback

    /// One interface language, the answer the model gives about it, and what
    /// the app must then believe.
    struct FallbackReading: Sendable, CustomStringConvertible {
        let label: String
        let code: String
        let modelSupports: Bool
        let expectedLanguage: String
        let expectedSpeaksAnother: Bool

        var description: String { label }
    }

    private static let fallbacks = [
        FallbackReading(
            label: "Italian screen, model without Italian",
            code: "it",
            modelSupports: false,
            expectedLanguage: LanguageResolution.fallback,
            expectedSpeaksAnother: true
        ),
        FallbackReading(
            label: "Italian screen, model with Italian",
            code: "it",
            modelSupports: true,
            expectedLanguage: "it",
            expectedSpeaksAnother: false
        ),
        FallbackReading(
            label: "English screen, model with English",
            code: "en",
            modelSupports: true,
            expectedLanguage: "en",
            expectedSpeaksAnother: false
        ),
    ]

    @Test(
        "A language the model cannot speak falls back to English and the screen is told",
        arguments: Self.fallbacks
    )
    func unsupportedModelLanguageFallsBackHonestly(reading: FallbackReading) {
        var asked: [String] = []

        let testSubject = Localization(code: reading.code) { language in
            asked.append(language)
            return reading.modelSupports
        }

        // The interface keeps the language the wearer picked, whatever the
        // model can answer in: English on screen would be the bug.
        #expect(testSubject.code == reading.code, "\(reading.label): the interface language moved")
        #expect(
            testSubject.modelLanguage == reading.expectedLanguage,
            "\(reading.label): the answer was asked in \(testSubject.modelLanguage)"
        )
        #expect(
            testSubject.modelSpeaksAnotherLanguage == reading.expectedSpeaksAnother,
            "\(reading.label): the screen is not told the answer is in another language"
        )
        #expect(asked == [reading.code], "\(reading.label): the model was asked about \(asked) instead")
    }
}

// MARK: - The garment classifier's prompts

/// What the classifier tells the model: the language a garment comes back in,
/// and the evidence it judges the garment from.
///
/// Both builders are pure and internal precisely so this file can check them.
/// Behind `classify` they would need a photograph and a device carrying the
/// model, and neither CI nor the Simulator has one — so the line that decides
/// what language a garment is named in could never be verified. The sentence
/// itself stays private and is read here through the instructions it writes.
@Suite("Classifier prompt")
struct ClassifierPromptTests {

    /// One language, the name the sentence must use for it, and the one it must
    /// not. Pinned because it is the sentence the model follows.
    struct LanguageReading: Sendable, CustomStringConvertible {
        let label: String
        let code: String
        let name: String
        let otherName: String

        var description: String { label }
    }

    private static let languages = [
        LanguageReading(label: "Italian", code: "it", name: "Italian", otherName: "English"),
        LanguageReading(label: "English", code: "en", name: "English", otherName: "Italian"),
    ]

    /// The opening of the sentence, written once so both languages are asked
    /// the same question and neither restates it.
    private static let languageSentence = "Write the name and the colour names in"

    @Test("The classifier asks for the garment's name in the language on screen", arguments: Self.languages)
    func instructionsNameTheGarmentLanguage(reading: LanguageReading) {
        let testSubject = GarmentClassifier.self

        let instructions = testSubject.instructions(language: reading.code)

        #expect(
            instructions.contains("\(Self.languageSentence) \(reading.name)"),
            "\(reading.label): the garment's language is not named"
        )
        #expect(
            !instructions.contains("\(Self.languageSentence) \(reading.otherName)"),
            "\(reading.label): the classifier asks for the other language"
        )
    }

    /// One prompt, two languages: only the sentence naming the answer's language
    /// may move. Everything else the prompt says stays English whichever
    /// language the wearer reads, and an index-based diff is what shows that
    /// without keeping a copy of the whole prompt in the test.
    @Test("Between the two languages only the answer-language sentence moves")
    func onlyTheLanguageSentenceDiffers() throws {
        let testSubject = GarmentClassifier.self

        let italian = testSubject.instructions(language: "it")
        let english = testSubject.instructions(language: "en")

        try #require(
            Probe.lines(of: italian).count == Probe.lines(of: english).count,
            "the two languages no longer write the same number of lines"
        )

        let differences = Probe.differingLines(of: italian, from: english)
        #expect(
            differences.count == 1,
            "\(differences.count) lines differ between the languages, not just the one naming it"
        )

        let difference = try #require(differences.first, "the two languages produced identical instructions")
        #expect(difference.first.contains("in Italian"), "the differing line does not name Italian")
        #expect(difference.second.contains("in English"), "the differing line does not name English")
    }

    // MARK: The naming rubric

    /// One rule the prompt has to state, and the words that carry it.
    ///
    /// The rule is read as tokens rather than as a sentence: the paragraph may
    /// be reworded as long as it still says what a name is built from, and a
    /// rewording that keeps the rubric has to pass.
    struct NamingRuleReading: Sendable, CustomStringConvertible {
        let label: String
        let tokens: [String]

        var description: String { label }
    }

    /// The rubric a name has to follow: the parts it is built from, the cap on
    /// the detail, the word count the benchmark scores, and the two things the
    /// name may never carry.
    private static let namingRules = [
        NamingRuleReading(
            label: "the parts a name is built from",
            tokens: ["garment type", "colour", "material", "distinguishing detail"]
        ),
        NamingRuleReading(
            label: "at most one distinguishing detail",
            tokens: ["at most", "one distinguishing detail"]
        ),
        NamingRuleReading(
            label: "two or three words",
            tokens: ["two or three words"]
        ),
        NamingRuleReading(
            label: "no brand",
            tokens: ["no brand"]
        ),
        NamingRuleReading(
            label: "no punctuation",
            tokens: ["no punctuation"]
        ),
    ]

    /// A name is a rule the model has to apply to a garment it has never seen,
    /// so the rubric alone leaves it guessing what a name looks like. The
    /// examples are read as their own words, never as the sentence around them.
    @Test("The instructions state the naming rubric", arguments: Self.namingRules)
    func instructionsStateTheNamingRubric(reading: NamingRuleReading) {
        let testSubject = GarmentClassifier.self

        let instructions = testSubject.instructions(language: "en")

        for token in reading.tokens {
            #expect(
                instructions.localizedCaseInsensitiveContains(token),
                "\(reading.label): the instructions never say \"\(token)\""
            )
        }
    }

    // MARK: The examples a name is copied from

    /// One example the naming block carries, and the label its failure reads
    /// under.
    struct NameExampleReading: Sendable, CustomStringConvertible {
        let label: String
        let example: String

        var description: String { label }
    }

    /// The four names that turn the rubric into something copyable: a material
    /// before the type, a colour before the type, and a three-word name that
    /// spends its one detail on the hardware.
    private static let nameExamples = [
        NameExampleReading(label: "a material before the type", example: "denim jacket"),
        NameExampleReading(label: "a material before the type, and no other garment", example: "silk scarf"),
        NameExampleReading(label: "a colour before the type", example: "black sunglasses"),
        NameExampleReading(label: "three words, one of them a detail", example: "gold hoop earrings"),
    ]

    /// The heading the naming block opens with. Its examples are read from that
    /// block alone: "silk scarf" also names a boundary in the vocabulary, so a
    /// search over the whole prompt would pass with no example in the naming
    /// block at all.
    private static let namingTitle = "NAMING"

    private static func namingBlock(in instructions: String) -> String? {
        instructions
            .components(separatedBy: "\n\n")
            .first { $0.uppercased().hasPrefix(namingTitle) }
    }

    @Test("The naming block carries its examples as words", arguments: Self.nameExamples)
    func instructionsCarryTheNamingExamples(reading: NameExampleReading) throws {
        let testSubject = GarmentClassifier.self

        let block = try #require(
            Self.namingBlock(in: testSubject.instructions(language: "en")),
            "the instructions no longer carry a \(Self.namingTitle) block"
        )

        #expect(
            block.localizedCaseInsensitiveContains(reading.example),
            "\(reading.label): the naming block never shows \"\(reading.example)\""
        )
    }

    // MARK: The vocabulary

    /// One enum whose values the guides pin, and the block its entries live in.
    ///
    /// Every value is read from `allCases` rather than listed here: a new
    /// category has to arrive defined, and a list copied into the test would
    /// wave it through.
    struct VocabularyReading: Sendable, CustomStringConvertible {
        let label: String
        let title: String
        let rawValues: [String]

        var description: String { label }
    }

    private static let vocabularies = [
        VocabularyReading(
            label: "categories",
            title: "category",
            rawValues: ClothingCategory.allCases.map(\.rawValue)
        ),
        VocabularyReading(
            label: "warmth levels",
            title: "warmth",
            rawValues: Warmth.allCases.map(\.rawValue)
        ),
        VocabularyReading(
            label: "seasons",
            title: "season",
            rawValues: Season.allCases.map(\.rawValue)
        ),
        VocabularyReading(
            label: "body areas",
            title: "bodyArea",
            rawValues: BodyArea.allCases.map(\.rawValue)
        ),
    ]

    /// The bullet an entry starts with, and the separator between a raw value
    /// and its meaning. The model copies the value, so both are pinned.
    private static let entryPrefix = "• "
    private static let definitionSeparator = ": "

    /// A value the model can emit but cannot read a meaning into is a guess the
    /// review screen has to undo, so every pinned value carries its definition.
    @Test("Every value the guides pin is defined in the vocabulary", arguments: Self.vocabularies)
    func vocabularyDefinesEveryValue(reading: VocabularyReading) throws {
        let testSubject = GarmentClassifier.self
        let lines = Probe.lines(of: testSubject.vocabulary)

        try #require(lines.contains(reading.title), "\(reading.label): the block has no title")

        for rawValue in reading.rawValues {
            let opening = "\(Self.entryPrefix)\(rawValue)\(Self.definitionSeparator)"
            let entry = try #require(
                lines.first(where: { $0.hasPrefix(opening) }),
                "\(reading.label): \(rawValue) has no entry in the vocabulary"
            )
            let definition = String(entry.dropFirst(opening.count))
            #expect(!definition.isEmpty, "\(reading.label): \(rawValue) has no definition")
        }
    }

    /// The other direction: an entry for a value no guide can emit would
    /// invite an answer the app cannot store. Counting is enough — every
    /// pinned value is already proven to have one above.
    ///
    /// The role is absent from the count because it is absent from the guides:
    /// it follows from the category, so there is no role for the model to
    /// answer with.
    @Test("The vocabulary defines exactly the pinned values and nothing else")
    func vocabularyDefinesNothingElse() {
        let testSubject = GarmentClassifier.self
        let entries = Probe.lines(of: testSubject.vocabulary).filter { $0.hasPrefix(Self.entryPrefix) }

        let pinned = ClothingCategory.allCases.count
            + Warmth.allCases.count
            + Season.allCases.count
            + BodyArea.allCases.count
        #expect(
            entries.count == pinned,
            "the vocabulary has \(entries.count) entries for \(pinned) pinned values"
        )
    }

    /// Two prompts asked for the same answer: the instructions never asked the
    /// model for a role, only for the values its schema pins. A role block or a
    /// sentence about one would be an answer the review screen has to undo,
    /// because the category already decides it.
    @Test("The role is not asked for, in the vocabulary or the instructions")
    func theRoleIsNotAskedFor() {
        let testSubject = GarmentClassifier.self
        let instructions = testSubject.instructions(language: "en")
        let lines = Probe.lines(of: testSubject.vocabulary)

        #expect(
            !lines.contains("role"),
            "the vocabulary carries a role block again"
        )
        for role in GarmentRole.allCases {
            let entry = "\(Self.entryPrefix)\(role.rawValue)\(Self.definitionSeparator)"
            #expect(
                !lines.contains { $0.hasPrefix(entry) },
                "the vocabulary defines the role \(role.rawValue), which the category decides"
            )
        }

        #expect(
            !instructions.localizedCaseInsensitiveContains("role"),
            "the instructions ask the model for a role again"
        )
    }

    // MARK: The boundaries between two fitting answers

    /// One value whose meaning the prompt has to pin, the vocabulary block it
    /// lives in, and the evidence the model has to read it from.
    ///
    /// The block is carried so a definition cannot be found in the wrong
    /// section: "Winter" and a body area's own prose are not interchangeable,
    /// and a search over the whole vocabulary would accept the wrong one.
    struct BoundaryReading: Sendable, CustomStringConvertible {
        let label: String
        let block: String
        let rawValue: String
        let evidence: [String]

        var description: String { label }
    }

    /// The block titles the vocabulary writes, as the boundaries name them.
    private enum VocabularyBlock {
        static let category = "category"
        static let warmth = "warmth"
        static let season = "season"
        static let bodyArea = "bodyArea"
    }

    /// Where two answers both fit, these are the boundaries: the examples the
    /// model has to judge against, each read from the file rather than from the
    /// brief so a reworded definition is the only thing that can break them.
    private static let boundaries = [
        BoundaryReading(
            label: "a silk scarf stays Scarves",
            block: VocabularyBlock.category,
            rawValue: ClothingCategory.scarves.rawValue,
            evidence: ["silk", "never becomes Outerwear"]
        ),
        BoundaryReading(
            label: "an unlined denim, leather or field jacket is Mid layer",
            block: VocabularyBlock.warmth,
            rawValue: Warmth.midLayer.rawValue,
            evidence: ["unlined denim, leather or field jacket", "never Warm"]
        ),
        BoundaryReading(
            label: "a blazer, a silk scarf and a belt are Light",
            block: VocabularyBlock.warmth,
            rawValue: Warmth.light.rawValue,
            evidence: ["silk scarf", "belt", "blazer"]
        ),
        BoundaryReading(
            label: "a knit jumper, a wool scarf and wool socks are Warm",
            block: VocabularyBlock.warmth,
            rawValue: Warmth.warm.rawValue,
            evidence: ["knit jumper", "wool scarf", "wool socks"]
        ),
        BoundaryReading(
            label: "an unlined jacket and thick knit or wool socks are Autumn",
            block: VocabularyBlock.season,
            rawValue: Season.autumn.rawValue,
            evidence: ["unlined denim, leather or field jacket", "thick knit or wool sock"]
        ),
        BoundaryReading(
            label: "a parka, a blanket scarf and boots are Winter",
            block: VocabularyBlock.season,
            rawValue: Season.winter.rawValue,
            evidence: ["parka", "blanket scarf", "boots"]
        ),
        BoundaryReading(
            label: "jeans, trousers, belts, sneakers and thin socks are Year-round",
            block: VocabularyBlock.season,
            rawValue: Season.yearRound.rawValue,
            evidence: ["jeans", "trousers", "belts", "sneakers", "thin socks"]
        ),
        BoundaryReading(
            label: "sunglasses and a cap are Summer",
            block: VocabularyBlock.season,
            rawValue: Season.summer.rawValue,
            evidence: ["sunglasses", "cap"]
        ),
        BoundaryReading(
            label: "a scarf and a necklace are Neck",
            block: VocabularyBlock.bodyArea,
            rawValue: BodyArea.neck.rawValue,
            evidence: ["scarf", "necklace"]
        ),
        BoundaryReading(
            label: "a ring and a bracelet are Hands",
            block: VocabularyBlock.bodyArea,
            rawValue: BodyArea.hands.rawValue,
            evidence: ["ring", "bracelet"]
        ),
        BoundaryReading(
            label: "earrings are Head",
            block: VocabularyBlock.bodyArea,
            rawValue: BodyArea.head.rawValue,
            evidence: ["earrings"]
        ),
        BoundaryReading(
            label: "Whole body is only a one-piece covering the torso and the legs",
            block: VocabularyBlock.bodyArea,
            rawValue: BodyArea.wholeBody.rawValue,
            evidence: ["one-piece", "torso", "legs"]
        ),
    ]

    /// The definition of one value, read out of the named block or nowhere at
    /// all: a value defined in a neighbouring block is not the entry the model
    /// reads under this guide.
    private static func definition(of boundary: BoundaryReading, in vocabulary: String) -> String? {
        guard let block = vocabulary
            .components(separatedBy: "\n\n")
            .first(where: { $0.hasPrefix("\(boundary.block)\n") })
        else { return nil }

        let opening = "\(entryPrefix)\(boundary.rawValue)\(definitionSeparator)"
        guard let entry = Probe.lines(of: block).first(where: { $0.hasPrefix(opening) })
        else { return nil }

        return String(entry.dropFirst(opening.count))
    }

    /// A value is defined, and the definition says the one thing that separates
    /// it from the answer next door — a silk scarf from Outerwear, an unlined
    /// jacket from Warm, metal jewellery from Summer. Without the example the
    /// model has a raw value and no rule.
    @Test("The vocabulary names the evidence that separates a boundary", arguments: Self.boundaries)
    func vocabularyCarriesTheBoundaries(boundary: BoundaryReading) throws {
        let testSubject = GarmentClassifier.self

        let definition = try #require(
            Self.definition(of: boundary, in: testSubject.vocabulary),
            "\(boundary.label): \(boundary.rawValue) has no entry in the \(boundary.block) block"
        )

        for evidence in boundary.evidence {
            #expect(
                definition.contains(evidence),
                "\(boundary.label): the \(boundary.rawValue) entry never says \"\(evidence)\", it says \(definition)"
            )
        }
    }

    /// The vocabulary has to reach the instructions the session is actually
    /// created from, not merely exist on the side: these are the boundaries the
    /// model is told, in the text `classify` hands to `LanguageModelSession`.
    @Test("The instructions carry the boundaries the vocabulary states", arguments: Self.boundaries)
    func instructionsCarryTheBoundaries(boundary: BoundaryReading) {
        let testSubject = GarmentClassifier.self
        let instructions = testSubject.instructions(language: "en")

        for evidence in boundary.evidence {
            #expect(
                instructions.contains(evidence),
                "\(boundary.label): the instructions never say \"\(evidence)\""
            )
        }
    }

    // MARK: The reviewed answer key

    /// The answer key as the benchmark reads it: the same file, the app's own
    /// enums, so a catalogue spelling the vocabulary no longer uses fails here
    /// rather than scoring a benchmark against a value nobody stores.
    ///
    /// A narrow view of `Mocks/closet.json`, like the benchmark's own — only the
    /// fields the reviewed seasons are asserted on.
    private struct AnswerKey: Decodable {
        let garments: [Garment]

        struct Garment: Decodable {
            let name: String
            let category: ClothingCategory
            let season: Season?
        }
    }

    /// One category, and the season the review settled on for every garment in
    /// it. `nameKeyword` narrows a category whose name is what is being read
    /// (the sunglasses are Glasses, but the key names them).
    struct AnswerKeyReading: Sendable, CustomStringConvertible {
        let label: String
        let category: ClothingCategory
        let nameKeyword: String?
        let season: Season
        let count: Int

        var description: String { label }
    }

    /// The reviewed key, as the issue settled it: jewellery is worn all year
    /// rather than in Summer, and so are belts; sunglasses stay Summer. The
    /// counts are pinned because a key that loses or gains a garment is a
    /// change to the benchmark, not a quiet pass.
    private static let reviewedSeasons = [
        AnswerKeyReading(
            label: "the four jewellery pieces are Year-round, not Summer",
            category: .jewellery,
            nameKeyword: nil,
            season: .yearRound,
            count: 4
        ),
        AnswerKeyReading(
            label: "the sunglasses are Summer",
            category: .glasses,
            nameKeyword: "sunglasses",
            season: .summer,
            count: 4
        ),
        AnswerKeyReading(
            label: "the belts are Year-round",
            category: .belts,
            nameKeyword: nil,
            season: .yearRound,
            count: 4
        ),
    ]

    /// Whether `Mocks/` reached the test host's bundle. The folder is
    /// local-only, so the reviewed-seasons test is skipped rather than failed
    /// on a tree that does not carry it.
    private static var answerKeyIsBundled: Bool {
        Bundle.main.url(
            forResource: "closet", withExtension: "json", subdirectory: "Mocks"
        ) != nil
    }

    /// Read through `Bundle.main` because the unit target is hosted by the app:
    /// `Mocks` is a folder reference in the app bundle, and the key is only ever
    /// there. A missing bundle is reported as a missing bundle rather than
    /// worked around.
    private static func answerKey() throws -> AnswerKey {
        let url = try #require(
            Bundle.main.url(forResource: "closet", withExtension: "json", subdirectory: "Mocks"),
            "Mocks/closet.json is not in the bundle the test host carries"
        )
        return try JSONDecoder().decode(AnswerKey.self, from: Data(contentsOf: url))
    }

    @Test(
        "The reviewed answer key seasons jewellery, belts and sunglasses as the issue settled",
        .enabled(if: Self.answerKeyIsBundled),
        arguments: Self.reviewedSeasons
    )
    func answerKeyCarriesTheReviewedSeasons(reading: AnswerKeyReading) throws {
        let garments = try Self.answerKey().garments.filter { garment in
            guard garment.category == reading.category else { return false }
            guard let keyword = reading.nameKeyword else { return true }
            return garment.name.localizedCaseInsensitiveContains(keyword)
        }

        #expect(
            garments.count == reading.count,
            "\(reading.label): the key carries \(garments.count) of the \(reading.count) reviewed \(reading.category.rawValue) garments"
        )

        for garment in garments {
            #expect(
                garment.season == reading.season,
                "\(reading.label): \(garment.name) is \(garment.season?.rawValue ?? "unseasoned")"
            )
        }
    }

    // MARK: The evidence

    /// One piece of evidence and the line the prompt has to render from it.
    struct EvidenceReading: Sendable, CustomStringConvertible {
        let label: String
        let evidence: GarmentEvidence
        let expectedLine: String

        var description: String { label }
    }

    /// The three lines the evidence block always writes, in order, and what a
    /// missing reading says in place of a dangling header.
    private enum Evidence {
        static let labelHeader = "Image classifier labels"
        static let colourHeader = "Dominant colours"
        static let shapeHeader = "Cut-out shape"

        static let noLabels = "Image classifier labels: none — the classifier recognised nothing."
        static let noColours = "Dominant colours: none could be sampled."
        static let noShape = "Cut-out shape: not measurable — judge the silhouette from the labels."
    }

    /// Labels arrive from Vision with the confidence attached: "coat 73%" says
    /// which reading to prefer without the prompt deciding anything.
    private static let labelReadings = [
        EvidenceReading(
            label: "one confident label",
            evidence: GarmentEvidence(
                labels: [LabelConfidence(identifier: "coat", confidence: 0.73)],
                colours: [],
                aspectRatio: nil
            ),
            expectedLine: "Image classifier labels, most confident first: coat 73%"
        ),
        EvidenceReading(
            label: "a confident reading beside a weak one",
            evidence: GarmentEvidence(
                labels: [
                    LabelConfidence(identifier: "coat", confidence: 0.73),
                    LabelConfidence(identifier: "wool", confidence: 0.041),
                ],
                colours: [],
                aspectRatio: nil
            ),
            expectedLine: "Image classifier labels, most confident first: coat 73%, wool 4%"
        ),
        EvidenceReading(
            label: "a confidence that rounds up",
            evidence: GarmentEvidence(
                labels: [LabelConfidence(identifier: "knitwear", confidence: 0.047)],
                colours: [],
                aspectRatio: nil
            ),
            expectedLine: "Image classifier labels, most confident first: knitwear 5%"
        ),
    ]

    @Test("A label is written with the confidence Vision gave it", arguments: Self.labelReadings)
    func labelsCarryTheirConfidence(reading: EvidenceReading) {
        let testSubject = GarmentClassifier.self

        let lines = Probe.lines(of: testSubject.prompt(for: reading.evidence))
        let labels = lines.first(where: { $0.hasPrefix(Evidence.labelHeader) }) ?? "nothing"

        #expect(lines.contains(reading.expectedLine), "\(reading.label): the labels read \(labels)")
    }

    /// A colour is a measurement with a share, because the share is what says
    /// whether it is the garment's own colour or a highlight.
    private static let colourReadings = [
        EvidenceReading(
            label: "one colour",
            evidence: GarmentEvidence(
                labels: [],
                colours: [ColourShare(hex: "#3A4A78", share: 0.61)],
                aspectRatio: nil
            ),
            expectedLine: "Dominant colours, most of the garment first: #3A4A78 61% of the visible area"
        ),
        EvidenceReading(
            label: "a garment colour beside a highlight",
            evidence: GarmentEvidence(
                labels: [],
                colours: [
                    ColourShare(hex: "#3A4A78", share: 0.61),
                    ColourShare(hex: "#F4F1EA", share: 0.03),
                ],
                aspectRatio: nil
            ),
            expectedLine: """
            Dominant colours, most of the garment first: #3A4A78 61% of the visible area, \
            #F4F1EA 3% of the visible area
            """
        ),
    ]

    @Test("A dominant colour is written with its share of the garment", arguments: Self.colourReadings)
    func coloursCarryTheirShare(reading: EvidenceReading) {
        let testSubject = GarmentClassifier.self

        let lines = Probe.lines(of: testSubject.prompt(for: reading.evidence))
        let colours = lines.first(where: { $0.hasPrefix(Evidence.colourHeader) }) ?? "nothing"

        #expect(lines.contains(reading.expectedLine), "\(reading.label): the colours read \(colours)")
    }

    /// A capture's proportions, and the words the model has to judge them from:
    /// a bare ratio leaves it guessing whether it is looking at a tall garment
    /// or a wide one.
    struct ShapeReading: Sendable, CustomStringConvertible {
        let label: String
        let aspectRatio: Double?
        let expectedLine: String

        var description: String { label }
    }

    private static let shapeReadings = [
        ShapeReading(
            label: "taller than wide",
            aspectRatio: 0.52,
            expectedLine: "Cut-out shape: 0.52 width ÷ height, so taller than wide."
        ),
        ShapeReading(
            label: "wider than tall",
            aspectRatio: 1.8,
            expectedLine: "Cut-out shape: 1.80 width ÷ height, so wider than tall."
        ),
        ShapeReading(
            label: "square",
            aspectRatio: 1,
            expectedLine: "Cut-out shape: 1.00 width ÷ height, so about square."
        ),
        ShapeReading(
            label: "not measurable",
            aspectRatio: nil,
            expectedLine: Evidence.noShape
        ),
    ]

    @Test("The cut-out's proportions are said in words", arguments: Self.shapeReadings)
    func shapeIsSaidInWords(reading: ShapeReading) {
        let testSubject = GarmentClassifier.self
        let evidence = GarmentEvidence(labels: [], colours: [], aspectRatio: reading.aspectRatio)

        let lines = Probe.lines(of: testSubject.prompt(for: evidence))
        let shape = lines.first(where: { $0.hasPrefix(Evidence.shapeHeader) }) ?? "nothing"

        #expect(lines.contains(reading.expectedLine), "\(reading.label): the shape reads \(shape)")
    }

    /// The edge of this prompt: a classifier that recognised nothing, a
    /// segmenter that sampled nothing and a cut-out that could not be read.
    /// Each says so, rather than leaving the model a header with nothing under
    /// it.
    @Test("An empty capture says what is missing instead of leaving a header bare")
    func emptyEvidenceNamesWhatIsMissing() {
        let testSubject = GarmentClassifier.self
        let evidence = GarmentEvidence(labels: [], colours: [], aspectRatio: nil)

        let lines = Probe.lines(of: testSubject.prompt(for: evidence))

        #expect(
            lines == [Evidence.noLabels, Evidence.noColours, Evidence.noShape],
            "an empty capture rendered \(lines)"
        )
    }
}

// MARK: - Where these suites stop

// The classifier's answer reader — `candidate(from:cutout:original:)` — is not
// reachable from here: it takes a `GarmentDescription` straight from the model
// and the two images the capture produced, so it needs a live session on a
// device carrying the model. Reading an answer is not prompt work either, and
// it belongs to whichever shard owns that half of `GarmentClassifier`.
//
// Nothing in the prompting is left uncalled now: `instructions(language:)`,
// `vocabulary` and `prompt(for:)` are pure and internal, and the private
// `answerLanguage(_:)` is read through the instructions the suite above
// renders.
