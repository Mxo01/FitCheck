import Testing
import Foundation
@testable import FitCheck

// MARK: - Fixtures

/// One row of the resolution table: the setting, the device's order, the
/// catalogs on the shelf, and the code that has to come out.
///
/// Internal rather than private because a `@Test` takes one as its parameter,
/// and a test method may not expose a file-private type.
struct ResolutionReading: Sendable, CustomStringConvertible {
    let name: String
    let choice: AppLanguage
    let preferred: [String]
    /// The catalogs the app carries. The default is the real list, so a row
    /// only narrows it when the case is about a language that does not ship.
    var shipped: [String] = LanguageResolution.shipped
    let expected: String

    var description: String { name }
}

/// The whole rule, in one table: what a setting does against each device, and
/// the two ways an override the app cannot honour can end.
private let resolutionReadings = [
    ResolutionReading(
        name: "a concrete choice wins over a device that says otherwise",
        choice: .italian,
        preferred: ["en-US", "en-GB"],
        expected: "it"
    ),
    ResolutionReading(
        name: "and the other way round, so neither case is special",
        choice: .english,
        preferred: ["it-IT"],
        expected: "en"
    ),
    ResolutionReading(
        name: "the device decides when the setting defers, and it prefers Italian",
        choice: .system,
        preferred: ["it-IT"],
        expected: "it"
    ),
    ResolutionReading(
        name: "a device language the app does not speak falls to English",
        choice: .system,
        preferred: ["fr-FR"],
        expected: "en"
    ),
    ResolutionReading(
        name: "the first preferred language the app carries wins, not the first one",
        choice: .system,
        preferred: ["fr-FR", "it-IT", "en-US"],
        expected: "it"
    ),
    ResolutionReading(
        name: "an override the app has no catalog for falls through to the device",
        choice: .english,
        preferred: ["it-CH"],
        shipped: ["it"],
        expected: "it"
    ),
    ResolutionReading(
        name: "and only then to English, when the device offers nothing either",
        choice: .english,
        preferred: ["fr-FR"],
        shipped: ["it"],
        expected: "en"
    ),
]

/// The identifiers a device can report for the one interface language: a bare
/// code, a hyphen region, an underscore region. The rule compares the language
/// and lets the region stay the catalog's business.
private let italianIdentifiers = ["it", "it-IT", "it_CH"]

/// A value built from a code alone: no device, no bundle lookup of its own, no
/// model probe. `modelLanguage` is repeated so the pair stays coherent; the
/// model's answer language is a different file's subject.
private func makeLocalization(code: String) -> Localization {
    Localization(code: code, modelLanguage: code)
}

/// One row of the picker: a choice, and whether the catalogs spell it
/// differently in each language.
///
/// The two overriding choices are copy and carry a translation; a language
/// naming itself reads the same everywhere, which is the one row where an
/// equal pair is the correct answer rather than a broken lookup.
///
/// Internal rather than private because a `@Test` takes one as its parameter,
/// and a test method may not expose a file-private type.
struct LabelReading: Sendable, CustomStringConvertible {
    let name: String
    let choice: AppLanguage
    let translated: Bool

    var description: String { name }
}

/// The picker's three rows, read from the catalogs in both shipped languages.
private let labelReadings = [
    LabelReading(
        name: "the deferring choice is copy, so it is translated",
        choice: .system,
        translated: true
    ),
    LabelReading(
        name: "the name of English is copy, so it is translated too",
        choice: .english,
        translated: true
    ),
    LabelReading(
        name: "a language names itself, so it reads the same in both",
        choice: .italian,
        translated: false
    ),
]

/// One row of Settings that the picker draws with `ForEach`: the enum's name and
/// the identities its cases report, in the order the picker shows them.
///
/// The identities are taken from `allCases` here rather than inside the test so
/// the table above and the two enums stay one list: a case added to either
/// enum reaches the assertion without this file being edited.
///
/// Internal rather than private because a `@Test` takes one as its parameter.
struct PickerIdentityList: Sendable, CustomStringConvertible {
    let name: String
    let ids: [String]

    var description: String { name }
}

private let pickerIdentityLists = [
    PickerIdentityList(
        name: "the appearance picker",
        ids: UserSettings.Appearance.allCases.map(\.id)
    ),
    PickerIdentityList(
        name: "the style picker",
        ids: UserSettings.Style.allCases.map(\.id)
    ),
]

/// A defaults domain of this test only.
///
/// The suite name carries a UUID so two tests running side by side cannot
/// collide, and it is never `.standard`: the simulator's own settings would
/// otherwise decide the outcome, and a test that wrote there would decide
/// someone else's.
private func makeScratchDefaults() -> UserDefaults {
    let suite = "FitCheckTests.Language.\(UUID().uuidString)"
    return UserDefaults(suiteName: suite)!
}

// MARK: - The rule and the value it feeds

/// Which catalog code the interface speaks, and the value that carries it.
///
/// `LanguageResolution` is pure, so the whole table is asserted here without a
/// device, a launched app or a preference file.
@Suite("Language resolution")
struct LanguageResolutionTests {

    /// The catalog the shared copy lives in. Spelled once: the resolution is
    /// only worth anything if the lookup below reads the same table the app
    /// reads its labels from.
    private static let commonTable = "Common"

    @Test("The setting and the device resolve to one shipped code", arguments: resolutionReadings)
    func resolvesTheTable(reading: ResolutionReading) {
        let testSubject = LanguageResolution.self

        let resolved = testSubject.code(
            override: reading.choice,
            preferred: reading.preferred,
            shipped: reading.shipped
        )

        #expect(resolved == reading.expected)
    }

    /// Matching is on the language code, not on the whole identifier: `it`,
    /// `it-IT` and `it_CH` are the same interface language.
    @Test("Only the language code decides, so the region is ignored", arguments: italianIdentifiers)
    func regionIsIgnored(identifier: String) {
        let testSubject = LanguageResolution.self

        let resolved = testSubject.code(
            override: .system,
            preferred: [identifier],
            shipped: LanguageResolution.shipped
        )

        #expect(resolved == "it")
    }

    /// The app root passes the setting and nothing else, so the code the rule
    /// decides has to arrive on the value every view reads its copy from.
    ///
    /// The model check is a closure precisely so this can be asserted off the
    /// device; what it answers is the other shard's subject, so it is stubbed.
    @Test("The setting reaches the value that carries it")
    func resolutionReachesTheValue() {
        let testSubject = Localization(
            resolving: .system,
            preferred: ["it-CH"],
            modelSupports: { _ in true }
        )

        #expect(testSubject.code == "it")
        #expect(testSubject.locale.identifier == "it")
    }

    @Test("Every shipped code is the locale the value exposes", arguments: LanguageResolution.shipped)
    func localeIsTheShippedCode(code: String) {
        let testSubject = makeLocalization(code: code)

        #expect(testSubject.code == code)
        #expect(testSubject.locale.identifier == code)
    }

    @Test("The value reads the catalog of its own language")
    func bundleIsTheLanguageCatalog() {
        let testSubject = makeLocalization(code: "it")

        #expect(testSubject.bundle.bundleURL.lastPathComponent == "it.lproj")
    }

    /// A code the app carries no catalog for still has to answer: `.main`
    /// gives the source text back instead of returning nothing, which is what
    /// keeps a stray code a visible English string rather than a blank screen.
    @Test("A code with no catalog answers from the main bundle")
    func missingCatalogFallsBackToMain() {
        let testSubject = makeLocalization(code: "fr")

        #expect(testSubject.bundle === Bundle.main)
    }

    /// The point of the lookup: one known key comes back differently in the two
    /// languages. The wording itself is not pinned — a copy edit in the catalog
    /// is not a regression — but the two answers being the same would mean the
    /// table was not read from the language's own bundle at all.
    @Test("The Common table answers in the value's language")
    func commonTableAnswersInTheValueLanguage() {
        let english = makeLocalization(code: "en").string("Style Me", table: Self.commonTable)
        let italian = makeLocalization(code: "it").string("Style Me", table: Self.commonTable)

        #expect(!english.isEmpty)
        #expect(!italian.isEmpty)
        #expect(italian != english, "it and en answered alike, so the lookup ignored the language")
    }
}

// MARK: - The stored choice

/// The row in Settings: `.system` until the wearer picks a language, and the
/// pick survives a relaunch through a fresh instance on the same defaults.
@MainActor
@Suite("Language setting")
struct LanguageSettingTests {

    /// The key `UserSettings` reads, spelled here because its own `Key` enum is
    /// private: planting a value the initialiser has to reject means writing
    /// under the key it reads.
    private enum StoredKey {
        static let language = "settings.language"
    }

    /// A language the app has no case for, which is the shape of a value left
    /// behind by a renamed or removed choice.
    private static let unrecognisedValue = "de"

    @Test("A first launch follows the device")
    func untouchedDomainFollowsTheDevice() {
        let testSubject = UserSettings(defaults: makeScratchDefaults())

        #expect(testSubject.language == .system)
    }

    @Test("A chosen language round-trips", arguments: [AppLanguage.italian, AppLanguage.english])
    func chosenLanguageRoundTrips(language: AppLanguage) {
        let defaults = makeScratchDefaults()
        let testSubject = UserSettings(defaults: defaults)

        testSubject.language = language

        let reopened = UserSettings(defaults: defaults)
        #expect(reopened.language == language)
    }

    /// Reading a stale value must fall back, not trap: the initialiser is the
    /// only place a stored string becomes a case, so a force-unwrap there would
    /// crash on launch rather than on a tap.
    @Test("A stored language that names no case falls back to the system")
    func unrecognisedLanguageFallsBack() {
        let defaults = makeScratchDefaults()
        defaults.set(Self.unrecognisedValue, forKey: StoredKey.language)

        let testSubject = UserSettings(defaults: defaults)

        #expect(testSubject.language == .system)
    }

    // MARK: The words the row shows

    /// The picker draws every entry from the catalog in the language on
    /// screen: the wording itself is the catalog's business, so nothing here
    /// pins it — what is asserted is that the label followed the language
    /// rather than being written into the case.
    @Test("The picker shows the catalog's word for a language", arguments: labelReadings)
    func labelComesFromTheCatalog(reading: LabelReading) {
        let english = reading.choice.label(makeLocalization(code: "en"))
        let italian = reading.choice.label(makeLocalization(code: "it"))

        #expect(!english.isEmpty)
        #expect(!italian.isEmpty)
        if reading.translated {
            #expect(italian != english, "the Italian catalog answered with the English word")
        } else {
            #expect(italian == english, "a language's own name should read the same in both catalogs")
        }
    }

    /// The picker's identity is the value the choice stores, so a rebuild of
    /// the list keeps the selection and a rename is a different row rather
    /// than a reused one.
    @Test("A choice is identified by the value it stores", arguments: AppLanguage.allCases)
    func choiceIsIdentifiedByItsStoredValue(choice: AppLanguage) {
        let testSubject = choice

        #expect(testSubject.id == testSubject.rawValue)
    }

    /// The appearance and style rows are drawn by `ForEach` over `allCases`,
    /// which keys on `id`. Two cases sharing one would not fail and would not
    /// warn: SwiftUI draws a single row and the second choice becomes
    /// unselectable, so the duplicate is the thing worth catching.
    @Test("Every row of a picker has its own identity", arguments: pickerIdentityLists)
    func pickerRowsHaveDistinctIdentities(reading: PickerIdentityList) {
        let testSubject = reading.ids

        #expect(!testSubject.isEmpty)
        #expect(testSubject.allSatisfy { !$0.isEmpty })
        #expect(
            Set(testSubject).count == testSubject.count,
            "two rows share an identity, so the picker would draw one of them"
        )
    }
}
