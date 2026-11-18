import Foundation
import Testing
@testable import FitCheck

// MARK: - The garment every fixture is built on

/// One fully stated garment, used as the answer key and as the classifier's
/// answer whenever a fixture is about a single field.
///
/// The shown values are written out rather than derived, so a fixture states
/// what the screen and the file should read instead of repeating the production
/// normalisation.
enum Baseline {
    static let asset = "coat.png"
    static let name = "Wool Coat"
    /// The classifier's own wording for the same garment — deliberately longer
    /// than the key's, so a row that carried the key's name twice would not pass.
    static let predictedName = "Navy Wool Coat"
    static let unavailableNote = "Apple Intelligence is not available"

    static let category = "tops"
    static let warmth = "light"
    static let season = "all_season"
    static let bodyArea = "upper_body"
    static let role = "top"
    static let colours = "sand, rust"

    static let truth = BenchmarkTruth(
        category: category,
        warmth: warmth,
        season: season,
        bodyArea: bodyArea,
        role: role,
        colours: colours
    )

    static let prediction = BenchmarkPrediction(
        name: predictedName,
        category: category,
        warmth: warmth,
        season: season,
        bodyArea: bodyArea,
        role: role,
        colours: colours
    )

    /// One cell's value as the row should show it.
    static func shown(_ field: BenchmarkField) -> String {
        switch field {
        case .category: category
        case .warmth: warmth
        case .season: season
        case .bodyArea: bodyArea
        case .role: role
        case .colours: colours
        }
    }
}

private extension BenchmarkTruth {
    /// The same answer key with one field's raw value replaced.
    func replacing(_ field: BenchmarkField, with value: String) -> BenchmarkTruth {
        var changed = self
        switch field {
        case .category: changed.category = value
        case .warmth: changed.warmth = value
        case .season: changed.season = value
        case .bodyArea: changed.bodyArea = value
        case .role: changed.role = value
        case .colours: changed.colours = value
        }
        return changed
    }
}

private extension BenchmarkPrediction {
    /// The same answer with one field's raw value replaced.
    func replacing(_ field: BenchmarkField, with value: String) -> BenchmarkPrediction {
        var changed = self
        switch field {
        case .category: changed.category = value
        case .warmth: changed.warmth = value
        case .season: changed.season = value
        case .bodyArea: changed.bodyArea = value
        case .role: changed.role = value
        case .colours: changed.colours = value
        }
        return changed
    }

    /// The same answer with the model's own name replaced.
    func named(_ name: String) -> BenchmarkPrediction {
        var changed = self
        changed.name = name
        return changed
    }
}

// MARK: - Fixtures

/// One field of the baseline garment, the two answers given for it, and the
/// verdict and values the row should carry.
///
/// `truth` and `prediction` are the whole answers, because a run can lose a
/// side entirely; `truth: nil` is a catalogue that never stated anything.
struct FieldCase: Sendable, CustomStringConvertible {
    let name: String
    let field: BenchmarkField
    let truth: BenchmarkTruth?
    let prediction: BenchmarkPrediction?
    let expected: BenchmarkMatch
    let shownTruth: String
    let shownPrediction: String

    var description: String { name }
}

/// One field's raw text on one side, and what the cell should read.
enum FieldText {
    /// The baseline garment with one field replaced on the answer key's side.
    static func truth(_ field: BenchmarkField, _ text: String) -> BenchmarkTruth {
        Baseline.truth.replacing(field, with: text)
    }

    /// The baseline garment with one field replaced on the classifier's side.
    static func prediction(_ field: BenchmarkField, _ text: String) -> BenchmarkPrediction {
        Baseline.prediction.replacing(field, with: text)
    }
}

/// A garment with one side of the comparison missing altogether.
struct MissingSide: Sendable, CustomStringConvertible {
    let name: String
    let entry: BenchmarkEntry
    let countsAsUnavailable: Bool

    var description: String { name }
}

/// One classifier answer and the name its row should carry.
struct PredictedNameCase: Sendable, CustomStringConvertible {
    let name: String
    let prediction: BenchmarkPrediction?
    let expected: String

    var description: String { name }
}

/// One garment name and the words it should be read as.
struct NameTokenCase: Sendable, CustomStringConvertible {
    let name: String
    let text: String
    let tokens: [String]

    var description: String { name }
}

/// One pair of garment names and how many of the key's words the answer carried.
struct NameScoreCase: Sendable, CustomStringConvertible {
    let name: String
    let truthName: String
    let predictedName: String
    let matched: Int
    let expected: Int

    var description: String { name }
}

/// One predicted garment name and whether it has the shape the prompt asks for.
struct NameRubricCase: Sendable, CustomStringConvertible {
    let name: String
    let predictedName: String
    let conforms: Bool

    var description: String { name }
}

/// One colour list and the names it should be read as.
struct TokenCase: Sendable, CustomStringConvertible {
    let name: String
    let colours: String
    let tokens: [String]

    var description: String { name }
}

/// One colour family as the catalogue groups it: the canonical name the measure
/// scores, and the English and Italian words that have to resolve to it.
struct ColourFamily: Sendable, CustomStringConvertible {
    let family: String
    let english: [String]
    let italian: [String]

    var names: [String] { english + italian }

    var description: String { family }
}

/// One catalogue name and the family it has to resolve to.
struct ColourNameCase: Sendable, CustomStringConvertible {
    let name: String
    let family: String

    var description: String { "\(name) → \(family)" }
}

/// One colour name the table has to resolve through its lookup order rather than
/// by finding the whole name in it.
struct LookupCase: Sendable, CustomStringConvertible {
    let name: String
    let colour: String
    let family: String

    var description: String { name }
}

/// One pair of colour answers and how many of the expected families were
/// recalled.
struct RecallCase: Sendable, CustomStringConvertible {
    let name: String
    let truthColours: String
    let predictionColours: String
    let matched: Int
    let expected: Int

    var description: String { name }
}

/// One measure as the run's report should score it.
struct MeasureExpectation: Sendable, CustomStringConvertible {
    let measure: BenchmarkMeasure
    let correct: Int
    let total: Int

    var description: String { measure.rawValue }
}

/// One value written into a CSV field, and the field it should become.
struct QuotingCase: Sendable, CustomStringConvertible {
    let name: String
    let value: String
    let escaped: String

    var description: String { name }
}

/// One metadata source value, and what the block should write for it.
struct MetadataValueCase: Sendable, CustomStringConvertible {
    let name: String
    let raw: String?
    let expected: String

    var description: String { name }
}

/// The catalogue the benchmark scores colours against, in the file's own
/// spelling: each family once, with the English names the answer key uses and
/// the Italian ones the model may answer with.
enum ColourCatalogue {
    static let families: [ColourFamily] = [
        ColourFamily(
            family: "white",
            english: ["white", "off-white", "ivory", "cream", "pearl"],
            italian: ["bianco", "panna", "avorio"]
        ),
        ColourFamily(
            family: "black",
            english: ["black", "washed black", "charcoal"],
            italian: ["nero", "antracite"]
        ),
        ColourFamily(family: "grey", english: ["grey", "gray"], italian: ["grigio"]),
        ColourFamily(
            family: "brown",
            english: ["brown", "dark brown", "tan", "camel", "tortoise"],
            italian: ["marrone", "cammello", "cuoio"]
        ),
        ColourFamily(
            family: "beige",
            english: ["beige", "sand", "nude", "ecru"],
            italian: ["sabbia"]
        ),
        ColourFamily(
            family: "red",
            english: ["red", "burgundy", "wine", "maroon"],
            italian: ["rosso", "bordeaux", "vino"]
        ),
        ColourFamily(
            family: "orange",
            english: ["orange", "rust", "coral", "terracotta"],
            italian: ["arancione", "ruggine", "corallo"]
        ),
        ColourFamily(
            family: "yellow",
            english: ["yellow", "mustard", "lemon"],
            italian: ["giallo", "senape"]
        ),
        ColourFamily(
            family: "green",
            english: ["green", "olive", "khaki", "sage"],
            italian: ["verde", "oliva"]
        ),
        ColourFamily(
            family: "blue",
            english: ["blue", "navy", "indigo", "ice blue", "washed blue", "denim", "teal"],
            italian: ["blu", "azzurro", "indaco", "celeste"]
        ),
        ColourFamily(
            family: "purple",
            english: ["purple", "lilac", "violet", "lavender"],
            italian: ["viola", "lilla"]
        ),
        ColourFamily(family: "pink", english: ["pink", "rose", "fuchsia"], italian: ["rosa"]),
        ColourFamily(family: "gold", english: ["gold", "golden"], italian: ["oro", "dorato"]),
        ColourFamily(family: "silver", english: ["silver"], italian: ["argento", "metallico"]),
        ColourFamily(
            family: "multicolour",
            english: ["multicolour", "multicolor", "fair isle", "patterned"],
            italian: ["multicolore"]
        ),
    ]

    /// One case per name, so a failure names the exact word that resolved wrong.
    static let names: [ColourNameCase] = families.flatMap { family in
        family.names.map { ColourNameCase(name: $0, family: family.family) }
    }
}

/// The provenance block a fixture writes, and the two shapes the runner can
/// hand it: a stamped build and one whose stamps were missing.
enum MetadataFixture {
    static let commit = "d6c4039"
    static let buildTimestamp = "2026-11-18T09:12:44Z"
    static let iosVersion = "26.0"
    static let deviceModel = "iPhone 17 Pro"
    static let answerLanguage = "en"
    static let inputMode: BenchmarkInputMode = .singleImage

    /// The hardware identifier a device actually reports, which carries the
    /// comma the file has to quote.
    static let commaDeviceModel = "iPhone17,1"

    static let metadata = BenchmarkMetadata(
        commit: commit,
        buildTimestamp: buildTimestamp,
        iosVersion: iosVersion,
        deviceModel: deviceModel,
        modelAvailability: .available,
        answerLanguage: answerLanguage,
        inputMode: inputMode
    )

    static let commaMetadata = BenchmarkMetadata(
        commit: commit,
        buildTimestamp: buildTimestamp,
        iosVersion: iosVersion,
        deviceModel: commaDeviceModel,
        modelAvailability: .available,
        answerLanguage: answerLanguage,
        inputMode: inputMode
    )

    /// What the runner builds when the build was never stamped and the model
    /// answered nothing: every missing value went through `value`, so the block
    /// reads `unknown` instead of an empty cell.
    static let unstamped = BenchmarkMetadata(
        commit: BenchmarkMetadata.value(nil),
        buildTimestamp: BenchmarkMetadata.value("   "),
        iosVersion: iosVersion,
        deviceModel: deviceModel,
        modelAvailability: .failed,
        answerLanguage: answerLanguage,
        inputMode: inputMode
    )
}

/// The run the report fixtures score: one clean garment, one with two misses,
/// and one the classifier never answered.
enum ReportFixture {
    static let entries: [BenchmarkEntry] = [
        BenchmarkEntry(
            asset: "clean.png",
            name: "Clean Coat",
            truth: Baseline.truth,
            prediction: Baseline.prediction.named("Clean Coat")
        ),
        BenchmarkEntry(
            asset: "missed.png",
            name: "Missed Tee",
            truth: Baseline.truth,
            prediction: Baseline.prediction
                .replacing(.category, with: "outerwear")
                .replacing(.colours, with: "sand")
                .named("Tee")
        ),
        BenchmarkEntry(
            asset: "unanswered.png",
            name: "Unanswered Scarf",
            truth: Baseline.truth,
            prediction: nil,
            note: Baseline.unavailableNote
        ),
    ]

    static let expectations: [MeasureExpectation] = [
        MeasureExpectation(measure: .category, correct: 1, total: 2),
        MeasureExpectation(measure: .warmth, correct: 2, total: 2),
        MeasureExpectation(measure: .season, correct: 2, total: 2),
        MeasureExpectation(measure: .bodyArea, correct: 2, total: 2),
        MeasureExpectation(measure: .role, correct: 2, total: 2),
        MeasureExpectation(measure: .coloursFamilyCoverage, correct: 1, total: 2),
        MeasureExpectation(measure: .coloursFamilyRecall, correct: 3, total: 4),
        // "Clean Coat" came back under its own name, "Missed Tee" answered as
        // "Tee" carried one of its two words, and the garment nobody answered is
        // left out of the words that could be judged.
        MeasureExpectation(measure: .nameTokens, correct: 3, total: 4),
        // The two named garments are judged on their shape: "Clean Coat" is a
        // modifier and a type, bare "Tee" names no type at all, and the garment
        // nobody answered is left out rather than counted as a badly written name.
        MeasureExpectation(measure: .nameRubric, correct: 1, total: 2),
    ]
}

// MARK: - The suite

/// What the benchmark promises before a model is involved: two answers compared
/// field by field, colours compared by family across two languages, a run rolled
/// up into per-field accuracy over the garments that could be judged, and the
/// whole thing written as a CSV that says which build produced it.
@Suite("Classifier benchmark")
struct ClassifierBenchmarkTests {

    // MARK: - One garment

    private static let fieldCases: [FieldCase] = [
        FieldCase(
            name: "A category agrees whatever the case",
            field: .category,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.category, "TOPS"),
            expected: .match,
            shownTruth: Baseline.shown(.category),
            shownPrediction: "TOPS"
        ),
        FieldCase(
            name: "The answer key's own spacing is not an answer of its own",
            field: .category,
            truth: FieldText.truth(.category, " tops "),
            prediction: Baseline.prediction,
            expected: .match,
            shownTruth: Baseline.shown(.category),
            shownPrediction: Baseline.shown(.category)
        ),
        FieldCase(
            name: "A different category is a miss",
            field: .category,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.category, "outerwear"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.category),
            shownPrediction: "outerwear"
        ),
        FieldCase(
            name: "A warmth agrees with its surrounding space trimmed",
            field: .warmth,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.warmth, " Light "),
            expected: .match,
            shownTruth: Baseline.shown(.warmth),
            shownPrediction: "Light"
        ),
        FieldCase(
            name: "A different warmth is a miss",
            field: .warmth,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.warmth, "heavy"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.warmth),
            shownPrediction: "heavy"
        ),
        FieldCase(
            name: "A season agrees with its surrounding space trimmed",
            field: .season,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.season, " all_season "),
            expected: .match,
            shownTruth: Baseline.shown(.season),
            shownPrediction: "all_season"
        ),
        FieldCase(
            name: "A different season is a miss",
            field: .season,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.season, "summer"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.season),
            shownPrediction: "summer"
        ),
        FieldCase(
            name: "A body area agrees whatever the case",
            field: .bodyArea,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.bodyArea, "UPPER_BODY"),
            expected: .match,
            shownTruth: Baseline.shown(.bodyArea),
            shownPrediction: "UPPER_BODY"
        ),
        FieldCase(
            name: "A different body area is a miss",
            field: .bodyArea,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.bodyArea, "lower_body"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.bodyArea),
            shownPrediction: "lower_body"
        ),
        FieldCase(
            name: "A role agrees whatever the case",
            field: .role,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.role, "Top"),
            expected: .match,
            shownTruth: Baseline.shown(.role),
            shownPrediction: "Top"
        ),
        FieldCase(
            name: "A different role is a miss",
            field: .role,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.role, "layer"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.role),
            shownPrediction: "layer"
        ),
        FieldCase(
            name: "The same colours in another order and case are the same answer",
            field: .colours,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.colours, "Rust,  Sand"),
            expected: .match,
            shownTruth: Baseline.shown(.colours),
            shownPrediction: "rust, sand"
        ),
        FieldCase(
            name: "A colour named in another language is the same family",
            field: .colours,
            truth: FieldText.truth(.colours, "sand, rust"),
            prediction: FieldText.prediction(.colours, "sabbia, ruggine"),
            expected: .match,
            shownTruth: "sand, rust",
            shownPrediction: "sabbia, ruggine"
        ),
        FieldCase(
            name: "A compound name the key paraphrases is the same family",
            field: .colours,
            truth: FieldText.truth(.colours, "navy"),
            prediction: FieldText.prediction(.colours, "blue"),
            expected: .match,
            shownTruth: "navy",
            shownPrediction: "blue"
        ),
        FieldCase(
            name: "An extra family in the answer is not a miss",
            field: .colours,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.colours, "sabbia, ruggine, olive"),
            expected: .match,
            shownTruth: Baseline.shown(.colours),
            shownPrediction: "sabbia, ruggine, olive"
        ),
        FieldCase(
            name: "A family the answer misses is a miss",
            field: .colours,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.colours, "sand"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.colours),
            shownPrediction: "sand"
        ),
        FieldCase(
            name: "Two names outside the table still have to be the same name",
            field: .colours,
            truth: FieldText.truth(.colours, "Chartreuse"),
            prediction: FieldText.prediction(.colours, " chartreuse "),
            expected: .match,
            shownTruth: "chartreuse",
            shownPrediction: "chartreuse"
        ),
        FieldCase(
            name: "A name outside the table misses a different one",
            field: .colours,
            truth: FieldText.truth(.colours, "chartreuse"),
            prediction: FieldText.prediction(.colours, "houndstooth"),
            expected: .mismatch,
            shownTruth: "chartreuse",
            shownPrediction: "houndstooth"
        ),
        FieldCase(
            name: "An answer key with no season leaves the field out",
            field: .season,
            truth: FieldText.truth(.season, ""),
            prediction: Baseline.prediction,
            expected: .notEvaluated,
            shownTruth: "",
            shownPrediction: Baseline.shown(.season)
        ),
        FieldCase(
            name: "A classifier with no body area leaves the field out",
            field: .bodyArea,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.bodyArea, ""),
            expected: .notEvaluated,
            shownTruth: Baseline.shown(.bodyArea),
            shownPrediction: ""
        ),
        FieldCase(
            name: "A whitespace-only category is no answer",
            field: .category,
            truth: FieldText.truth(.category, "   "),
            prediction: Baseline.prediction,
            expected: .notEvaluated,
            shownTruth: "",
            shownPrediction: Baseline.shown(.category)
        ),
        FieldCase(
            name: "A role the classifier left out is not a miss",
            field: .role,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.role, ""),
            expected: .notEvaluated,
            shownTruth: Baseline.shown(.role),
            shownPrediction: ""
        ),
        FieldCase(
            name: "A colours list with no name is no answer",
            field: .colours,
            truth: FieldText.truth(.colours, " , "),
            prediction: Baseline.prediction,
            expected: .notEvaluated,
            shownTruth: "",
            shownPrediction: Baseline.shown(.colours)
        ),
    ]

    @Test("A field is judged by its label, not by case or surrounding space",
          arguments: fieldCases)
    func aFieldIsJudgedByItsLabel(fixture: FieldCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: fixture.truth,
            prediction: fixture.prediction
        )

        let row = testSubject.row(for: entry)
        let cell = try #require(
            row.cells.first { $0.field == fixture.field },
            "\(fixture): the row has no cell for \(fixture.field)"
        )

        #expect(cell.match == fixture.expected, "\(fixture)")
        #expect(cell.truth == fixture.shownTruth, "\(fixture)")
        #expect(cell.predicted == fixture.shownPrediction, "\(fixture)")
    }

    /// The header, the row and the summary all read their columns from
    /// `BenchmarkField.allCases`, so the order is the promise the CSV rests on.
    @Test("A row carries the garment and one cell per field in order")
    func aRowListsEveryFieldInOrder() {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: Baseline.prediction
        )

        let row = testSubject.row(for: entry)

        #expect(row.asset == Baseline.asset)
        #expect(row.name == Baseline.name)
        #expect(row.predictedName == Baseline.predictedName)
        #expect(row.note.isEmpty)
        #expect(row.cells.map(\.field) == BenchmarkField.allCases)
        #expect(row.cells.allSatisfy { $0.match == .match })
        #expect(row.cells.map(\.truth) == BenchmarkField.allCases.map { Baseline.shown($0) })
        #expect(row.cells.map(\.predicted) == BenchmarkField.allCases.map { Baseline.shown($0) })
    }

    private static let missingSides: [MissingSide] = [
        MissingSide(
            name: "The classifier answered nothing",
            entry: BenchmarkEntry(
                asset: Baseline.asset,
                name: Baseline.name,
                truth: Baseline.truth,
                prediction: nil,
                note: Baseline.unavailableNote
            ),
            countsAsUnavailable: true
        ),
        MissingSide(
            name: "The catalogue stated nothing",
            entry: BenchmarkEntry(
                asset: Baseline.asset,
                name: Baseline.name,
                truth: nil,
                prediction: Baseline.prediction
            ),
            countsAsUnavailable: false
        ),
        MissingSide(
            name: "Neither side answered",
            entry: BenchmarkEntry(
                asset: Baseline.asset,
                name: Baseline.name,
                truth: nil,
                prediction: nil
            ),
            countsAsUnavailable: true
        ),
    ]

    /// A missing side is an answer worth reporting, not a garment the model got
    /// wrong: every field is left out rather than counted as a miss.
    @Test("A run with a side missing is left out of the accuracy",
          arguments: missingSides)
    func missingSidesAreNotEvaluated(fixture: MissingSide) {
        let testSubject = ClassifierBenchmark.self

        let row = testSubject.row(for: fixture.entry)
        let report = testSubject.report(for: [fixture.entry])

        let answeredNothing = fixture.entry.truth == nil
        let predictedNothing = fixture.entry.prediction == nil

        #expect(row.cells.count == BenchmarkField.allCases.count)
        #expect(row.cells.allSatisfy { $0.match == .notEvaluated }, "\(fixture)")
        #expect(row.cells.allSatisfy { $0.truth.isEmpty == answeredNothing }, "\(fixture)")
        #expect(row.cells.allSatisfy { $0.predicted.isEmpty == predictedNothing }, "\(fixture)")
        #expect(
            report.unavailable == (fixture.countsAsUnavailable ? 1 : 0),
            "\(fixture)"
        )
    }

    // MARK: - Colours

    private static let tokenCases: [TokenCase] = [
        TokenCase(name: "A list is split and lowercased", colours: "Rust, Sand", tokens: ["rust", "sand"]),
        TokenCase(name: "Surrounding space is dropped", colours: "  Rust ,  Sand  ", tokens: ["rust", "sand"]),
        TokenCase(name: "A name's own spacing is collapsed", colours: "Sky   Blue", tokens: ["sky blue"]),
        TokenCase(
            name: "A name is one token whatever the whitespace inside it",
            colours: "Sky\tBlue\nGrey",
            tokens: ["sky blue grey"]
        ),
        TokenCase(name: "A repeated name is kept once", colours: "Rust, rust, RUST", tokens: ["rust"]),
        TokenCase(name: "An empty entry is dropped", colours: "Rust, , Sand,", tokens: ["rust", "sand"]),
        TokenCase(name: "No colours is no token", colours: "", tokens: []),
        TokenCase(name: "Separators alone are no token", colours: " , , ", tokens: []),
    ]

    @Test("A colour list is read as unique normalised names", arguments: tokenCases)
    func colourListsReadAsNames(fixture: TokenCase) {
        let testSubject = ClassifierBenchmark.self

        #expect(testSubject.tokens(in: fixture.colours) == fixture.tokens, "\(fixture)")
    }

    /// Every word the catalogue carries has to land on its family, in both
    /// languages, or a garment is scored on vocabulary instead of accuracy.
    @Test("Every catalogue colour name resolves to its family",
          arguments: ColourCatalogue.names)
    func everyCatalogueNameResolvesToItsFamily(fixture: ColourNameCase) {
        let testSubject = ClassifierBenchmark.self

        #expect(testSubject.family(for: fixture.name) == fixture.family, "\(fixture)")
    }

    /// "sand" and "sabbia" are one answer: the key is English and the model
    /// answers in the language it was asked in, so each family has to read the
    /// same whichever vocabulary named it.
    @Test("The two spellings of a family are one answer",
          arguments: ColourCatalogue.families)
    func bothSpellingsOfAFamilyAreOneAnswer(fixture: ColourFamily) {
        let testSubject = ClassifierBenchmark.self

        let english = testSubject.families(in: fixture.english.joined(separator: ", "))
        let italian = testSubject.families(in: fixture.italian.joined(separator: ", "))
        let expected = Set([fixture.family])

        #expect(english == expected, "\(fixture): the English names did not read as one family")
        #expect(italian == expected, "\(fixture): the Italian names did not read as one family")
    }

    private static let lookupCases: [LookupCase] = [
        LookupCase(name: "The whole name is looked up first", colour: "Ice Blue", family: "blue"),
        LookupCase(
            name: "A name whose words mean nothing alone is still its whole self",
            colour: "Fair Isle",
            family: "multicolour"
        ),
        LookupCase(
            name: "A compound the table does not list falls to its family word",
            colour: "Dark Navy",
            family: "blue"
        ),
        LookupCase(
            name: "The first family word decides, not the last",
            colour: "Red Rust",
            family: "red"
        ),
        LookupCase(
            name: "A name the table does not know keeps its own text",
            colour: "Chartreuse",
            family: "chartreuse"
        ),
        LookupCase(
            name: "The fallback is the name itself, trimmed and lowercased",
            colour: "  Houndstooth  ",
            family: "houndstooth"
        ),
    ]

    /// Whole name, then the first word that names a family, then the name as it
    /// is: folding an unknown word into the nearest family would invent a match.
    @Test("A colour name is looked up whole, then by family word, then as itself",
          arguments: lookupCases)
    func aColourNameIsResolvedInOrder(fixture: LookupCase) {
        let testSubject = ClassifierBenchmark.self

        #expect(testSubject.family(for: fixture.colour) == fixture.family, "\(fixture)")
    }

    private static let recallCases: [RecallCase] = [
        RecallCase(
            name: "Every family was answered in another order and case",
            truthColours: "Rust, Sand",
            predictionColours: "sand,rust",
            matched: 2,
            expected: 2
        ),
        RecallCase(
            name: "Every family was answered in the other language",
            truthColours: "Sand, Rust",
            predictionColours: "sabbia, ruggine",
            matched: 2,
            expected: 2
        ),
        RecallCase(
            name: "Two names of one family are one family",
            truthColours: "Sand, beige",
            predictionColours: "sabbia",
            matched: 1,
            expected: 1
        ),
        RecallCase(
            name: "A family answered twice counts once",
            truthColours: "Sand, Rust",
            predictionColours: "sand, sand",
            matched: 1,
            expected: 2
        ),
        RecallCase(
            name: "An extra family does not inflate the score",
            truthColours: "Sand",
            predictionColours: "Sand, Olive",
            matched: 1,
            expected: 1
        ),
        RecallCase(
            name: "A family nobody answered is a miss",
            truthColours: "Sand",
            predictionColours: "Olive",
            matched: 0,
            expected: 1
        ),
        RecallCase(
            name: "No colours on either side is no answer",
            truthColours: "",
            predictionColours: "",
            matched: 0,
            expected: 0
        ),
    ]

    /// Family recall is the per-name reading: how many of the families the key
    /// named came back at all, out of the families it named.
    @Test("Colour families are scored by how many were recalled",
          arguments: recallCases)
    func colourFamiliesAreScoredByRecall(fixture: RecallCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth.replacing(.colours, with: fixture.truthColours),
            prediction: Baseline.prediction.replacing(.colours, with: fixture.predictionColours)
        )

        let report = testSubject.report(for: [entry])
        let score = try #require(report.score(.coloursFamilyRecall), "\(fixture)")

        #expect(score.correct == fixture.matched, "\(fixture)")
        #expect(score.total == fixture.expected, "\(fixture)")
    }

    // MARK: - Names

    private static let predictedNameCases: [PredictedNameCase] = [
        PredictedNameCase(
            name: "The row carries the model's own words",
            prediction: Baseline.prediction,
            expected: Baseline.predictedName
        ),
        PredictedNameCase(
            name: "Surrounding space is trimmed away",
            prediction: Baseline.prediction.named("  Navy Wool Coat  "),
            expected: Baseline.predictedName
        ),
        PredictedNameCase(
            name: "An empty name is written empty",
            prediction: Baseline.prediction.named(""),
            expected: ""
        ),
        PredictedNameCase(
            name: "A whitespace-only name is no name",
            prediction: Baseline.prediction.named("   "),
            expected: ""
        ),
        PredictedNameCase(
            name: "A garment the classifier never answered has no name",
            prediction: nil,
            expected: ""
        ),
    ]

    /// The key's name names the garment and the model's name is what gets scored,
    /// so the row keeps both: the second one empty when the run said nothing,
    /// never a borrowed copy of the key's.
    @Test("A row carries the model's name beside the key's, empty when it named nothing",
          arguments: predictedNameCases)
    func aRowCarriesBothNames(fixture: PredictedNameCase) {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: fixture.prediction
        )

        let row = testSubject.row(for: entry)

        #expect(row.name == Baseline.name, "\(fixture): the key's own name is the row's name")
        #expect(row.predictedName == fixture.expected, "\(fixture)")
    }

    /// Every word of a name as it is scored: one case, no punctuation and no
    /// repeat, so a difference in how a name was typed is never a different
    /// garment.
    private static let nameTokenCases: [NameTokenCase] = [
        NameTokenCase(name: "A name is split into its words", text: "Wool Coat", tokens: ["wool", "coat"]),
        NameTokenCase(name: "Case is normalised away", text: "WOOL Coat", tokens: ["wool", "coat"]),
        NameTokenCase(
            name: "Surrounding and doubled space is dropped",
            text: "  Wool   Coat  ",
            tokens: ["wool", "coat"]
        ),
        NameTokenCase(
            name: "Punctuation is dropped, not split on",
            text: "Wool, Coat!",
            tokens: ["wool", "coat"]
        ),
        NameTokenCase(name: "A hyphen joins its word", text: "T-shirt", tokens: ["tshirt"]),
        NameTokenCase(name: "A repeated word is kept once", text: "Wool wool WOOL", tokens: ["wool"]),
        NameTokenCase(name: "Digits are part of a word", text: "501 Jeans", tokens: ["501", "jeans"]),
        NameTokenCase(name: "Letters outside ASCII are kept", text: "Caffè Nero", tokens: ["caffè", "nero"]),
        NameTokenCase(name: "No name is no word", text: "", tokens: []),
        NameTokenCase(name: "Punctuation and space alone are no word", text: " , . ", tokens: []),
    ]

    @Test("A name is read as its unique lowercased words", arguments: nameTokenCases)
    func namesReadAsWords(fixture: NameTokenCase) {
        let testSubject = ClassifierBenchmark.self

        #expect(testSubject.nameTokens(in: fixture.text) == fixture.tokens, "\(fixture)")
    }

    /// A name is free text on both sides, so it is scored on the key's words the
    /// answer carried — summed over the rows where both sides named something,
    /// because a word count is the one measure counted over words.
    private static let nameScoreCases: [NameScoreCase] = [
        NameScoreCase(
            name: "The same name in the same order matches every word",
            truthName: "Wool Coat",
            predictedName: "Wool Coat",
            matched: 2,
            expected: 2
        ),
        NameScoreCase(
            name: "The same words in another order are the same name",
            truthName: "Wool Coat",
            predictedName: "Coat Wool",
            matched: 2,
            expected: 2
        ),
        NameScoreCase(
            name: "A word the key did not use costs nothing",
            truthName: "Wool Coat",
            predictedName: "Navy Wool Coat",
            matched: 2,
            expected: 2
        ),
        NameScoreCase(
            name: "One word of two is half the name",
            truthName: "Wool Coat",
            predictedName: "Wool",
            matched: 1,
            expected: 2
        ),
        NameScoreCase(
            name: "Case is not a different word",
            truthName: "Wool Coat",
            predictedName: "WOOL COAT",
            matched: 2,
            expected: 2
        ),
        NameScoreCase(
            name: "Punctuation is not a different word",
            truthName: "Wool Coat",
            predictedName: "Wool, Coat!",
            matched: 2,
            expected: 2
        ),
        NameScoreCase(
            name: "A hyphenated word is one word",
            truthName: "T-Shirt",
            predictedName: "T-shirt",
            matched: 1,
            expected: 1
        ),
        NameScoreCase(
            name: "A repeated word cannot buy back a miss",
            truthName: "Wool Coat",
            predictedName: "wool wool wool",
            matched: 1,
            expected: 2
        ),
        NameScoreCase(
            name: "A word the key repeats is one word",
            truthName: "Wool Wool",
            predictedName: "wool",
            matched: 1,
            expected: 1
        ),
        NameScoreCase(
            name: "Two names with no word in common share nothing",
            truthName: "Wool Coat",
            predictedName: "Leather Boots",
            matched: 0,
            expected: 2
        ),
        NameScoreCase(
            name: "A garment the classifier left unnamed is left out",
            truthName: "Wool Coat",
            predictedName: "",
            matched: 0,
            expected: 0
        ),
        NameScoreCase(
            name: "A garment the key left unnamed is left out",
            truthName: "",
            predictedName: "Wool Coat",
            matched: 0,
            expected: 0
        ),
        NameScoreCase(
            name: "Two unnamed garments are left out",
            truthName: "",
            predictedName: "",
            matched: 0,
            expected: 0
        ),
    ]

    @Test("The name is scored on the words of the key the answer carried",
          arguments: nameScoreCases)
    func theNameIsScoredOnTheWordsItShares(fixture: NameScoreCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: fixture.truthName,
            truth: Baseline.truth,
            prediction: Baseline.prediction.named(fixture.predictedName)
        )

        let score = try #require(
            testSubject.report(for: [entry]).score(.nameTokens),
            "\(fixture): the report scored no name"
        )

        #expect(score.correct == fixture.matched, "\(fixture)")
        #expect(score.total == fixture.expected, "\(fixture)")
    }

    /// The rubric is about shape, not vocabulary: two or three words, one of them
    /// a garment type, and one of them a modifier — not a stopword, and not a
    /// second type, because "coat jacket" names two garments and no quality of
    /// either. Case and spacing are how the answer was typed, not what it said.
    private static let nameRubricCases: [NameRubricCase] = [
        NameRubricCase(
            name: "A modifier and a type are a name",
            predictedName: "Navy Wool Coat",
            conforms: true
        ),
        NameRubricCase(name: "Two words are a name", predictedName: "Denim Jacket", conforms: true),
        NameRubricCase(
            name: "A plural type is a type, as the answer key itself names it",
            predictedName: "Stacking Rings",
            conforms: true
        ),
        NameRubricCase(
            name: "The singular of that same type conforms too",
            predictedName: "Statement Ring",
            conforms: true
        ),
        NameRubricCase(
            name: "A plural type from another category is a type",
            predictedName: "Silk Scarves",
            conforms: true
        ),
        NameRubricCase(
            name: "Case and doubled space are not a different shape",
            predictedName: "  DENIM   jacket  ",
            conforms: true
        ),
        NameRubricCase(
            name: "Punctuation is not a different shape",
            predictedName: "Wool, Coat!",
            conforms: true
        ),
        NameRubricCase(name: "One word names no type", predictedName: "Coat", conforms: false),
        NameRubricCase(
            name: "Four words are a description, not a name",
            predictedName: "Navy Wool Winter Coat",
            conforms: false
        ),
        NameRubricCase(
            name: "A modifier with no type is no name",
            predictedName: "Blue Fleece",
            conforms: false
        ),
        NameRubricCase(
            name: "A second type noun is not a modifier",
            predictedName: "Coat Jacket",
            conforms: false
        ),
        NameRubricCase(name: "A stopword is not a modifier", predictedName: "the coat", conforms: false),
    ]

    @Test("A name follows the rubric only when it names a type and a quality of it",
          arguments: nameRubricCases)
    func aNameFollowsTheRubric(fixture: NameRubricCase) {
        let testSubject = ClassifierBenchmark.self

        #expect(
            testSubject.conformsToNameRubric(fixture.predictedName) == fixture.conforms,
            "\(fixture)"
        )
    }

    /// One garment is one answer to the rubric, so the report counts the verdict
    /// the table reaches — and the summary's last line carries it out unchanged.
    @Test("The rubric is scored per garment and written last in the summary",
          arguments: nameRubricCases)
    func theRubricIsScoredPerGarment(fixture: NameRubricCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: Baseline.prediction.named(fixture.predictedName)
        )

        let report = testSubject.report(for: [entry])
        let score = try #require(report.score(.nameRubric), "\(fixture): the report scored no rubric")
        let percentage = fixture.conforms ? "100.0%" : "0.0%"
        let last = testSubject
            .csv(report, metadata: MetadataFixture.metadata)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .last
            .map(String.init)

        #expect(score.correct == (fixture.conforms ? 1 : 0), "\(fixture)")
        #expect(score.total == 1, "\(fixture)")
        #expect(
            last == "name_rubric,\(percentage),\(score.correct),\(score.total)",
            "\(fixture): the summary's last line disagrees with the report"
        )
    }

    /// The answers a run without the model produces: nothing to judge, so the
    /// rubric's total is zero rather than a garment it named badly.
    private static let unnamedNameCases: [PredictedNameCase] = [
        PredictedNameCase(
            name: "An empty name",
            prediction: Baseline.prediction.named(""),
            expected: ""
        ),
        PredictedNameCase(
            name: "A whitespace-only name",
            prediction: Baseline.prediction.named("   "),
            expected: ""
        ),
        PredictedNameCase(name: "No answer at all", prediction: nil, expected: ""),
    ]

    @Test("A garment the run left unnamed is not evaluated, never a miss",
          arguments: unnamedNameCases)
    func anUnnamedGarmentIsNotEvaluated(fixture: PredictedNameCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: fixture.prediction
        )

        let report = testSubject.report(for: [entry])
        let row = try #require(report.rows.first, "\(fixture): the run produced no row")
        let score = try #require(report.score(.nameRubric), "\(fixture): the report scored no rubric")

        #expect(row.predictedName == fixture.expected, "\(fixture)")
        #expect(score.correct == 0, "\(fixture)")
        #expect(score.total == 0, "\(fixture): an unnamed garment costs the rubric nothing")
    }

    // MARK: - The run

    /// Every measure is over the garments that could be judged, which is why a
    /// miss names a field's own denominator and the unanswered garment never
    /// reaches one.
    @Test("Each measure is scored over the answers it could judge",
          arguments: ReportFixture.expectations)
    func eachMeasureIsScoredOverItsAnswers(expectation: MeasureExpectation) throws {
        let testSubject = ClassifierBenchmark.self
        let report = testSubject.report(for: ReportFixture.entries)

        #expect(report.rows.count == ReportFixture.entries.count)
        #expect(report.unavailable == 1)
        #expect(
            report.scores.map(\.measure) == BenchmarkMeasure.allCases,
            "the summary block lists every measure in allCases order"
        )

        let score = try #require(report.score(expectation.measure), "\(expectation)")

        #expect(score.correct == expectation.correct, "\(expectation)")
        #expect(score.total == expectation.total, "\(expectation)")
        #expect(
            score.accuracy == Double(expectation.correct) / Double(expectation.total),
            "\(expectation)"
        )
    }

    /// A run on a device without the model answers nothing: the percentages are
    /// over zero garments, so the report says "no answer" rather than "0%".
    @Test("An empty run reports zero answers rather than zero percent")
    func emptyRunReportsZeroAnswers() {
        let testSubject = ClassifierBenchmark.self

        let report = testSubject.report(for: [])

        #expect(report.rows.isEmpty)
        #expect(report.unavailable == 0)
        #expect(report.scores.count == BenchmarkMeasure.allCases.count)
        for score in report.scores {
            #expect(score.correct == 0, "\(score.measure)")
            #expect(score.total == 0, "\(score.measure)")
            #expect(score.accuracy == 0, "\(score.measure)")
        }
    }

    /// A report that never carried a measure has no answer for it, rather than
    /// an accuracy invented at zero.
    @Test("A measure the report does not carry has no answer")
    func anAbsentMeasureHasNoAnswer() {
        let testSubject = BenchmarkReport(rows: [], scores: [], unavailable: 0)

        #expect(testSubject.score(.category) == nil)
    }

    // MARK: - The metadata block

    private static let metadataValueCases: [MetadataValueCase] = [
        MetadataValueCase(name: "A missing value reads unknown", raw: nil, expected: "unknown"),
        MetadataValueCase(name: "An empty value reads unknown", raw: "", expected: "unknown"),
        MetadataValueCase(name: "A blank value reads unknown", raw: "  \n\t", expected: "unknown"),
        MetadataValueCase(name: "A real value is kept, trimmed", raw: " d6c4039 ", expected: "d6c4039"),
        MetadataValueCase(name: "A value is otherwise its own text", raw: "26.0", expected: "26.0"),
    ]

    /// A blank cell reads as a quoting bug, so a field whose source said nothing
    /// says `unknown` instead — never empty.
    @Test("A metadata value never reads empty: a missing one reads unknown",
          arguments: metadataValueCases)
    func aMetadataValueNeverReadsEmpty(fixture: MetadataValueCase) {
        let testSubject = BenchmarkMetadata.self

        #expect(testSubject.value(fixture.raw) == fixture.expected, "\(fixture)")
        #expect(testSubject.unknown == "unknown")
    }

    /// The block is compared key by key between two runs, so its seven rows keep
    /// one fixed order and the file's own snake_case spelling.
    @Test("The block lists its seven rows in the file's order")
    func metadataRowsKeepTheirOrder() {
        let testSubject = MetadataFixture.metadata

        #expect(testSubject.rows.map(\.key) == [
            "commit",
            "build_timestamp",
            "ios_version",
            "device_model",
            "model_availability",
            "answer_language",
            "input_mode",
        ])
        #expect(testSubject.rows.map(\.value) == [
            MetadataFixture.commit,
            MetadataFixture.buildTimestamp,
            MetadataFixture.iosVersion,
            MetadataFixture.deviceModel,
            "available",
            MetadataFixture.answerLanguage,
            "single_image",
        ])
    }

    @Test("Every availability reason is written in the file's spelling")
    func availabilityReasonsKeepTheirSpelling() {
        let testSubject = BenchmarkModelAvailability.allCases

        #expect(testSubject.map(\.rawValue) == [
            "available",
            "device_not_eligible",
            "not_enabled",
            "model_not_ready",
            "failed",
        ])
    }

    @Test("Every input mode is written in the file's spelling")
    func inputModesKeepTheirSpelling() {
        let testSubject = BenchmarkInputMode.allCases

        #expect(testSubject.map(\.rawValue) == ["single_image", "cutout_and_original"])
    }

    // MARK: - The file

    private static func cleanEntry() -> BenchmarkEntry {
        BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: Baseline.prediction
        )
    }

    /// The four columns that name a row, ahead of one truth/predicted/match
    /// triple per field.
    private static let tableNames = ["asset", "name", "name_predicted", "note"]

    /// The table's header as the file must write it: the two garment names, then
    /// a truth/predicted/match triple per field, so a column added on one side of
    /// the comparison cannot go missing on the other.
    private static let tableHeader = "asset,name,name_predicted,note,category_truth,"
        + "category_predicted,category_match,warmth_truth,warmth_predicted,warmth_match,"
        + "season_truth,season_predicted,season_match,body_area_truth,body_area_predicted,"
        + "body_area_match,role_truth,role_predicted,role_match,colours_truth,"
        + "colours_predicted,colours_match"

    /// The whole file for one clean garment, read as a person reads it: the
    /// metadata block, a blank line, the header, the row, then the summary.
    @Test("The CSV opens with the metadata block, then the table, then the summary")
    func csvCarriesMetadataThenHeaderRowAndSummary() {
        let testSubject = ClassifierBenchmark.self
        let report = testSubject.report(for: [Self.cleanEntry()])

        let csv = testSubject.csv(report, metadata: MetadataFixture.metadata)

        let expected = """
        metadata
        commit,d6c4039
        build_timestamp,2026-11-18T09:12:44Z
        ios_version,26.0
        device_model,iPhone 17 Pro
        model_availability,available
        answer_language,en
        input_mode,single_image

        \(Self.tableHeader)
        coat.png,Wool Coat,Navy Wool Coat,,tops,tops,match,light,light,match,all_season,all_season,match,upper_body,upper_body,match,top,top,match,"sand, rust","sand, rust",match

        summary
        garments,1
        unavailable,0
        field,accuracy,correct,evaluated
        category,100.0%,1,1
        warmth,100.0%,1,1
        season,100.0%,1,1
        body_area,100.0%,1,1
        role,100.0%,1,1
        colours_family_coverage,100.0%,1,1
        colours_family_recall,100.0%,2,2
        name_tokens,100.0%,2,2
        name_rubric,100.0%,1,1

        """

        #expect(csv == expected)
    }

    /// The header and the row are built from the same two names and the same
    /// field list, so the model's name has to sit in its own column beside the
    /// key's rather than replace it or disappear.
    @Test("The header puts the model's name beside the key's and the row fills both")
    func headerAndRowCarryTheSameColumns() throws {
        let testSubject = ClassifierBenchmark.self
        // One colour, so no cell in the row needs quoting and the columns can be
        // read back by splitting on the separator alone.
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth.replacing(.colours, with: "sand"),
            prediction: Baseline.prediction.replacing(.colours, with: "sand")
        )

        let csv = testSubject.csv(testSubject.report(for: [entry]), metadata: MetadataFixture.metadata)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let headerIndex = try #require(
            lines.firstIndex(of: Self.tableHeader),
            "the file has no table header"
        )
        let columns = lines[headerIndex].split(separator: ",").map(String.init)
        let values = lines[headerIndex + 1]
            .split(separator: ",", omittingEmptySubsequences: false)
            .map(String.init)

        #expect(columns.prefix(Self.tableNames.count).elementsEqual(Self.tableNames))
        #expect(columns[Self.tableNames.count] == "category_truth", "the names lead the fields")
        #expect(columns.count == Self.tableNames.count + 3 * BenchmarkField.allCases.count)
        #expect(values.count == columns.count, "the row and the header must line up")
        #expect(values[0] == Baseline.asset)
        #expect(values[1] == Baseline.name)
        #expect(values[2] == Baseline.predictedName)
        #expect(values[3].isEmpty)
    }

    /// A column that vanished for an unanswered garment would read as a column
    /// the run never produced, so the name is written empty instead.
    @Test("A run with no answer writes an empty predicted name")
    func anUnansweredRunWritesAnEmptyPredictedName() throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth.replacing(.colours, with: "sand"),
            prediction: nil,
            note: Baseline.unavailableNote
        )

        let csv = testSubject.csv(testSubject.report(for: [entry]), metadata: MetadataFixture.metadata)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let headerIndex = try #require(
            lines.firstIndex(of: Self.tableHeader),
            "the file has no table header"
        )
        let columns = lines[headerIndex].split(separator: ",").map(String.init)
        let values = lines[headerIndex + 1]
            .split(separator: ",", omittingEmptySubsequences: false)
            .map(String.init)

        #expect(values.count == columns.count, "the name's column is kept, not dropped")
        #expect(values[2].isEmpty, "an unanswered garment named nothing")
        #expect(values[3] == Baseline.unavailableNote)
    }

    /// A metadata value is quoted by the same rule as a garment's, so a device
    /// identifier carrying a comma cannot push the block out of its columns.
    @Test("A metadata value holding a comma is quoted")
    func metadataValuesAreQuoted() {
        let testSubject = ClassifierBenchmark.self
        let report = testSubject.report(for: [Self.cleanEntry()])

        let csv = testSubject.csv(report, metadata: MetadataFixture.commaMetadata)

        #expect(csv.contains("device_model,\"iPhone17,1\""))
        #expect(csv.hasPrefix("metadata\ncommit,d6c4039\n"))
    }

    /// A build that was never stamped still produces a file, and every missing
    /// value reads `unknown` so the block is never a row of blanks.
    @Test("An unstamped build reads unknown, never empty")
    func anUnstampedBuildReadsUnknown() {
        let testSubject = ClassifierBenchmark.self
        let report = testSubject.report(for: [Self.cleanEntry()])

        let csv = testSubject.csv(report, metadata: MetadataFixture.unstamped)

        #expect(csv.contains("commit,unknown\n"))
        #expect(csv.contains("build_timestamp,unknown\n"))
        #expect(csv.contains("model_availability,failed\n"))
        #expect(csv.contains("ios_version,26.0\n"))
    }

    /// An empty run still writes the block, its header and a summary of zeroes,
    /// so the file reads as "nothing was judged" instead of "everything was
    /// wrong".
    @Test("An empty run still writes its header and a summary of zeroes")
    func csvOnEmptyRunKeepsHeaderAndZeroes() {
        let testSubject = ClassifierBenchmark.self

        let csv = testSubject.csv(testSubject.report(for: []), metadata: MetadataFixture.metadata)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        #expect(lines.first == "metadata")
        #expect(lines.contains(Self.tableHeader))
        #expect(lines.contains("summary"))
        #expect(lines.contains("garments,0"))
        #expect(lines.contains("unavailable,0"))
        #expect(lines.contains("field,accuracy,correct,evaluated"))
        for measure in BenchmarkMeasure.allCases {
            #expect(
                lines.contains("\(measure.rawValue),0.0%,0,0"),
                "\(measure.rawValue): an unjudged measure must read as no answer"
            )
        }
    }

    /// The name is scored twice — the words it shares with the key, then the
    /// shape it was written in — so the summary closes with `name_tokens` and
    /// `name_rubric`, with the same four columns as every other measure.
    @Test("The summary lists the name's words and then its rubric, last")
    func summaryListsTheNameScore() {
        let testSubject = ClassifierBenchmark.self
        let report = testSubject.report(for: ReportFixture.entries)

        let csv = testSubject.csv(report, metadata: MetadataFixture.metadata)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.isEmpty }

        #expect(
            BenchmarkMeasure.allCases.suffix(2).elementsEqual([BenchmarkMeasure.nameTokens, .nameRubric])
        )
        #expect(lines.contains("field,accuracy,correct,evaluated"))
        #expect(
            lines.suffix(2).elementsEqual(["name_tokens,75.0%,3,4", "name_rubric,50.0%,1,2"]),
            "the name's two measures are the summary's last lines, in that order"
        )
    }

    /// The decimal point belongs to the file alone: a locale that writes a comma
    /// would break the accuracy column, so the format fixes it at one decimal.
    @Test("An accuracy is written with one decimal point, whatever the fraction")
    func accuracyIsWrittenWithOneDecimal() {
        let testSubject = ClassifierBenchmark.self
        let entries = [
            Self.cleanEntry(),
            Self.cleanEntry(),
            BenchmarkEntry(
                asset: "missed.png",
                name: "Missed Tee",
                truth: Baseline.truth,
                prediction: Baseline.prediction.replacing(.category, with: "outerwear")
            ),
        ]

        let csv = testSubject.csv(testSubject.report(for: entries), metadata: MetadataFixture.metadata)

        #expect(csv.contains("category,66.7%,2,3"))
        #expect(csv.contains("warmth,100.0%,3,3"))
        #expect(csv.contains("colours_family_recall,100.0%,6,6"))
        #expect(csv.contains("name_tokens,66.7%,4,6"))
    }

    private static let quotingCases: [QuotingCase] = [
        QuotingCase(name: "A plain value is left as it is", value: "Wool Coat", escaped: "Wool Coat"),
        QuotingCase(name: "A comma is quoted", value: "Wool, Coat", escaped: "\"Wool, Coat\""),
        QuotingCase(
            name: "A quote is doubled inside its own quotes",
            value: "Wool \"Coat\"",
            escaped: "\"Wool \"\"Coat\"\"\""
        ),
        QuotingCase(name: "A line break is quoted", value: "Wool\nCoat", escaped: "\"Wool\nCoat\""),
        QuotingCase(name: "A carriage return is quoted", value: "Wool\rCoat", escaped: "\"Wool\rCoat\""),
    ]

    /// RFC 4180: only a value that needs quoting gets it, and its own quotes are
    /// doubled inside — otherwise a garment called `Wool, Coat` breaks the file.
    @Test("A value is quoted only when it has to be, and its quotes doubled",
          arguments: quotingCases)
    func valuesAreQuotedOnlyWhenTheyHaveToBe(fixture: QuotingCase) {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: fixture.value,
            truth: Baseline.truth,
            prediction: Baseline.prediction
        )

        let csv = testSubject.csv(testSubject.report(for: [entry]), metadata: MetadataFixture.metadata)

        #expect(
            csv.contains("\(Baseline.asset),\(fixture.escaped),"),
            "\(fixture): the name column did not become \(fixture.escaped)"
        )
    }
}
