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

/// One colour list and the names it should be read as.
struct TokenCase: Sendable, CustomStringConvertible {
    let name: String
    let colours: String
    let tokens: [String]

    var description: String { name }
}

/// One pair of colour answers and how many of the expected names were recalled.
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

/// The run the report fixtures score: one clean garment, one with two misses,
/// and one the classifier never answered.
enum ReportFixture {
    static let entries: [BenchmarkEntry] = [
        BenchmarkEntry(
            asset: "clean.png",
            name: "Clean Coat",
            truth: Baseline.truth,
            prediction: Baseline.prediction
        ),
        BenchmarkEntry(
            asset: "missed.png",
            name: "Missed Tee",
            truth: Baseline.truth,
            prediction: Baseline.prediction
                .replacing(.category, with: "outerwear")
                .replacing(.colours, with: "sand")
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
        MeasureExpectation(measure: .coloursExactSet, correct: 1, total: 2),
        MeasureExpectation(measure: .coloursTokenRecall, correct: 3, total: 4),
    ]
}

// MARK: - The suite

/// What the benchmark promises before a model is involved: two answers compared
/// field by field, a run rolled up into per-field accuracy over the garments
/// that could be judged, and the whole thing written as a CSV a person can read
/// beside the baseline.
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
            name: "A colours answer missing a name is a miss",
            field: .colours,
            truth: Baseline.truth,
            prediction: FieldText.prediction(.colours, "sand"),
            expected: .mismatch,
            shownTruth: Baseline.shown(.colours),
            shownPrediction: "sand"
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

    private static let recallCases: [RecallCase] = [
        RecallCase(
            name: "Every name was answered in another order and case",
            truthColours: "Rust, Sand",
            predictionColours: "sand,rust",
            matched: 2,
            expected: 2
        ),
        RecallCase(
            name: "A name answered twice counts once",
            truthColours: "Sand, Rust",
            predictionColours: "sand, sand",
            matched: 1,
            expected: 2
        ),
        RecallCase(
            name: "An extra name does not inflate the score",
            truthColours: "Sand",
            predictionColours: "Sand, Olive",
            matched: 1,
            expected: 1
        ),
        RecallCase(
            name: "A name nobody answered is a miss",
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

    /// Token recall is the loose reading: how many of the expected names the
    /// classifier gave at all, out of the names the catalogue lists.
    @Test("Colour names are scored by how many were recalled",
          arguments: recallCases)
    func colourNamesAreScoredByRecall(fixture: RecallCase) throws {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth.replacing(.colours, with: fixture.truthColours),
            prediction: Baseline.prediction.replacing(.colours, with: fixture.predictionColours)
        )

        let report = testSubject.report(for: [entry])
        let score = try #require(report.score(.coloursTokenRecall), "\(fixture)")

        #expect(score.correct == fixture.matched, "\(fixture)")
        #expect(score.total == fixture.expected, "\(fixture)")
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

    // MARK: - The file

    /// The whole file for one clean garment, read as a person reads it: a
    /// header, the row, then the summary block.
    @Test("The CSV carries the header, the row and the summary in that order")
    func csvCarriesHeaderRowAndSummary() {
        let testSubject = ClassifierBenchmark.self
        let entry = BenchmarkEntry(
            asset: Baseline.asset,
            name: Baseline.name,
            truth: Baseline.truth,
            prediction: Baseline.prediction
        )

        let csv = testSubject.csv(testSubject.report(for: [entry]))

        let expected = """
        asset,name,note,category_truth,category_predicted,category_match,warmth_truth,warmth_predicted,warmth_match,season_truth,season_predicted,season_match,body_area_truth,body_area_predicted,body_area_match,role_truth,role_predicted,role_match,colours_truth,colours_predicted,colours_match
        coat.png,Wool Coat,,tops,tops,match,light,light,match,all_season,all_season,match,upper_body,upper_body,match,top,top,match,"sand, rust","sand, rust",match

        summary
        garments,1
        unavailable,0
        field,accuracy,correct,evaluated
        category,100.0%,1,1
        warmth,100.0%,1,1
        season,100.0%,1,1
        body_area,100.0%,1,1
        role,100.0%,1,1
        colours_exact_set,100.0%,1,1
        colours_token_recall,100.0%,2,2

        """

        #expect(csv == expected)
    }

    /// An empty run still writes its header and a summary of zeroes, so the
    /// file reads as "nothing was judged" instead of "everything was wrong".
    @Test("An empty run still writes its header and a summary of zeroes")
    func csvOnEmptyRunKeepsHeaderAndZeroes() {
        let testSubject = ClassifierBenchmark.self

        let csv = testSubject.csv(testSubject.report(for: []))
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        #expect(
            lines.contains("asset,name,note,category_truth,category_predicted,category_match,"
                + "warmth_truth,warmth_predicted,warmth_match,season_truth,season_predicted,"
                + "season_match,body_area_truth,body_area_predicted,body_area_match,role_truth,"
                + "role_predicted,role_match,colours_truth,colours_predicted,colours_match")
        )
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

    /// The decimal point belongs to the file alone: a locale that writes a comma
    /// would break the accuracy column, so the format fixes it at one decimal.
    @Test("An accuracy is written with one decimal point, whatever the fraction")
    func accuracyIsWrittenWithOneDecimal() {
        let testSubject = ClassifierBenchmark.self
        let entries = [
            ReportFixture.entries[0],
            ReportFixture.entries[0],
            BenchmarkEntry(
                asset: "missed.png",
                name: "Missed Tee",
                truth: Baseline.truth,
                prediction: Baseline.prediction.replacing(.category, with: "outerwear")
            ),
        ]

        let csv = testSubject.csv(testSubject.report(for: entries))

        #expect(csv.contains("category,66.7%,2,3"))
        #expect(csv.contains("warmth,100.0%,3,3"))
        #expect(csv.contains("colours_token_recall,100.0%,6,6"))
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

        let csv = testSubject.csv(testSubject.report(for: [entry]))

        #expect(
            csv.contains("\(Baseline.asset),\(fixture.escaped),"),
            "\(fixture): the name column did not become \(fixture.escaped)"
        )
    }
}
