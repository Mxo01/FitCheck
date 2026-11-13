import Compression
import Foundation

/// Reads the ZIP that `ClosetExporter` produces, so a test can assert the
/// archive's contents instead of only that a file appeared.
///
/// `Foundation` can write a zip (`NSFileCoordinator` with `.forUploading`) but
/// cannot read one back, and a test that shells out to `unzip` cannot run in a
/// simulator. This is the smallest reader that covers what the exporter
/// writes: the central directory plus raw-DEFLATE or stored entries.
struct ZipArchive {

    struct Entry {
        let name: String
        let data: Data

        /// The exporter zips a staging directory, so every entry is prefixed
        /// with its random folder name. Callers care about the leaf.
        var leafName: String { name.split(separator: "/").last.map(String.init) ?? name }
    }

    private enum Signature {
        static let endOfCentralDirectory = 0x0605_4B50
        static let centralDirectoryEntry = 0x0201_4B50
        static let endOfCentralDirectorySize = 22
        static let centralDirectoryEntrySize = 46
        static let localHeaderSize = 30
    }

    private enum Method {
        static let stored = 0
        static let deflated = 8
    }

    let entries: [Entry]

    init(contentsOf url: URL) throws {
        entries = try Self.read([UInt8](try Data(contentsOf: url)))
    }

    /// Entry names without the staging folder, keyed to their bytes.
    var files: [String: Data] {
        Dictionary(entries.map { ($0.leafName, $0.data) }, uniquingKeysWith: { first, _ in first })
    }

    private static func read(_ bytes: [UInt8]) throws -> [Entry] {
        let end = try endOfCentralDirectory(in: bytes)
        let count = u16(bytes, end + 10)
        var cursor = u32(bytes, end + 16)
        var entries: [Entry] = []

        for _ in 0..<count {
            guard u32(bytes, cursor) == Signature.centralDirectoryEntry else {
                throw ZipError.malformed("central directory entry")
            }
            let method = u16(bytes, cursor + 10)
            let compressedSize = u32(bytes, cursor + 20)
            let uncompressedSize = u32(bytes, cursor + 24)
            let nameLength = u16(bytes, cursor + 28)
            let extraLength = u16(bytes, cursor + 30)
            let commentLength = u16(bytes, cursor + 32)
            let localHeader = u32(bytes, cursor + 42)
            let nameStart = cursor + Signature.centralDirectoryEntrySize
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)

            // The local header repeats the name and extra fields, and only it
            // knows where the payload starts: the exporter's entries carry a
            // data descriptor, so the local sizes are zero and useless.
            let payloadStart = localHeader
                + Signature.localHeaderSize
                + u16(bytes, localHeader + 26)
                + u16(bytes, localHeader + 28)
            let payload = Array(bytes[payloadStart..<(payloadStart + compressedSize)])

            entries.append(
                Entry(name: name, data: try inflate(payload, method: method, size: uncompressedSize))
            )
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func endOfCentralDirectory(in bytes: [UInt8]) throws -> Int {
        let lastPossible = bytes.count - Signature.endOfCentralDirectorySize
        guard lastPossible >= 0 else { throw ZipError.malformed("too short to be a zip") }
        guard let start = stride(from: lastPossible, through: 0, by: -1)
            .first(where: { u32(bytes, $0) == Signature.endOfCentralDirectory })
        else { throw ZipError.malformed("no end of central directory") }
        return start
    }

    private static func inflate(_ payload: [UInt8], method: Int, size: Int) throws -> Data {
        switch method {
        case Method.stored:
            return Data(payload)
        case Method.deflated:
            // `COMPRESSION_ZLIB` is raw DEFLATE — exactly what a zip entry
            // holds, with no zlib wrapper to strip.
            var output = [UInt8](repeating: 0, count: max(size, 1))
            let written = payload.withUnsafeBufferPointer { input in
                compression_decode_buffer(
                    &output, output.count, input.baseAddress!, input.count, nil, COMPRESSION_ZLIB
                )
            }
            guard written == size else { throw ZipError.malformed("deflate mismatch") }
            return Data(output.prefix(written))
        default:
            throw ZipError.unsupportedCompression(method)
        }
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset])
            | Int(bytes[offset + 1]) << 8
            | Int(bytes[offset + 2]) << 16
            | Int(bytes[offset + 3]) << 24
    }

    enum ZipError: Error {
        case malformed(String)
        case unsupportedCompression(Int)
    }
}
