import Foundation

// MARK: - What is compared

/// The six fields one garment is scored on, in the order the review screen and
/// the CSV both list them.
///
/// The raw values are CSV column stems, not copy: they stay English on purpose,
/// because the file is read beside the first baseline and a translated header
/// would make the two harder to compare.
enum BenchmarkField: String, CaseIterable, Sendable {
    case category
    case warmth
    case season
    case bodyArea = "body_area"
    case role
    case colours
}

/// What one comparison concluded.
enum BenchmarkMatch: String, Sendable {
    /// The answer key and the classifier said the same thing.
    case match
    /// Both sides answered and disagreed — a real miss.
    case mismatch
    /// One side gave no answer, so the field is left out of the accuracy rather
    /// than counted as wrong. An unavailable model is a result worth reporting,
    /// not a garment it got wrong.
    case notEvaluated = "not_evaluated"
}

/// One classified field's own answer, read the way `GarmentCandidate` stores
/// it: category and warmth always have a value, the rest may not.
///
/// `colours` stays the comma-separated string both sides already carry — the
/// list, not one name — because the benchmark compares the whole answer rather
/// than a colour the app picked for it.
struct BenchmarkTruth: Equatable, Sendable {
    var category: String
    var warmth: String
    var season: String?
    var bodyArea: String?
    var role: String?
    var colours: String
}

/// What the classifier answered for the same garment.
///
/// `name` is the model's own free text — "wool coat", "navy wool coat" — so it
/// is scored word by word rather than as one label. The answer key's name is not
/// here: it is the row's own `name`, because it names the garment as well as
/// scoring it.
struct BenchmarkPrediction: Equatable, Sendable {
    var name: String
    var category: String
    var warmth: String
    var season: String?
    var bodyArea: String?
    var role: String?
    var colours: String
}

/// One garment's run: the answer key, the answer when there was one, and the
/// reason there wasn't.
///
/// Both halves are optional because a run can lose either: a model that is
/// unavailable answers nothing, and a catalogue entry that never stated a field
/// gives nothing to compare against. Neither is a wrong answer.
struct BenchmarkEntry: Equatable, Sendable {
    /// The bundled PNG's name, and the row's first column.
    var asset: String
    var name: String
    var truth: BenchmarkTruth?
    var prediction: BenchmarkPrediction?
    /// The model's own wording when it did not answer, or the harness's when
    /// an image or the catalogue was the problem. Empty when the run was clean.
    var note: String

    init(
        asset: String,
        name: String,
        truth: BenchmarkTruth?,
        prediction: BenchmarkPrediction?,
        note: String = ""
    ) {
        self.asset = asset
        self.name = name
        self.truth = truth
        self.prediction = prediction
        self.note = note
    }
}

// MARK: - What a run produces

/// One field of one garment: both answers, and whether they agree.
struct BenchmarkCell: Equatable, Sendable {
    let field: BenchmarkField
    /// The answer key as written, or empty when there was none.
    let truth: String
    /// The classifier's answer, or empty when it gave none.
    let predicted: String
    let match: BenchmarkMatch
}

/// One garment's line: who it is, why it went the way it did, and one cell per
/// `BenchmarkField`, in `BenchmarkField.allCases` order.
struct BenchmarkRow: Equatable, Sendable {
    let asset: String
    /// The answer key's name.
    let name: String
    /// The classifier's own name, or empty when it gave none. Never dropped from
    /// the file: a row that named nothing is a reading of the run, not a gap.
    let predictedName: String
    let note: String
    let cells: [BenchmarkCell]
}

/// The measures a report scores. The five single fields first, then the two
/// ways colours are judged: the garment as a whole, and each family it names,
/// then the two readings of the name: the words it shares with the key, which
/// is scored over words, and whether it follows the naming rubric, which is
/// scored per garment.
enum BenchmarkMeasure: String, CaseIterable, Sendable {
    case category
    case warmth
    case season
    case bodyArea = "body_area"
    case role
    /// Garments whose every answer-key colour family the prediction named.
    case coloursFamilyCoverage = "colours_family_coverage"
    /// Colour families the prediction named, over the ones the key named.
    case coloursFamilyRecall = "colours_family_recall"
    /// Words of the answer key's name the prediction's name carried, over the
    /// words the key named.
    case nameTokens = "name_tokens"
    /// Garments whose predicted name follows the naming rubric: two or three
    /// words, a garment type, and a modifier that is neither a stopword nor a
    /// second type.
    case nameRubric = "name_rubric"
}

/// How often one measure was right.
///
/// One shape covers both kinds of measure because both are a count of answers
/// and a count of hits: a field scores garments, token recall scores colour
/// names and the words of a name. `total` is zero for an empty run, so
/// `accuracy` answers zero rather than dividing by it.
struct BenchmarkScore: Equatable, Sendable {
    let measure: BenchmarkMeasure
    let correct: Int
    let total: Int

    var accuracy: Double {
        total == 0 ? 0 : Double(correct) / Double(total)
    }
}

/// Everything one run produced, ready for the screen and for the file.
struct BenchmarkReport: Equatable, Sendable {
    let rows: [BenchmarkRow]
    /// One per `BenchmarkMeasure`, in `allCases` order.
    let scores: [BenchmarkScore]
    /// Entries the classifier never answered — unavailable, cancelled, or a
    /// garment whose image the harness could not read.
    let unavailable: Int

    func score(_ measure: BenchmarkMeasure) -> BenchmarkScore? {
        scores.first { $0.measure == measure }
    }
}

// MARK: - The comparison

/// The accuracy check the classifier's prompt work is measured against: one
/// prediction per mock garment, compared field by field with the catalogue's
/// ground truth, then written as a CSV.
///
/// Pure on purpose — no image, no model, no bundle, no file — so every rule
/// here is provable from the unit target: which labels are equal, what colour
/// family a name belongs to, how many answers a field's percentage is out of,
/// and how a value is quoted. The device-only half that loads the PNGs and asks
/// the model lives in `ClassifierBenchmarkView`, compiled into Debug alone.
enum ClassifierBenchmark {

    // MARK: One garment

    /// Scores one entry: a cell per field, in `BenchmarkField.allCases` order.
    static func row(for entry: BenchmarkEntry) -> BenchmarkRow {
        let cells = BenchmarkField.allCases.map { field in
            let truth = entry.truth.flatMap { text(for: field, in: $0) }
            let predicted = entry.prediction.flatMap { text(for: field, in: $0) }

            return BenchmarkCell(
                field: field,
                truth: truth ?? "",
                predicted: predicted ?? "",
                match: match(field: field, truth: truth, predicted: predicted)
            )
        }

        return BenchmarkRow(
            asset: entry.asset,
            name: entry.name,
            predictedName: entry.prediction.flatMap { trimmed($0.name) } ?? "",
            note: entry.note,
            cells: cells
        )
    }

    // MARK: The run

    /// Rolls per-garment rows up into per-measure accuracy.
    ///
    /// A cell counts towards its field only when both sides answered: the
    /// percentage is over the garments that could be judged, so a run on a
    /// device without the model reports zero answers rather than zero percent.
    static func report(for entries: [BenchmarkEntry]) -> BenchmarkReport {
        let rows = entries.map { row(for: $0) }

        var scores = BenchmarkField.allCases.map { field -> BenchmarkScore in
            let judged = rows
                .flatMap(\.cells)
                .filter { $0.field == field && $0.match != .notEvaluated }

            return BenchmarkScore(
                measure: measure(for: field),
                correct: judged.filter { $0.match == .match }.count,
                total: judged.count
            )
        }

        // The second reading of colours is over families rather than garments:
        // how many of the families the key named came back at all. A prediction
        // that misses one family on one garment then costs one family instead
        // of the whole row, which is the difference between "it said sand where
        // the key said beige" and "it was wrong about the garment".
        let recall = entries.reduce(into: (matched: 0, expected: 0)) { total, entry in
            guard let truth = entry.truth, let prediction = entry.prediction else { return }
            let expected = self.families(in: truth.colours)
            let predicted = self.families(in: prediction.colours)
            total.matched += expected.intersection(predicted).count
            total.expected += expected.count
        }
        scores.append(
            BenchmarkScore(measure: .coloursFamilyRecall, correct: recall.matched, total: recall.expected)
        )

        // The name is scored on its words rather than as one label: the key says
        // "wool coat" and the model may answer "navy wool coat", and neither
        // wording is a different garment. A row where either side named nothing
        // is left out, so the measure's total is the words that could be judged
        // — an unanswered garment costs it no accuracy, the same rule the
        // fields follow.
        let name = rows.reduce(into: (matched: 0, expected: 0)) { total, row in
            let expected = nameTokens(in: row.name)
            let predicted = Set(nameTokens(in: row.predictedName))
            guard !expected.isEmpty, !predicted.isEmpty else { return }

            total.matched += expected.filter(predicted.contains).count
            total.expected += expected.count
        }
        scores.append(
            BenchmarkScore(measure: .nameTokens, correct: name.matched, total: name.expected)
        )

        // Whether the name follows the rubric is a per-garment question, not a
        // per-word one: a name is either the shape the prompt asked for or it is
        // not. A row the model left unnamed is not evaluated — an unavailable
        // model is a result, not a garment it named badly.
        let rubric = rows.reduce(into: (matched: 0, evaluated: 0)) { total, row in
            guard !row.predictedName.isEmpty else { return }
            total.evaluated += 1
            total.matched += conformsToNameRubric(row.predictedName) ? 1 : 0
        }
        scores.append(
            BenchmarkScore(measure: .nameRubric, correct: rubric.matched, total: rubric.evaluated)
        )

        return BenchmarkReport(
            rows: rows,
            scores: scores,
            unavailable: entries.filter { $0.prediction == nil }.count
        )
    }

    // MARK: Colours

    /// A colour list as names: lowercased, trimmed, one space between words,
    /// split on commas, and each name once.
    ///
    /// Order and case are the things the model gets wrong without being wrong
    /// — "Rust, Sand" and "sand,rust" describe the same garment — so both are
    /// normalised before anything is compared, and the duplicates a doubled
    /// name would otherwise earn are dropped.
    static func tokens(in colours: String) -> [String] {
        var seen = Set<String>()

        return colours
            .split(separator: ",")
            .map { normalised(String($0)) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The families a colours list names, once each: "sand, beige" is one
    /// family, and so is "sand, sabbia".
    static func families(in colours: String) -> Set<String> {
        Set(tokens(in: colours).map { family(for: $0) })
    }

    /// The canonical family a colour name belongs to, or the name itself when
    /// no family knows it.
    ///
    /// The whole name is looked up first, because a compound name is not always
    /// the sum of its words — "ice blue" and "washed black" are in the table
    /// precisely where the plain word would be wrong for the first and right
    /// for the second — and only then does the first word that names a family
    /// decide, which is what lets a modifier nobody listed ("dark navy") still
    /// land somewhere. A name with no family keeps its own text: folding an
    /// unknown word into the nearest family would invent a match.
    static func family(for name: String) -> String {
        let name = normalised(name)
        if let family = colourFamilies[name] { return family }

        for word in name.split(separator: " ") {
            if let family = colourFamilies[String(word)] { return family }
        }

        return name
    }

    /// Every family and the names it answers to, in English and in Italian.
    ///
    /// The answer key is English and the model answers in the language it was
    /// asked in, so "sand" and "sabbia" have to be the same answer; the same
    /// holds for a name the model paraphrases — "tan", "camel" and "cuoio" are
    /// all leather brown, and scoring them apart measured vocabulary, not
    /// accuracy. The order carries no meaning; the names within a family are
    /// grouped to stay readable.
    private static let colourFamilyNames: [(family: String, names: [String])] = [
        ("white", ["white", "off-white", "ivory", "cream", "pearl", "bianco", "panna", "avorio"]),
        ("black", ["black", "washed black", "charcoal", "nero", "antracite"]),
        ("grey", ["grey", "gray", "grigio"]),
        ("brown", ["brown", "dark brown", "tan", "camel", "tortoise", "marrone", "cammello", "cuoio"]),
        ("beige", ["beige", "sand", "nude", "ecru", "sabbia"]),
        ("red", ["red", "burgundy", "wine", "maroon", "rosso", "bordeaux", "vino"]),
        ("orange", ["orange", "rust", "coral", "terracotta", "arancione", "ruggine", "corallo"]),
        ("yellow", ["yellow", "mustard", "lemon", "giallo", "senape"]),
        ("green", ["green", "olive", "khaki", "sage", "verde", "oliva"]),
        (
            "blue",
            [
                "blue", "navy", "indigo", "ice blue", "washed blue", "denim", "teal",
                "blu", "azzurro", "indaco", "celeste",
            ]
        ),
        ("purple", ["purple", "lilac", "violet", "lavender", "viola", "lilla"]),
        ("pink", ["pink", "rose", "fuchsia", "rosa"]),
        ("gold", ["gold", "golden", "oro", "dorato"]),
        ("silver", ["silver", "argento", "metallico"]),
        (
            "multicolour",
            ["multicolour", "multicolor", "fair isle", "patterned", "multicolore"]
        ),
    ]

    /// Name → family, built once from the table above so a lookup is a single
    /// hash instead of a walk over every name per colour per garment.
    private static let colourFamilies: [String: String] = colourFamilyNames.reduce(into: [:]) {
        table, entry in
        for name in entry.names { table[name] = entry.family }
    }

    /// One name's own comparison text: lowercase, no doubled or leading or
    /// trailing space, and nothing else changed.
    private static func normalised(_ name: String) -> String {
        name.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    // MARK: - Names

    /// A garment name as the words that identify it: lowercased, punctuation
    /// dropped, split on whitespace, each word once.
    ///
    /// A name is free text on both sides, so a difference in case or a comma the
    /// model added is not a different garment. Punctuation is dropped rather
    /// than treated as a separator, so "T-shirt" stays one word — scoring it as
    /// two would measure how the answer was typed, not what it said. Duplicates
    /// go for the same reason: a word repeated cannot buy back a word missed.
    static func nameTokens(in name: String) -> [String] {
        var seen = Set<String>()

        return name
            .lowercased()
            .filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { seen.insert($0).inserted }
    }

    /// Does one predicted name read the way the prompt asks for it?
    ///
    /// Three things, all on the same words: two or three of them, at least one a
    /// garment type, and at least one other a modifier — not a stopword, and not
    /// a second type noun, because "coat jacket" names two garments and no
    /// quality of either. Colours and materials need no table: anything that is
    /// not a type and not a stopword is one.
    ///
    /// Pure, and deliberately here rather than in the runner: the rubric is the
    /// thing the prompt work is measured against, so it is a rule the unit
    /// target can argue rather than a decision the screen makes.
    static func conformsToNameRubric(_ name: String) -> Bool {
        let words = nameTokens(in: name)

        guard rubricWordCount.contains(words.count),
              words.contains(where: garmentTypeNouns.contains)
        else { return false }

        return words.contains { !garmentTypeNouns.contains($0) && !nameStopwords.contains($0) }
    }

    /// Two or three words: one names no type, and four is a description rather
    /// than a name.
    private static let rubricWordCount = 2...3

    /// The words that name a garment type, and so anchor a conforming name.
    ///
    /// The answer key and the benchmark's run are both English, so the table is:
    /// a type word is what a catalogue name ends on — coat, jacket, scarf,
    /// sunglasses, earrings — never a colour or a material, which could describe
    /// half a wardrobe. Hyphenated names arrive here as one word because
    /// `nameTokens` drops the punctuation, which is why "t-shirt" is spelled
    /// "tshirt".
    ///
    /// The plural of a type is its own entry: nothing stems these words, and the
    /// answer key and a model both name a pair or a set by its plural — the key
    /// itself says "Stacking Rings" — so a table that only held the singular
    /// would score a correct name as a name with no type in it.
    private static let garmentTypeNouns: Set<String> = [
        "beanie", "belt", "belts", "blazer", "blouse", "boot", "boots", "brogue",
        "brogues", "cap", "caps", "cardigan", "coat", "dress", "earring", "earrings",
        "glasses", "glove", "gloves", "hat", "hoodie", "jacket", "jeans", "jumper",
        "jumpsuit", "leggings", "loafer", "loafers", "necklace", "necklaces", "parka",
        "polo", "pullover", "ring", "rings", "sandal", "sandals", "scarf", "scarves",
        "shirt", "shoes", "shorts", "skirt", "sneaker", "sneakers", "sock", "socks",
        "sunglasses", "sweater", "tee", "top", "trainers", "trench", "trousers",
        "tshirt", "vest", "watch", "watches", "wrap",
    ]

    /// The joining words a name should not spend a word on: they add no
    /// distinguishing quality, so they do not count as the rubric's modifier.
    private static let nameStopwords: Set<String> = [
        "a", "an", "and", "by", "for", "in", "of", "on", "or", "the", "to", "with",
    ]

    // MARK: - CSV

    /// The run as a file: a metadata block, a header, one row per garment, then
    /// a summary block of per-measure accuracy.
    ///
    /// The metadata block opens the file and is closed by a blank line, so a
    /// reader can skip to the table and still see — above every row — which
    /// build, device and question produced the numbers they are comparing.
    ///
    /// The header is built from `BenchmarkField.allCases` and so is every row,
    /// which is what keeps the two aligned — one field added to the enum widens
    /// both. Lines end in `\n`, and a value holding a comma, a quote or a line
    /// break is quoted the way RFC 4180 asks, with an inner quote doubled.
    static func csv(_ report: BenchmarkReport, metadata: BenchmarkMetadata) -> String {
        var lines = ["metadata"]
        lines.append(contentsOf: metadata.rows.map { line([$0.key, $0.value]) })
        lines.append("")
        lines.append(header)

        for row in report.rows {
            // `cells` are one per field in `allCases` order, so the row and the
            // header cannot drift apart without this loop changing too. The two
            // names lead: the key's own, then the model's, empty when it named
            // nothing — a column that vanished would read as a column the run
            // never produced.
            let values = [row.asset, row.name, row.predictedName, row.note] + row.cells.flatMap {
                [$0.truth, $0.predicted, $0.match.rawValue]
            }
            lines.append(line(values))
        }

        lines.append("")
        lines.append("summary")
        lines.append(line(["garments", String(report.rows.count)]))
        lines.append(line(["unavailable", String(report.unavailable)]))
        lines.append(line(["field", "accuracy", "correct", "evaluated"]))
        for score in report.scores {
            lines.append(line([
                score.measure.rawValue,
                percentage(score.accuracy),
                String(score.correct),
                String(score.total),
            ]))
        }

        return lines.map { $0 + "\n" }.joined()
    }

    /// One CSV line, every value quoted where it has to be.
    private static func line(_ values: [String]) -> String {
        values.map { escaped($0) }.joined(separator: ",")
    }

    private static var header: String {
        let stems = ["asset", "name", "name_predicted", "note"] + BenchmarkField.allCases.flatMap {
            ["\($0.rawValue)_truth", "\($0.rawValue)_predicted", "\($0.rawValue)_match"]
        }
        return line(stems)
    }

    /// `84.6%` — one decimal, always the same one, because the decimal point is
    /// the file's alone and a locale that writes a comma would break the column
    /// it sits in.
    private static func percentage(_ accuracy: Double) -> String {
        String(format: "%.1f%%", accuracy * 100)
    }

    /// RFC 4180's rule: only a value that needs quoting gets it, and its own
    /// quotes are doubled inside.
    private static func escaped(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    // MARK: - Reading a field

    /// One field's answer, as it is compared and written.
    ///
    /// `nil` means nobody stated it: the catalogue left the field out, or the
    /// colours list held no name. Whitespace around a label is not an answer of
    /// its own, so it is trimmed away here.
    private static func text(for field: BenchmarkField, in truth: BenchmarkTruth) -> String? {
        switch field {
        case .category: trimmed(truth.category)
        case .warmth: trimmed(truth.warmth)
        case .season: truth.season.flatMap(trimmed)
        case .bodyArea: truth.bodyArea.flatMap(trimmed)
        case .role: truth.role.flatMap(trimmed)
        case .colours: canonical(truth.colours)
        }
    }

    private static func text(for field: BenchmarkField, in prediction: BenchmarkPrediction) -> String? {
        switch field {
        case .category: trimmed(prediction.category)
        case .warmth: trimmed(prediction.warmth)
        case .season: prediction.season.flatMap(trimmed)
        case .bodyArea: prediction.bodyArea.flatMap(trimmed)
        case .role: prediction.role.flatMap(trimmed)
        case .colours: canonical(prediction.colours)
        }
    }

    private static func trimmed(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The colours list as the file and the screen show it: normalised names,
    /// in the order the answer gave them, one separator.
    private static func canonical(_ colours: String) -> String? {
        let names = tokens(in: colours)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private static func match(
        field: BenchmarkField,
        truth: String?,
        predicted: String?
    ) -> BenchmarkMatch {
        guard let truth, let predicted else { return .notEvaluated }

        // The answer key's labels are the app's own raw values, so a difference
        // in case or surrounding space is the harness's problem, not the
        // classifier's: it is normalised away rather than scored as a miss.
        if field == .colours {
            // Every family the key names has to be covered, and extra names in
            // the prediction cost nothing: a garment the model described with
            // more words than the catalogue used is not a garment it got wrong.
            return families(in: predicted).isSuperset(of: families(in: truth)) ? .match : .mismatch
        }
        return truth.lowercased() == predicted.lowercased() ? .match : .mismatch
    }

    private static func measure(for field: BenchmarkField) -> BenchmarkMeasure {
        switch field {
        case .category: .category
        case .warmth: .warmth
        case .season: .season
        case .bodyArea: .bodyArea
        case .role: .role
        // The row's own colours cell asks the garment-wide question — was every
        // family covered — so its measure is the coverage one; the looser
        // reading is `coloursFamilyRecall`, scored over families rather than
        // garments.
        case .colours: .coloursFamilyCoverage
        }
    }
}
