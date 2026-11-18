import Foundation
import SwiftData
import Testing
@testable import FitCheck

// MARK: - Fixtures

private enum ImportFixture {
    static let appName = "Fit Check"
    static let formatVersion = 2
    static let legacyVersion = 1
    static let unknownVersion = 3
    static let staging = "FitCheckExport-0A1B2C3D-4E5F-4607-8899-AABBCCDDEEFF"
    static let indexName = "index.json"
    static let cutOutName = "001_wool_coat.png"
    static let captureName = "002_silk_scarf.jpg"
    static let mysteryName = "003_mystery.img"
    static let absentName = "004_absent.png"
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x02])
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
    /// Neither signature: a format no image field can hold.
    static let mystery = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])
    static let name = "Wool Coat"
    static let category = ClothingCategory.outerwear
    static let warmth = Warmth.heavy
    static let colours = "Charcoal"
    static let wornCount = 4
    static let wornDate = Date(timeIntervalSince1970: 1_700_000_000)
    static let unknownSeason = "Monsoon"
    static let unknownCover = "Elbow"
    static let unknownRole = "Statement"
}

/// Why an entry cannot become a garment: each one a value the app has no case
/// for, and each one enough to skip that garment alone.
///
/// Internal rather than private because a `@Test` takes one as its parameter.
enum InvalidEntry: String, CaseIterable, Sendable, CustomStringConvertible {
    case missingName
    case blankName
    case unknownCategory
    case unknownWarmth

    var description: String {
        switch self {
        case .missingName: "a garment with no name"
        case .blankName: "a garment whose name is only spaces"
        case .unknownCategory: "a category the app cannot name"
        case .unknownWarmth: "a warmth the app cannot name"
        }
    }

    var fields: [String: Any] {
        let category = ClothingCategory.tops.label
        let warmth = Warmth.light.label
        switch self {
        case .missingName: return ["category": category, "warmth": warmth]
        case .blankName: return ["name": "   ", "category": category, "warmth": warmth]
        case .unknownCategory: return ["name": ImportFixture.name, "category": "Costume", "warmth": warmth]
        case .unknownWarmth: return ["name": ImportFixture.name, "category": category, "warmth": "Freezing"]
        }
    }
}

/// What the archive does with a garment's photo: nothing in the index, a name
/// with no file behind it, or bytes in a format neither image field holds.
///
/// Internal rather than private because a `@Test` takes one as its parameter.
enum ImageProblem: String, Sendable, CustomStringConvertible {
    case absent
    case missingFile
    case unreadableFormat

    var description: String {
        switch self {
        case .absent: "an index that never names a photo"
        case .missingFile: "a file the archive does not contain"
        case .unreadableFormat: "bytes in neither PNG nor JPEG"
        }
    }

    var imageName: String? {
        switch self {
        case .absent: nil
        case .missingFile: ImportFixture.absentName
        case .unreadableFormat: ImportFixture.mysteryName
        }
    }

    var files: [String: Data] {
        switch self {
        case .absent, .missingFile: [:]
        case .unreadableFormat: [ImportFixture.mysteryName: ImportFixture.mystery]
        }
    }
}

/// An index the reader must refuse, and the reason it names.
///
/// Internal rather than private because a `@Test` takes one as its parameter.
struct IndexFailure: Sendable, CustomStringConvertible {
    let name: String
    let payload: Data
    let expected: ClosetImportError

    var description: String { name }
}

// MARK: - The importer

/// The archive's format is a promise made in Settings, so the import is checked
/// by exporting a real closet, reading the archive back and applying the plan to
/// a real in-memory store: every field, both image kinds, and the counts the
/// toast reads out. The rules that need no store — what a duplicate is, what an
/// unknown label becomes — are stated on the index alone.
@MainActor
@Suite("Closet import")
struct ClosetImporterTests {

    // MARK: - Helpers

    /// A real in-memory container: SwiftData's own insert and fetch are part of
    /// what `apply` promises, so they are not faked.
    private func makeContext() throws -> ModelContext {
        try ModelContext(
            ModelContainer(
                for: ClothingItem.self, Outfit.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
        )
    }

    /// `index.json` as the exporter writes it. A field that is never set is
    /// absent from the document, which is how an older index and a hand-edited
    /// one both lose it.
    private func index(
        version: Int = ImportFixture.formatVersion,
        app: String = ImportFixture.appName,
        garments: [[String: Any]]
    ) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: ["app": app, "version": version, "garments": garments],
            options: [.sortedKeys]
        )
    }

    private func entry(
        name: String? = ImportFixture.name,
        category: String? = ImportFixture.category.label,
        warmth: String? = ImportFixture.warmth.label,
        season: String? = nil,
        covers: String? = nil,
        role: String? = nil,
        colours: String? = nil,
        wornCount: Int? = nil,
        lastWorn: String? = nil,
        image: String? = nil
    ) -> [String: Any] {
        var fields: [String: Any] = [:]
        if let name { fields["name"] = name }
        if let category { fields["category"] = category }
        if let warmth { fields["warmth"] = warmth }
        if let season { fields["season"] = season }
        if let covers { fields["covers"] = covers }
        if let role { fields["role"] = role }
        if let colours { fields["colours"] = colours }
        if let wornCount { fields["wornCount"] = wornCount }
        if let lastWorn { fields["lastWorn"] = lastWorn }
        if let image { fields["image"] = image }
        return fields
    }

    /// The parsing half, fed the index and the archive's files directly, so the
    /// mapping rules are stated without an archive around them.
    private func plan(
        _ garments: [[String: Any]],
        files: [String: Data] = [:],
        existing: [ClosetGarmentKey] = [],
        version: Int = ImportFixture.formatVersion
    ) throws -> ClosetImportPlan {
        try ClosetImporter.plan(
            index: try index(version: version, garments: garments),
            files: files,
            existing: existing
        )
    }

    /// A hand-built archive: the index and the images, under the staging folder
    /// the exporter zips.
    private func archive(_ files: [String: Data]) -> Data {
        ZipFixture(entries: files.map { name, data in
            ZipFixture.Entry(name: "\(ImportFixture.staging)/\(name)", payload: data)
        }).bytes()
    }

    // MARK: - The round trip

    @Test("An export imports back with every field and both image kinds intact")
    func exportRoundTrip() async throws {
        let coat = ClothingItem(
            name: ImportFixture.name,
            category: ImportFixture.category,
            warmth: ImportFixture.warmth,
            season: .winter,
            bodyArea: .upperBody,
            role: .layer,
            colours: ImportFixture.colours,
            imageData: ImportFixture.png,
            wornCount: ImportFixture.wornCount,
            lastWornDate: ImportFixture.wornDate
        )
        let scarf = ClothingItem(
            name: "Silk Scarf",
            category: .scarves,
            warmth: .light,
            originalImageData: ImportFixture.jpeg
        )
        let data = try Data(contentsOf: try await ClosetExporter.export(items: [coat, scarf]))
        let context = try makeContext()
        let testSubject = ClosetImporter.self

        let imported = try testSubject.plan(archive: data, existing: [])
        #expect(imported.summary == ClosetImportSummary(
            imported: 2,
            skippedDuplicates: 0,
            skippedInvalid: 0
        ))

        let summary = try testSubject.apply(imported, to: context)
        #expect(summary == imported.summary)

        let stored = try context.fetch(FetchDescriptor<ClothingItem>())
        let storedCoat = try #require(stored.first { $0.name == ImportFixture.name })
        #expect(storedCoat.category == ImportFixture.category)
        #expect(storedCoat.warmth == ImportFixture.warmth)
        #expect(storedCoat.season == .winter)
        #expect(storedCoat.bodyArea == .upperBody)
        #expect(storedCoat.role == .layer)
        #expect(storedCoat.colours == ImportFixture.colours)
        #expect(storedCoat.wornCount == ImportFixture.wornCount)
        #expect(storedCoat.lastWornDate == ImportFixture.wornDate)
        #expect(storedCoat.imageData == ImportFixture.png)
        #expect(storedCoat.originalImageData == nil)

        let storedScarf = try #require(stored.first { $0.name == "Silk Scarf" })
        #expect(storedScarf.category == .scarves)
        #expect(storedScarf.warmth == .light)
        #expect(storedScarf.imageData == nil)
        #expect(storedScarf.originalImageData == ImportFixture.jpeg)
    }

    @Test("An index version 1 imports, leaving the fields it never carried unset")
    func legacyIndexImports() throws {
        let testSubject = try plan(
            [entry(colours: ImportFixture.colours, wornCount: ImportFixture.wornCount)],
            version: ImportFixture.legacyVersion
        )

        let imported = try #require(testSubject.garments.first)
        #expect(imported.name == ImportFixture.name)
        #expect(imported.category == ImportFixture.category)
        #expect(imported.warmth == ImportFixture.warmth)
        #expect(imported.season == nil)
        #expect(imported.bodyArea == nil)
        #expect(imported.role == nil)
        #expect(imported.colours == ImportFixture.colours)
        #expect(imported.wornCount == ImportFixture.wornCount)
    }

    // MARK: - The archive

    @Test("Entries the exporter nests under its staging folder are found by their leaf name")
    func nestedEntriesAreFoundByLeafName() throws {
        let data = try archive([
            ImportFixture.indexName: index(garments: [entry(image: ImportFixture.cutOutName)]),
            ImportFixture.cutOutName: ImportFixture.png,
        ])

        let testSubject = try ClosetImporter.plan(archive: data, existing: [])

        let imported = try #require(testSubject.garments.first)
        #expect(imported.imageData == ImportFixture.png)
        #expect(imported.originalImageData == nil)
    }

    @Test("A zip that carries no index is not a closet archive")
    func archiveWithoutIndexIsRefused() throws {
        let data = archive(["readme.txt": Data("hello".utf8)])
        let testSubject = ClosetImporter.self

        #expect(throws: ClosetImportError.unreadableArchive) {
            try testSubject.plan(archive: data, existing: [])
        }
    }

    /// The archive fails before anything is inserted, so a damaged file cannot
    /// leave a half-imported closet behind.
    @Test("A file that is not a closet archive fails and leaves the closet untouched")
    func foreignArchiveChangesNothing() throws {
        let context = try makeContext()
        context.insert(ClothingItem(name: "Kept", category: .tops, warmth: .light))
        try context.save()

        let testSubject = ClosetImporter.self
        #expect(throws: ClosetImportError.unreadableArchive) {
            try testSubject.plan(archive: Data("not a closet".utf8), existing: [])
        }

        #expect(try context.fetch(FetchDescriptor<ClothingItem>()).map(\.name) == ["Kept"])
    }

    @Test("An archive with no garments imports nothing and reports zeroes")
    func emptyArchiveImportsNothing() throws {
        let data = try archive([ImportFixture.indexName: index(garments: [])])
        let context = try makeContext()
        let testSubject = ClosetImporter.self

        let imported = try testSubject.plan(archive: data, existing: [])
        let summary = try testSubject.apply(imported, to: context)

        #expect(summary == ClosetImportSummary(imported: 0, skippedDuplicates: 0, skippedInvalid: 0))
        #expect(try context.fetch(FetchDescriptor<ClothingItem>()).isEmpty)
    }

    // MARK: - Duplicates

    @Test("A garment the closet already holds is skipped, whatever its casing and spacing")
    func existingGarmentIsSkipped() throws {
        let existing = [ClosetGarmentKey(name: "  wool COAT ", category: ImportFixture.category)]

        let testSubject = try plan([entry()], existing: existing)

        #expect(testSubject.garments.isEmpty)
        #expect(testSubject.summary == ClosetImportSummary(
            imported: 0,
            skippedDuplicates: 1,
            skippedInvalid: 0
        ))
    }

    @Test("A garment the index names twice is imported once")
    func duplicateInsideTheArchiveIsSkipped() throws {
        let testSubject = try plan([entry(name: "Wool Coat"), entry(name: "wool coat")])

        #expect(testSubject.garments.map(\.name) == ["Wool Coat"])
        #expect(testSubject.summary == ClosetImportSummary(
            imported: 1,
            skippedDuplicates: 1,
            skippedInvalid: 0
        ))
    }

    /// Import only ever adds: the duplicate is the one already there, and the
    /// one already there is exactly as it was.
    @Test("An import adds beside the closet and never rewrites what it holds")
    func importOnlyAdds() throws {
        let context = try makeContext()
        let existing = ClothingItem(
            name: ImportFixture.name,
            category: ImportFixture.category,
            warmth: .light,
            imageData: ImportFixture.png
        )
        context.insert(existing)
        try context.save()

        let key = ClosetGarmentKey(name: ImportFixture.name, category: ImportFixture.category)
        let imported = try plan([entry(warmth: ImportFixture.warmth.label)], existing: [key])
        let summary = try ClosetImporter.apply(imported, to: context)

        #expect(summary == ClosetImportSummary(imported: 0, skippedDuplicates: 1, skippedInvalid: 0))
        let stored = try context.fetch(FetchDescriptor<ClothingItem>())
        #expect(stored.count == 1)
        #expect(stored.first?.warmth == .light)
        #expect(stored.first?.imageData == ImportFixture.png)
    }

    @Test("The summary counts what was added, what was already there and what could not be read")
    func summaryCountsEveryEntry() throws {
        let testSubject = try plan([
            entry(name: "Wool Coat"),
            entry(name: "wool coat"),
            entry(name: "Mystery", category: "Costume"),
        ])

        #expect(testSubject.summary == ClosetImportSummary(
            imported: 1,
            skippedDuplicates: 1,
            skippedInvalid: 1
        ))
    }

    // MARK: - What maps back

    @Test(
        "A garment without a name, or with a category or warmth the app cannot name, is skipped",
        arguments: InvalidEntry.allCases
    )
    func invalidEntryIsSkipped(_ reason: InvalidEntry) throws {
        let testSubject = try plan([reason.fields])

        #expect(testSubject.garments.isEmpty)
        #expect(testSubject.summary == ClosetImportSummary(
            imported: 0,
            skippedDuplicates: 0,
            skippedInvalid: 1
        ))
    }

    /// An archive exported while the scale still carried "All season" is not an
    /// archive of unreadable entries: the wearer picked that level, so it comes
    /// back as the lightest one instead of being dropped.
    @Test("A warmth written as the retired \"All season\" imports as Light")
    func retiredWarmthImportsAsLight() throws {
        let testSubject = try plan([entry(warmth: Warmth.legacyAllSeason)])

        let imported = try #require(testSubject.garments.first)
        #expect(imported.warmth == .light)
        #expect(testSubject.summary == ClosetImportSummary(
            imported: 1,
            skippedDuplicates: 0,
            skippedInvalid: 0
        ))
    }

    @Test("A season, cover or role the app cannot name leaves that field unset")
    func unknownOptionalValuesAreUnset() throws {
        let testSubject = try plan([
            entry(
                season: ImportFixture.unknownSeason,
                covers: ImportFixture.unknownCover,
                role: ImportFixture.unknownRole
            )
        ])

        let imported = try #require(testSubject.garments.first)
        #expect(imported.season == nil)
        #expect(imported.bodyArea == nil)
        #expect(imported.role == nil)
        #expect(testSubject.summary == ClosetImportSummary(
            imported: 1,
            skippedDuplicates: 0,
            skippedInvalid: 0
        ))
    }

    @Test("The English labels the exporter writes map back onto the closet's own types")
    func labelsMapBack() throws {
        let testSubject = try plan(
            [
                entry(
                    season: Season.spring.label,
                    covers: BodyArea.neck.label,
                    role: GarmentRole.accessory.label,
                    colours: ImportFixture.colours,
                    wornCount: ImportFixture.wornCount,
                    lastWorn: ImportFixture.wornDate.ISO8601Format(),
                    image: ImportFixture.cutOutName
                )
            ],
            files: [ImportFixture.cutOutName: ImportFixture.png]
        )

        let imported = try #require(testSubject.garments.first)
        #expect(imported.season == .spring)
        #expect(imported.bodyArea == .neck)
        #expect(imported.role == .accessory)
        #expect(imported.lastWornDate == ImportFixture.wornDate)
    }

    /// A name is all a garment needs: the rest is what the index happened to
    /// carry, and an empty string is what the model already reads as unrecorded.
    @Test("A garment with no colours or wear history imports with those fields empty")
    func sparseEntryTakesTheEmptyDefaults() throws {
        let testSubject = try plan([entry()])

        let imported = try #require(testSubject.garments.first)
        #expect(imported.colours.isEmpty)
        #expect(imported.wornCount == 0)
        #expect(imported.lastWornDate == nil)
    }

    @Test("A JPEG in the archive is restored as the untouched capture")
    func jpegBecomesTheCapture() throws {
        let testSubject = try plan(
            [entry(image: ImportFixture.captureName)],
            files: [ImportFixture.captureName: ImportFixture.jpeg]
        )

        let imported = try #require(testSubject.garments.first)
        #expect(imported.imageData == nil)
        #expect(imported.originalImageData == ImportFixture.jpeg)
    }

    @Test(
        "A garment whose photo is absent, missing or in another format still imports",
        arguments: [ImageProblem.absent, .missingFile, .unreadableFormat]
    )
    func imageProblemsKeepTheGarment(_ problem: ImageProblem) throws {
        let testSubject = try plan([entry(image: problem.imageName)], files: problem.files)

        let imported = try #require(testSubject.garments.first)
        #expect(imported.name == ImportFixture.name)
        #expect(imported.imageData == nil)
        #expect(imported.originalImageData == nil)
    }

    // MARK: - A damaged index

    @Test(
        "An index the reader cannot accept fails with its own reason",
        arguments: [
            IndexFailure(
                name: "a document that stops mid-object",
                payload: Data(#"{"app":"Fit Check","version":2,"garments":["#.utf8),
                expected: .malformedIndex
            ),
            IndexFailure(
                name: "a document with no version",
                payload: Data(#"{"app":"Fit Check","garments":[]}"#.utf8),
                expected: .malformedIndex
            ),
            IndexFailure(
                name: "an index another app wrote",
                payload: Data(#"{"app":"Another Closet","version":2,"garments":[]}"#.utf8),
                expected: .malformedIndex
            ),
            IndexFailure(
                name: "an index from a newer Fit Check",
                payload: Data(#"{"app":"Fit Check","version":3,"garments":[]}"#.utf8),
                expected: .unsupportedVersion(ImportFixture.unknownVersion)
            ),
        ]
    )
    func damagedIndexIsRefused(_ failure: IndexFailure) {
        let testSubject = ClosetImporter.self

        #expect(throws: failure.expected) {
            try testSubject.plan(index: failure.payload, files: [:], existing: [])
        }
    }

    // MARK: - What the wearer reads

    /// The sentences live in the `Settings` catalog and are resolved where the
    /// language is known, so each failure has to answer in the wearer's own
    /// language — the wording is left to a copy edit, the language is not.
    @Test("Each failure names itself in the wearer's language")
    func failureMessagesAreTranslated() {
        let english = Localization.english
        let italian = Localization(code: "it", modelLanguage: "it")
        let failures: [ClosetImportError] = [
            .unreadableArchive,
            .malformedIndex,
            .unsupportedVersion(ImportFixture.unknownVersion),
        ]

        let englishMessages = failures.map { $0.message(english) }
        let italianMessages = failures.map { $0.message(italian) }

        #expect(englishMessages.allSatisfy { !$0.isEmpty })
        #expect(italianMessages.allSatisfy { !$0.isEmpty })
        #expect(Set(englishMessages).count == failures.count)
        #expect(Set(italianMessages).count == failures.count)
        #expect(italianMessages != englishMessages)
    }
}
