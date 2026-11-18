import Foundation
import SwiftData

/// The pair that makes two garments the same piece: the name ignoring case, and
/// the category.
///
/// Normalising (rather than comparing with an option) is what keeps a duplicate
/// check a plain set lookup: an archive that names "White Shirt" twice, or a
/// closet that already holds " white shirt ", has one key either way.
struct ClosetGarmentKey: Hashable, Sendable {
    let name: String
    let category: ClothingCategory

    init(name: String, category: ClothingCategory) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.category = category
    }
}

/// What one import did, counted the way the toast reads it back.
struct ClosetImportSummary: Equatable, Sendable {
    let imported: Int
    let skippedDuplicates: Int
    let skippedInvalid: Int
}

/// The garments an archive holds, already mapped into the closet's own types.
///
/// Building a plan touches no store: bytes go in, garments and two counts come
/// out. That is deliberate — every parsing rule is then provable without
/// SwiftData, and an archive that fails anywhere leaves the closet untouched,
/// because nothing has been inserted yet.
struct ClosetImportPlan: Sendable {

    struct Garment: Equatable, Sendable {
        let name: String
        let category: ClothingCategory
        let warmth: Warmth
        let season: Season?
        let bodyArea: BodyArea?
        let role: GarmentRole?
        let colours: String
        let wornCount: Int
        let lastWornDate: Date?
        /// The cut-out, when the archive's bytes for it are a PNG.
        let imageData: Data?
        /// The untouched capture, when its bytes are a JPEG.
        let originalImageData: Data?
    }

    let garments: [Garment]
    let skippedDuplicates: Int
    let skippedInvalid: Int

    var summary: ClosetImportSummary {
        ClosetImportSummary(
            imported: garments.count,
            skippedDuplicates: skippedDuplicates,
            skippedInvalid: skippedInvalid
        )
    }
}

/// Why an archive could not become a plan.
///
/// The wording lives in the `Settings` catalog and the lookup happens where the
/// language is known: a service has no `Localization` of its own, and resolving
/// one here would speak the device's language instead of the one the wearer
/// picked.
enum ClosetImportError: Error, Equatable {
    /// Not a ZIP, truncated, compressed in an unsupported way, or without an
    /// `index.json` to read.
    case unreadableArchive
    /// The index is not a Fit Check index this reader understands.
    case malformedIndex
    /// A format this app does not know yet: newer than the versions it reads.
    case unsupportedVersion(Int)

    /// The one catalog these sentences live in.
    private static let table = "Settings"

    private enum Key {
        static let unreadable: String.LocalizationValue =
            "Fit Check can't read that file as a closet archive."
        static let malformed: String.LocalizationValue =
            "The archive's index is damaged, so nothing was imported."
        static let newer: String.LocalizationValue =
            "This archive comes from a newer Fit Check. Update the app to import it."
    }

    /// The sentence this failure is shown with, in the wearer's language.
    func message(_ localization: Localization) -> String {
        switch self {
        case .unreadableArchive: localization.string(Key.unreadable, table: Self.table)
        case .malformedIndex: localization.string(Key.malformed, table: Self.table)
        case .unsupportedVersion: localization.string(Key.newer, table: Self.table)
        }
    }
}

/// Reads a closet ZIP back into the closet, beside `ClosetExporter` which wrote
/// it.
///
/// Reading is pure and stays off the main actor; only `apply` touches SwiftData,
/// so a large archive is parsed without holding the store on the main thread.
/// Import only ever adds: an existing garment is never changed or deleted, and a
/// garment the index names twice is added once.
enum ClosetImporter {

    /// The archive's own index, at the root of the staging folder the exporter
    /// zipped.
    private static let indexFilename = "index.json"

    /// What the exporter stamps into every index it writes.
    private static let appName = "Fit Check"

    /// The index versions this reader understands. 1 carried everything but
    /// season, covers and role; 2 added them.
    private static let readVersions: Set<Int> = [1, 2]

    /// `index.json`, as the exporter writes it. Every garment field is optional
    /// because an older index simply does not carry the newer ones, and because
    /// a hand-edited archive should lose a field, not the whole import.
    private struct Index: Decodable {
        let app: String
        let version: Int
        let garments: [Entry]
    }

    private struct Entry: Decodable {
        let name: String?
        let category: String?
        let warmth: String?
        let season: String?
        let covers: String?
        let role: String?
        let colours: String?
        let wornCount: Int?
        let lastWorn: String?
        let image: String?
    }

    // MARK: - Reading

    /// Reads the archive's bytes into a plan without touching the closet.
    ///
    /// `existing` is the closet as it stands: a garment whose name and category
    /// match one of these is skipped, and so is a second entry with the same
    /// pair inside the same archive.
    static func plan(archive data: Data, existing: [ClosetGarmentKey]) throws -> ClosetImportPlan {
        let reader: ZipReader
        do {
            reader = try ZipReader(data: data)
        } catch {
            // Every archive-level failure reads the same on screen: the file
            // cannot be opened as a closet ZIP, whatever the byte-level reason.
            throw ClosetImportError.unreadableArchive
        }

        guard let index = reader.files[indexFilename] else {
            throw ClosetImportError.unreadableArchive
        }
        return try plan(index: index, files: reader.files, existing: existing)
    }

    /// The parsing half, handed the index and the archive's files directly.
    ///
    /// Separate from the ZIP reader so the mapping rules can be stated without
    /// an archive around them.
    static func plan(
        index data: Data,
        files: [String: Data],
        existing: [ClosetGarmentKey]
    ) throws -> ClosetImportPlan {
        let index: Index
        do {
            index = try JSONDecoder().decode(Index.self, from: data)
        } catch {
            throw ClosetImportError.malformedIndex
        }
        guard index.app == appName else { throw ClosetImportError.malformedIndex }
        guard readVersions.contains(index.version) else {
            throw ClosetImportError.unsupportedVersion(index.version)
        }
        return makePlan(entries: index.garments, files: files, existing: existing)
    }

    private static func makePlan(
        entries: [Entry],
        files: [String: Data],
        existing: [ClosetGarmentKey]
    ) -> ClosetImportPlan {
        var seen = Set(existing)
        var garments: [ClosetImportPlan.Garment] = []
        var skippedDuplicates = 0
        var skippedInvalid = 0

        for entry in entries {
            // A garment with nothing to call it, or with a category or warmth
            // this app has no case for, cannot be stored as one: it would come
            // back as a fallback the wearer never chose. Warmth goes through
            // `Warmth.read` so an archive exported while "All season" was a
            // level still imports as Light instead of being dropped.
            guard
                let name = entry.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                !name.isEmpty,
                let category = entry.category.flatMap(ClothingCategory.init(rawValue:)),
                let warmth = Warmth.read(entry.warmth)
            else {
                skippedInvalid += 1
                continue
            }

            let key = ClosetGarmentKey(name: name, category: category)
            guard seen.insert(key).inserted else {
                skippedDuplicates += 1
                continue
            }

            let images = images(for: entry.image, in: files)
            garments.append(
                ClosetImportPlan.Garment(
                    name: name,
                    category: category,
                    warmth: warmth,
                    // A season, cover or role this app cannot name is not worth
                    // dropping the garment for: the stylist already reads an
                    // unset optional as "not recorded", never as a default.
                    season: entry.season.flatMap(Season.init(rawValue:)),
                    bodyArea: entry.covers.flatMap(BodyArea.init(rawValue:)),
                    role: entry.role.flatMap(GarmentRole.init(rawValue:)),
                    colours: entry.colours ?? "",
                    wornCount: entry.wornCount ?? 0,
                    lastWornDate: entry.lastWorn.flatMap(date(fromISO8601:)),
                    imageData: images.imageData,
                    originalImageData: images.originalImageData
                )
            )
        }

        return ClosetImportPlan(
            garments: garments,
            skippedDuplicates: skippedDuplicates,
            skippedInvalid: skippedInvalid
        )
    }

    /// The bytes the exporter named in the index, put back in the field they
    /// came from: a PNG is the cut-out, a JPEG is the untouched capture.
    ///
    /// A file the index lists but the archive lacks, or bytes that are neither
    /// format, leave the image unset rather than failing the garment — the
    /// garment is still worth importing without it.
    private static func images(
        for filename: String?,
        in files: [String: Data]
    ) -> (imageData: Data?, originalImageData: Data?) {
        guard let filename, let data = files[filename] else { return (nil, nil) }
        if data.starts(with: pngSignature) { return (data, nil) }
        if data.starts(with: jpegSignature) { return (nil, data) }
        return (nil, nil)
    }

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
    private static let jpegSignature: [UInt8] = [0xFF, 0xD8, 0xFF]

    /// `ISO8601Format()`, which is what the exporter writes.
    private static func date(fromISO8601 value: String) -> Date? {
        try? Date(value, strategy: .iso8601)
    }

    // MARK: - Applying

    /// Inserts the plan's garments and saves, on the main actor because the
    /// context belongs to the one the app was launched with.
    @MainActor
    @discardableResult
    static func apply(_ plan: ClosetImportPlan, to context: ModelContext) throws -> ClosetImportSummary {
        for garment in plan.garments {
            context.insert(
                ClothingItem(
                    name: garment.name,
                    category: garment.category,
                    warmth: garment.warmth,
                    season: garment.season,
                    bodyArea: garment.bodyArea,
                    role: garment.role,
                    colours: garment.colours,
                    imageData: garment.imageData,
                    originalImageData: garment.originalImageData,
                    wornCount: garment.wornCount,
                    lastWornDate: garment.lastWornDate
                )
            )
        }
        try context.save()
        return plan.summary
    }
}
