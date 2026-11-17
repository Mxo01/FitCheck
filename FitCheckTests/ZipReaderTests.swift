import Compression
import Foundation
import Testing
@testable import FitCheck

// MARK: - Fixtures

/// Builds ZIP bytes one header at a time, including the fields a damaged
/// archive gets wrong, so every typed failure is a fixture of its own rather
/// than a byte flipped inside a working file.
///
/// The exporter's entries carry a data descriptor — the local header's sizes
/// are zero and the central directory is the only record that counts — so that
/// is the shape every fixture has too. `ClosetImporterTests` builds its damaged
/// archives with it as well; the test target's `ZipArchive` stays the reader
/// for what the production code writes.
struct ZipFixture {

    /// The compression methods the reader knows, spelled the way a ZIP header
    /// spells them.
    enum Method {
        static let stored: UInt16 = 0
        static let deflated: UInt16 = 8
    }

    struct Entry {
        var name: String
        /// The bytes the entry carries, already compressed.
        var payload: Data
        var method: UInt16 = Method.stored
        var flags: UInt16 = 0
        /// What the central record claims, when a fixture lies about it.
        var compressedSize: Int?
        var uncompressedSize: Int?
        /// Written instead of the name's real length, to run off the data.
        var nameLength: Int?

        init(
            name: String,
            payload: Data,
            method: UInt16 = Method.stored,
            flags: UInt16 = 0,
            compressedSize: Int? = nil,
            uncompressedSize: Int? = nil,
            nameLength: Int? = nil
        ) {
            self.name = name
            self.payload = payload
            self.method = method
            self.flags = flags
            self.compressedSize = compressedSize
            self.uncompressedSize = uncompressedSize
            self.nameLength = nameLength
        }
    }

    var entries: [Entry]
    var centralDirectorySignature: UInt32 = 0x0201_4B50
    var localHeaderSignature: UInt32 = 0x0403_4B50
    /// Written instead of the real index offset, to point outside the file.
    var centralDirectoryOffset: Int?

    private enum Signature {
        static let endOfCentralDirectory: UInt32 = 0x0605_4B50
        static let dataDescriptor: UInt32 = 0x0807_4B50
    }

    /// The version a writer stamps when it needs nothing beyond the first zip
    /// format.
    private static let version = 20

    /// Raw DEFLATE — what a zip entry holds — produced by the same framework
    /// the production reader decodes with.
    static func deflated(_ data: Data) throws -> Data {
        var output = [UInt8](repeating: 0, count: data.count + data.count / 2 + 64)
        let written = output.withUnsafeMutableBufferPointer { destination -> Int in
            data.withUnsafeBytes { source -> Int in
                guard let destinationBase = destination.baseAddress,
                      let sourceBase = source.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_encode_buffer(
                    destinationBase,
                    destination.count,
                    sourceBase,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0 else { throw ZipFixtureError.compressionRefused }
        return Data(output.prefix(written))
    }

    func bytes() -> Data {
        var archive = Data()
        var starts: [Int] = []

        for entry in entries {
            starts.append(archive.count)
            archive.append(contentsOf: localHeader(for: entry))
            archive.append(entry.payload)
            archive.append(contentsOf: descriptor())
        }

        let indexStart = archive.count
        for (position, entry) in entries.enumerated() {
            archive.append(contentsOf: centralRecord(for: entry, at: starts[position]))
        }

        archive.append(contentsOf: endRecord(
            count: entries.count,
            indexStart: centralDirectoryOffset ?? indexStart,
            indexSize: archive.count - indexStart
        ))
        return archive
    }

    private func localHeader(for entry: Entry) -> [UInt8] {
        u32(Int(localHeaderSignature))
            + u16(Self.version)  // version needed
            + u16(Int(entry.flags))
            + u16(Int(entry.method))
            + u32(0)  // modification time and date
            + u32(0)  // checksum
            + u32(0)  // compressed size: the descriptor carries it
            + u32(0)  // uncompressed size
            + u16(entry.name.utf8.count)
            + u16(0)  // extra field length
            + Array(entry.name.utf8)
    }

    /// The reader takes its sizes from the central record, so the descriptor
    /// only has to exist and stay out of the payload's way.
    private func descriptor() -> [UInt8] {
        u32(Int(Signature.dataDescriptor)) + u32(0) + u32(0) + u32(0)
    }

    private func centralRecord(for entry: Entry, at localStart: Int) -> [UInt8] {
        u32(Int(centralDirectorySignature))
            + u16(Self.version)  // version made by
            + u16(Self.version)  // version needed
            + u16(Int(entry.flags))
            + u16(Int(entry.method))
            + u32(0)  // modification time and date
            + u32(0)  // checksum
            + u32(entry.compressedSize ?? entry.payload.count)
            + u32(entry.uncompressedSize ?? entry.payload.count)
            + u16(entry.nameLength ?? entry.name.utf8.count)
            + u16(0)  // extra field length
            + u16(0)  // comment length
            + u16(0)  // first disk
            + u16(0)  // internal attributes
            + u32(0)  // external attributes
            + u32(localStart)
            + Array(entry.name.utf8)
    }

    private func endRecord(count: Int, indexStart: Int, indexSize: Int) -> [UInt8] {
        u32(Int(Signature.endOfCentralDirectory))
            + u16(0)  // this disk
            + u16(0)  // disk the index starts on
            + u16(count)
            + u16(count)
            + u32(indexSize)
            + u32(indexStart)
            + u16(0)  // comment length
    }

    private func u16(_ value: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
    }

    private func u32(_ value: Int) -> [UInt8] {
        [
            UInt8(truncatingIfNeeded: value),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 24),
        ]
    }
}

/// Raised while building a fixture, never by the code under test: the encoder
/// refusing an input would make the fixture, not the reader, the thing on trial.
enum ZipFixtureError: Error {
    case compressionRefused
}

private enum ArchiveFixture {
    static let staging = "FitCheckExport-7C1F0A5B-2B3C-4D5E-8F90-A1B2C3D4E5F6"
    static let indexName = "index.json"
    static let index = Data(#"{"app":"Fit Check","version":2,"garments":[]}"#.utf8)
    static let imageName = "001_wool_coat.png"
    static let image = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
    static let folderMark = "/"
    static let unsupportedMethod = 12
    /// A length no archive of this size can hold.
    static let runawayLength = 1 << 20
    static let encryptedFlag = 1
}

/// One file the reader must refuse, named so a failure says which fixture broke.
///
/// Internal rather than private because a `@Test` takes one as its parameter,
/// and a test method may not expose a file-private type.
struct UnreadableArchiveCase: Sendable, CustomStringConvertible {
    let name: String
    let bytes: Data
    let expected: ZipReader.Failure

    var description: String { name }
}

private let unreadableArchives: [UnreadableArchiveCase] = {
    let name = "\(ArchiveFixture.staging)/\(ArchiveFixture.indexName)"
    return [
        UnreadableArchiveCase(
            name: "an empty file",
            bytes: Data(),
            expected: .notAnArchive
        ),
        UnreadableArchiveCase(
            name: "a file shorter than an index",
            bytes: Data(repeating: 0, count: 21),
            expected: .notAnArchive
        ),
        UnreadableArchiveCase(
            name: "a text file",
            bytes: Data("Fit Check closet".utf8),
            expected: .notAnArchive
        ),
        UnreadableArchiveCase(
            name: "a central record with the wrong signature",
            bytes: ZipFixture(entries: [.init(name: name, payload: ArchiveFixture.index)],
                              centralDirectorySignature: 0xDEAD_BEEF).bytes(),
            expected: .notAnArchive
        ),
        UnreadableArchiveCase(
            name: "a local header with the wrong signature",
            bytes: ZipFixture(entries: [.init(name: name, payload: ArchiveFixture.index)],
                              localHeaderSignature: 0xDEAD_BEEF).bytes(),
            expected: .notAnArchive
        ),
        UnreadableArchiveCase(
            name: "an index that starts past the end",
            bytes: ZipFixture(entries: [.init(name: name, payload: ArchiveFixture.index)],
                              centralDirectoryOffset: 4_096).bytes(),
            expected: .truncated
        ),
        UnreadableArchiveCase(
            name: "an entry whose payload runs past the end",
            bytes: ZipFixture(entries: [.init(
                name: name,
                payload: ArchiveFixture.index,
                compressedSize: ArchiveFixture.runawayLength
            )]).bytes(),
            expected: .truncated
        ),
        UnreadableArchiveCase(
            name: "an entry whose name runs past the end",
            bytes: ZipFixture(entries: [.init(
                name: name,
                payload: ArchiveFixture.index,
                nameLength: 4_096
            )]).bytes(),
            expected: .truncated
        ),
        UnreadableArchiveCase(
            name: "a compression method it cannot decode",
            bytes: ZipFixture(entries: [.init(
                name: name,
                payload: ArchiveFixture.index,
                method: UInt16(ArchiveFixture.unsupportedMethod)
            )]).bytes(),
            expected: .unsupportedCompression(ArchiveFixture.unsupportedMethod)
        ),
        UnreadableArchiveCase(
            name: "an encrypted entry",
            bytes: ZipFixture(entries: [.init(
                name: name,
                payload: ArchiveFixture.index,
                flags: UInt16(ArchiveFixture.encryptedFlag)
            )]).bytes(),
            expected: .unsupportedArchive("encrypted entry")
        ),
    ]
}()

// MARK: - The reader

/// The import reads the same ZIP the export writes, and this reader is
/// production code rather than a test helper: an archive it misreads hands the
/// importer bytes that were never in the file. So the suites here build the
/// archive byte by byte — stored, deflated, nested, with data descriptors — and
/// check both what comes back and the typed failure every damaged file earns.
@Suite("Zip reader")
struct ZipReaderTests {

    @Test("A stored entry reads back under the path it was written with")
    func storedEntryReadsBack() throws {
        let testSubject = try ZipReader(data: ZipFixture(entries: [
            .init(name: "\(ArchiveFixture.staging)/\(ArchiveFixture.indexName)", payload: ArchiveFixture.index),
            .init(name: "\(ArchiveFixture.staging)/garments/\(ArchiveFixture.imageName)", payload: ArchiveFixture.image),
        ]).bytes())

        #expect(testSubject.entries.map(\.name) == [
            "\(ArchiveFixture.staging)/\(ArchiveFixture.indexName)",
            "\(ArchiveFixture.staging)/garments/\(ArchiveFixture.imageName)",
        ])
        #expect(testSubject.entries.map(\.leafName) == [ArchiveFixture.indexName, ArchiveFixture.imageName])
        #expect(testSubject.files == [
            ArchiveFixture.indexName: ArchiveFixture.index,
            ArchiveFixture.imageName: ArchiveFixture.image,
        ])
    }

    @Test("An entry with no folder in its name reads back under that name")
    func flatEntryKeepsItsName() throws {
        let testSubject = try ZipReader(data: ZipFixture(entries: [
            .init(name: "notes.txt", payload: Data("hello".utf8)),
        ]).bytes())

        #expect(testSubject.entries.first?.leafName == "notes.txt")
    }

    /// A directory entry has nothing after its separator. Reading the leaf must
    /// not turn that into an empty string, because the name it does carry is
    /// still the only way to find it.
    @Test("A folder entry with nothing after the slash keeps its full name")
    func folderEntryKeepsItsFullName() throws {
        let testSubject = try ZipReader(data: ZipFixture(entries: [
            .init(name: ArchiveFixture.folderMark, payload: Data()),
        ]).bytes())

        #expect(testSubject.entries.first?.leafName == ArchiveFixture.folderMark)
    }

    @Test("A deflated entry is expanded to the bytes it was written with")
    func deflatedEntryIsExpanded() throws {
        let source = Data(String(repeating: "a wool coat in the wardrobe ", count: 64).utf8)
        let entry = ZipFixture.Entry(
            name: "\(ArchiveFixture.staging)/\(ArchiveFixture.indexName)",
            payload: try ZipFixture.deflated(source),
            method: ZipFixture.Method.deflated,
            uncompressedSize: source.count
        )

        let testSubject = try ZipReader(data: ZipFixture(entries: [entry]).bytes())

        #expect(testSubject.entries.first?.data == source)
    }

    @Test("An empty deflated entry comes back empty")
    func emptyDeflatedEntryIsEmpty() throws {
        let entry = ZipFixture.Entry(
            name: "\(ArchiveFixture.staging)/empty.txt",
            payload: Data(),
            method: ZipFixture.Method.deflated,
            uncompressedSize: 0
        )

        let testSubject = try ZipReader(data: ZipFixture(entries: [entry]).bytes())

        #expect(testSubject.entries.first?.data == Data())
    }

    @Test("An entry that does not decompress to the length it claims is refused")
    func deflateSizeMismatchIsRefused() throws {
        let source = Data(String(repeating: "a wool coat in the wardrobe ", count: 64).utf8)
        let entry = ZipFixture.Entry(
            name: "\(ArchiveFixture.staging)/\(ArchiveFixture.indexName)",
            payload: try ZipFixture.deflated(source),
            method: ZipFixture.Method.deflated,
            uncompressedSize: source.count + 1
        )

        let testSubject = ZipReader.self
        #expect(throws: ZipReader.Failure.corruptEntry(entry.name)) {
            try testSubject.init(data: ZipFixture(entries: [entry]).bytes())
        }
    }

    @Test(
        "An archive the reader cannot make sense of fails with its own typed reason",
        arguments: unreadableArchives
    )
    func unreadableArchiveIsRefused(_ fixture: UnreadableArchiveCase) {
        let testSubject = ZipReader.self

        #expect(throws: fixture.expected) {
            try testSubject.init(data: fixture.bytes)
        }
    }

    /// The format is only proved by reading the file the app itself produces:
    /// its own staging folder, its own central directory, a PNG and a JPEG.
    @Test("The archive the exporter writes reads back with its index and images")
    @MainActor
    func exporterArchiveReadsBack() async throws {
        let coat = ClothingItem(
            name: "Wool Coat",
            category: .outerwear,
            warmth: .heavy,
            imageData: ArchiveFixture.image
        )
        let scarf = ClothingItem(
            name: "Silk Scarf",
            category: .scarves,
            warmth: .light,
            originalImageData: ArchiveFixture.jpeg
        )
        let url = try await ClosetExporter.export(items: [coat, scarf])

        let testSubject = try ZipReader(contentsOf: url)

        let files = testSubject.files
        #expect(files["001_wool_coat.png"] == ArchiveFixture.image)
        #expect(files["002_silk_scarf.jpg"] == ArchiveFixture.jpeg)
        let index = try #require(files[ArchiveFixture.indexName])
        let document = try #require(try JSONSerialization.jsonObject(with: index) as? [String: Any])
        #expect(document["app"] as? String == "Fit Check")
    }
}
