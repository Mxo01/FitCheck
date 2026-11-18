import Testing
import Foundation
import SwiftData
@testable import FitCheck

/// The export is a promise made in Settings ("one image per garment, plus a
/// JSON index"), so the tests read the archive back rather than trusting that
/// a file appeared.
@Suite("Closet export")
@MainActor
struct ClosetExporterTests {

    private enum Fixture {
        static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01])
        static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        /// Neither signature: an image format the exporter has never seen.
        static let unknown = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])
        static let wornDate = Date(timeIntervalSince1970: 1_700_000_000)
        static let archivePrefix = "FitCheck-Closet-"
        static let zipExtension = "zip"
        static let indexName = "index.json"
        static let formatVersion = 2
        static let appName = "Fit Check"
    }

    private func export(_ items: [ClothingItem]) async throws -> (url: URL, archive: ZipArchive) {
        let testSubject = ClosetExporter.self
        let url = try await testSubject.export(items: items)
        return (url, try ZipArchive(contentsOf: url))
    }

    private func archive(_ items: [ClothingItem]) async throws -> ZipArchive {
        try await export(items).archive
    }

    private func index(_ items: [ClothingItem]) async throws -> [String: Any] {
        let files = try await archive(items).files
        let data = try #require(files[Fixture.indexName])
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func garments(_ items: [ClothingItem]) async throws -> [[String: Any]] {
        let document = try await index(items)
        return try #require(document["garments"] as? [[String: Any]])
    }

    @Test("An export is a zip named for the day, ready for the share sheet")
    func archiveIsADatedZip() async throws {
        let (url, _) = try await export([])

        #expect(url.lastPathComponent.hasPrefix(Fixture.archivePrefix))
        #expect(url.pathExtension == Fixture.zipExtension)
        #expect(FileManager.default.fileExists(atPath: url.path))

        let bytes = try Data(contentsOf: url)
        #expect(bytes.starts(with: Data([0x50, 0x4B, 0x03, 0x04])))
        #expect(bytes.count > 0)
    }

    /// A hand-labelled garment has only its original JPEG capture. Naming it
    /// `.png` produced a file nothing would open, so the format comes off the
    /// bytes rather than off which field they arrived in.
    @Test("Each photo becomes a numbered image named by its real format")
    func imagesAreNumberedAndNamedByFormat() async throws {
        let coat = ClothingItem(
            name: "Wool Coat", category: .outerwear, warmth: .heavy, imageData: Fixture.png
        )
        let scarf = ClothingItem(
            name: "Silk Scarf", category: .scarves, warmth: .light,
            originalImageData: Fixture.jpeg
        )

        let files = try await archive([coat, scarf]).files

        #expect(files.keys.sorted() == ["001_wool_coat.png", "002_silk_scarf.jpg", Fixture.indexName])
        #expect(files["001_wool_coat.png"] == Fixture.png)
        #expect(files["002_silk_scarf.jpg"] == Fixture.jpeg)
    }

    @Test("A name with spaces and punctuation still yields a portable file name")
    func namesAreSlugged() async throws {
        let item = ClothingItem(
            name: "Blue  Wool/Coat!", category: .outerwear, warmth: .warm, imageData: Fixture.png
        )

        let files = try await archive([item]).files

        #expect(files["001_blue__woolcoat.png"] == Fixture.png)
    }

    /// Skipping the file must not skip the garment: the index is the record of
    /// what the wearer owns, photos or not.
    @Test("A garment without a photo is described but gets no image file")
    func photoLessGarmentIsStillDescribed() async throws {
        let items = [
            ClothingItem(name: "Wool Coat", category: .outerwear, warmth: .heavy, imageData: Fixture.png),
            ClothingItem(name: "Bare", category: .tops, warmth: .light),
        ]

        let result = try await export(items)
        let entries = try await garments(items)

        #expect(result.archive.files.keys.sorted() == ["001_wool_coat.png", Fixture.indexName])
        #expect(entries.count == 2)
    }

    @Test("An image in an unrecognised format keeps its bytes instead of vanishing")
    func unknownFormatIsKept() async throws {
        let item = ClothingItem(
            name: "Mystery", category: .tops, warmth: .light, imageData: Fixture.unknown
        )

        #expect(try await archive([item]).files["001_mystery.img"] == Fixture.unknown)
    }

    @Test("The index names the app, its format version and when it was written")
    func indexDescribesTheArchive() async throws {
        let document = try await index([
            ClothingItem(name: "Tee", category: .tops, warmth: .light),
            ClothingItem(name: "Jeans", category: .bottoms, warmth: .light),
        ])

        #expect(document["app"] as? String == Fixture.appName)
        #expect(document["version"] as? Int == Fixture.formatVersion)
        #expect((document["garments"] as? [Any])?.count == 2)

        let exportedAt = try #require(document["exportedAt"] as? String)
        #expect(ISO8601DateFormatter().date(from: exportedAt) != nil)
    }

    @Test("A garment's labels, colours and wear history travel with it")
    func entryCarriesTheGarment() async throws {
        let item = ClothingItem(
            name: "Wool Coat",
            category: .outerwear,
            warmth: .heavy,
            season: .winter,
            bodyArea: .upperBody,
            role: .layer,
            colours: "Charcoal",
            imageData: Fixture.png,
            wornCount: 4,
            lastWornDate: Fixture.wornDate
        )

        let entry = try #require(try await garments([item]).first)

        #expect(entry["name"] as? String == item.name)
        #expect(entry["category"] as? String == ClothingCategory.outerwear.label)
        #expect(entry["warmth"] as? String == Warmth.heavy.label)
        #expect(entry["season"] as? String == Season.winter.label)
        #expect(entry["covers"] as? String == BodyArea.upperBody.label)
        #expect(entry["role"] as? String == GarmentRole.layer.label)
        #expect(entry["colours"] as? String == item.colours)
        #expect(entry["wornCount"] as? Int == item.wornCount)
        #expect(entry["lastWorn"] as? String == Fixture.wornDate.ISO8601Format())
        #expect(entry["image"] as? String == "001_wool_coat.png")
    }

    /// Unset is information: the stylist reads these fields to judge a
    /// garment, and a made-up default would be indistinguishable from a real
    /// reading. Swift's synthesised encoder leaves an optional out rather than
    /// writing `null`, so an absent key is what "never recorded" looks like.
    ///
    /// The role is the exception, and it is not a default: it follows from what
    /// the garment is, so a top exported here carries "Essential" without
    /// anyone having chosen it.
    @Test("What was never recorded is left out of the index, and the role is the category's")
    func unrecordedAttributesStayUnset() async throws {
        let item = ClothingItem(name: "Tee", category: .tops, warmth: .light)

        let entry = try #require(try await garments([item]).first)

        #expect(entry["season"] == nil)
        #expect(entry["covers"] == nil)
        #expect(entry["role"] as? String == GarmentRole.essential.label)
        #expect(entry["lastWorn"] == nil)
        #expect(entry["image"] == nil)
    }

    @Test("An empty closet still produces an archive with an empty index")
    func emptyClosetIsStillValid() async throws {
        let result = try await export([])

        #expect(result.archive.files.keys.sorted() == [Fixture.indexName])
        #expect(try await garments([]).isEmpty)
    }

    /// The destination name is fixed per day, so the second export must clear
    /// the first — otherwise a smaller closet would ship yesterday's garments.
    @Test("A second export replaces the archive instead of growing it")
    func exportReplacesThePreviousArchive() async throws {
        let first = (1...3).map {
            ClothingItem(name: "Item \($0)", category: .tops, warmth: .light, imageData: Fixture.png)
        }
        _ = try await export(first)

        let second = ClothingItem(
            name: "Only", category: .tops, warmth: .light, imageData: Fixture.png
        )
        let files = try await archive([second]).files

        #expect(files.keys.sorted() == ["001_only.png", Fixture.indexName])
    }
}
