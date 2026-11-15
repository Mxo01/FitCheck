import Foundation
import SwiftData
import Testing
@testable import FitCheck

// MARK: - The languages

/// The two catalogs the app ships, built as a known pair rather than by asking
/// the system which languages Apple Intelligence speaks: a label test that
/// inherited the device's answer would pass in London and fail in Milan while
/// the branch was right in both.
private let english = Localization.english
private let italian = Localization(code: "it", modelLanguage: "it")

// MARK: - Fixtures

/// One enum case: its stored value, the identity a list iterates on, and its
/// label in both languages.
///
/// Internal rather than private because a `@Test` takes a `LabelTable` as its
/// parameter, and a test method may not expose a file-private type.
struct CaseRow: Sendable, CustomStringConvertible {
    let rawValue: String
    let identity: String
    let english: String
    let italian: String

    var description: String { rawValue }

    /// Whether the stored value is written as an identifier — `upperBody`,
    /// `all_season` — instead of the words a person reads.
    ///
    /// That is the shape a lookup which missed the catalog leaves on screen:
    /// the key comes back raw. Every raw value in the five enums today is an
    /// English phrase, so an English label matching it is the correct answer
    /// rather than a leak, and the check that catches a leaked key only has
    /// teeth for the values that are not.
    var rawValueIsAnIdentifier: Bool {
        guard !rawValue.contains(where: \.isWhitespace) else { return false }
        return rawValue.contains("_") || rawValue.dropFirst().contains(where: \.isUppercase)
    }
}

/// One of the labelled enums, every case read in both languages.
///
/// Internal for the same reason as `CaseRow`: it is a `@Test` parameter.
struct LabelTable: Sendable, CustomStringConvertible {
    let name: String
    let rows: [CaseRow]

    /// Whether the catalog translates this enum at all. Every one of the five
    /// is translated today; an enum added without a translation is a row with
    /// this turned off, rather than an assertion quietly deleted.
    var translated: Bool = true

    var description: String { name }

    var identities: [String] { rows.map(\.identity) }
    var english: [String] { rows.map(\.english) }
    var italian: [String] { rows.map(\.italian) }
}

/// Every case of one enum, read for its identity and for its label in both
/// languages.
private func labelTable<E>(
    _ name: String,
    _ type: E.Type,
    translated: Bool = true
) -> LabelTable
where E: CaseIterable & Identifiable & LocalizedLabel & RawRepresentable,
      E.RawValue == String,
      E.ID == String {
    LabelTable(
        name: name,
        rows: E.allCases.map { testCase in
            CaseRow(
                rawValue: testCase.rawValue,
                identity: testCase.id,
                english: testCase.localizedLabel(english),
                italian: testCase.localizedLabel(italian)
            )
        },
        translated: translated
    )
}

/// All five labelled enums, so a case added to any of them reaches these
/// assertions without this file being edited.
private let labelTables = [
    labelTable("ClothingCategory", ClothingCategory.self),
    labelTable("Warmth", Warmth.self),
    labelTable("Season", Season.self),
    labelTable("BodyArea", BodyArea.self),
    labelTable("GarmentRole", GarmentRole.self),
]

// MARK: - Reading a caption's date

/// The day of the month as a language writes it.
///
/// Read from `DateFormatter` rather than from `Date.FormatStyle`, so the
/// expectation comes from Foundation's locale data and not from the code under
/// test: the promise is that the caption follows the language, not that it
/// calls one particular API.
private func dayNumber(of date: Date, in language: Localization) -> String {
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.dateFormat = "d"
    return formatter.string(from: date)
}

/// A month's short name in a language, reduced to letters so a trailing
/// abbreviation period or a capital is not mistaken for the wrong word.
private func shortMonthName(of date: Date, in language: Localization) -> String {
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.dateFormat = "MMM"
    return formatter.string(from: date).filter(\.isLetter).lowercased()
}

/// The letters of a label, lowercased, for the month check above.
private func letters(of text: String) -> String {
    text.filter(\.isLetter).lowercased()
}

/// A caption's own date: the day and the language's short month name, both
/// present in the line.
private func carriesItsDate(_ label: String, _ date: Date, in language: Localization) -> Bool {
    label.contains(dayNumber(of: date, in: language))
        && letters(of: label).contains(shortMonthName(of: date, in: language))
}

// MARK: - The suite

/// What a label promises the screen: every stored value says something, says
/// its own thing, and says it in the language the interface is in — and the two
/// models that build a caption out of those labels keep every fact they carry.
///
/// The wording is the catalog's business and is never pinned here.
@Suite("Model labels")
struct ModelLabelTests {

    /// Builds an in-memory container so the models get a real persistent id,
    /// the same way the `ClothingItem` suite does.
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClothingItem.self, Outfit.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    // MARK: Every case, both languages

    /// A blank label is a blank row in a picker or a caption with a gap in it,
    /// and the wearer never learns which garment attribute went missing.
    @Test("Every case says something in both languages", arguments: labelTables)
    func everyCaseSpeaksBothLanguages(table: LabelTable) {
        let testSubject = table

        #expect(!testSubject.rows.isEmpty)
        for row in testSubject.rows {
            #expect(!row.english.isEmpty, "\(testSubject): \(row) has no English label")
            #expect(!row.italian.isEmpty, "\(testSubject): \(row) has no Italian label")
        }
    }

    /// A lookup that misses comes back as the key itself, which is exactly the
    /// raw value the case stores — so a label equal to an identifier-shaped raw
    /// value is a catalog that did not answer.
    @Test("No label is a key the catalog failed to resolve", arguments: labelTables)
    func labelsAreNotRawKeys(table: LabelTable) {
        let testSubject = table.rows.filter(\.rawValueIsAnIdentifier)

        for row in testSubject {
            #expect(row.english != row.rawValue, "\(table): \(row) answered with its key")
            #expect(row.italian != row.rawValue, "\(table): \(row) answered with its key")
        }
    }

    /// `ForEach` keys a picker's rows on `id`, and a duplicate is the quietest
    /// bug in the app: nothing fails and nothing warns — SwiftUI draws a single
    /// row and the second choice becomes unselectable. The same guard the
    /// appearance and style pickers carry, applied to the five enums a garment's
    /// attributes are chosen from.
    @Test("Every case of every enum has its own identity", arguments: labelTables)
    func everyCaseHasItsOwnIdentity(table: LabelTable) {
        let testSubject = table.identities

        #expect(!testSubject.isEmpty)
        #expect(testSubject.allSatisfy { !$0.isEmpty })
        #expect(
            Set(testSubject).count == testSubject.count,
            "\(table): two cases share an identity, so a picker would draw one of them"
        )
    }

    /// Two cases sharing a label would draw two picker rows nobody can tell
    /// apart, and a caption could not say which one the garment holds.
    @Test("No two cases share a label, in either language", arguments: labelTables)
    func labelsAreUniquePerCase(table: LabelTable) {
        let testSubject = table

        #expect(
            Set(testSubject.english).count == testSubject.english.count,
            "\(testSubject): two cases read alike in English"
        )
        #expect(
            Set(testSubject.italian).count == testSubject.italian.count,
            "\(testSubject): two cases read alike in Italian"
        )
    }

    /// A `Models` table that failed to load answers with the English keys, so
    /// an Italian wearer would read an English closet and nothing would say the
    /// translation was missing.
    @Test("The Italian catalog answers differently from the English one", arguments: labelTables)
    func translatedTablesAnswerDifferently(table: LabelTable) {
        let testSubject = table
        let sameAnswers = Set(testSubject.italian) == Set(testSubject.english)

        if testSubject.translated {
            #expect(
                !sameAnswers,
                "\(testSubject): the Italian Models table answered with the English keys"
            )
        } else {
            // A row marked untranslated has to be one: the flag is a claim on
            // the record, and a translation that later lands leaves it lying.
            #expect(
                sameAnswers,
                "\(testSubject): declared untranslated, but the Italian answers differ"
            )
        }
    }

    // MARK: ClothingItem

    /// The detail sheet's own copy: a garment with no wear history has to say
    /// so, in whichever language the interface is in.
    @Test("A garment never worn says so in both languages")
    func neverWornSpeaksBothLanguages() {
        let testSubject = ClothingItem(name: "Wool Coat", category: .outerwear, warmth: .heavy)

        let neverEnglish = testSubject.lastWornLabel(english)
        let neverItalian = testSubject.lastWornLabel(italian)

        #expect(!neverEnglish.isEmpty)
        #expect(!neverItalian.isEmpty)
        #expect(
            neverEnglish != neverItalian,
            "the Italian catalog answered the never-worn copy in English"
        )
    }

    /// Which day a wear falls on is a calendar question, so both languages must
    /// agree that today is today — and each must have its own word for it.
    @Test("A garment worn today says so in both languages")
    func wornTodaySpeaksBothLanguages() {
        let testSubject = ClothingItem(
            name: "White Tee", category: .tops, warmth: .light, lastWornDate: .now
        )

        let todayEnglish = testSubject.lastWornLabel(english)
        let todayItalian = testSubject.lastWornLabel(italian)

        #expect(!todayEnglish.isEmpty)
        #expect(!todayItalian.isEmpty)
        #expect(
            todayEnglish != todayItalian,
            "the Italian catalog answered the worn-today copy in English"
        )
    }

    /// The wear badge on the detail sheet: the count is a catalog argument, so
    /// a language that inflects writes its own word for it — but the number
    /// always reaches the reader, in either language.
    @Test("The wear badge carries the count in both languages", arguments: [0, 1, 6])
    func wornBadgeCarriesTheCount(wornCount: Int) {
        let testSubject = ClothingItem(
            name: "Wool Coat", category: .outerwear, warmth: .heavy, wornCount: wornCount
        )

        let badgeEnglish = testSubject.wornLabel(english)
        let badgeItalian = testSubject.wornLabel(italian)

        #expect(!badgeEnglish.isEmpty)
        #expect(!badgeItalian.isEmpty)
        #expect(
            badgeEnglish.contains("\(wornCount)"),
            "English badge lost the count of \(wornCount)"
        )
        #expect(
            badgeItalian.contains("\(wornCount)"),
            "Italian badge lost the count of \(wornCount)"
        )
        #expect(
            badgeEnglish != badgeItalian,
            "the Italian catalog answered the wear badge in English"
        )
    }

    /// The closet row's subtitle names the garment's category, and it has to be
    /// the same word the picker and the detail sheet use.
    @Test("The closet subtitle carries the category's own label")
    func metaLabelCarriesTheCategory() {
        let testSubject = ClothingItem(name: "Wool Coat", category: .outerwear, warmth: .heavy)

        for language in [english, italian] {
            let label = testSubject.metaLabel(language)

            #expect(!label.isEmpty, "\(language.code): a fresh garment has no subtitle")
            #expect(
                label.contains(testSubject.category.localizedLabel(language)),
                "\(language.code): the subtitle dropped its category"
            )
        }
    }

    // MARK: Outfit

    /// A saved look's caption is the only place it says when it was saved and
    /// in what conditions, so both facts have to survive into the line.
    @Test("A saved look's caption carries its date and the conditions it recorded")
    func outfitCaptionCarriesItsDateAndConditions() throws {
        let context = try makeContext()
        let saved = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 30, hour: 9))
        )
        let conditions = "14°C overcast"
        let outfit = Outfit(name: "Cold Walk", createdAt: saved, weatherSummary: conditions)
        context.insert(outfit)
        let testSubject = outfit

        for language in [english, italian] {
            let label = testSubject.metaLabel(language)

            #expect(!label.isEmpty)
            #expect(
                carriesItsDate(label, saved, in: language),
                "\(language.code): the caption dropped the day the look was saved"
            )
            #expect(
                label.contains(conditions),
                "\(language.code): the caption dropped the conditions the look recorded"
            )
        }
    }

    /// A look saved without a forecast still has to say when it was saved,
    /// rather than trailing off after a separator.
    @Test("A look saved without conditions still shows its date")
    func outfitCaptionWithoutConditionsStillHasADate() throws {
        let context = try makeContext()
        let saved = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 30, hour: 9))
        )
        let outfit = Outfit(name: "Cold Walk", createdAt: saved)
        context.insert(outfit)
        let testSubject = outfit

        for language in [english, italian] {
            let label = testSubject.metaLabel(language)

            #expect(!label.isEmpty, "\(language.code): a look with no forecast has no caption")
            #expect(
                carriesItsDate(label, saved, in: language),
                "\(language.code): the caption dropped the day the look was saved"
            )
        }
    }
}
