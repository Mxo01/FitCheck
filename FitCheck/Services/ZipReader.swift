import Compression
import Foundation

/// Reads the ZIP that `ClosetExporter` writes.
///
/// `Foundation` can write an archive (`NSFileCoordinator` with `.forUploading`)
/// but cannot read one back, and importing needs the opposite direction. This
/// covers what the exporter produces and what a shared closet ZIP can be: the
/// central directory as the index, stored and raw-DEFLATE entries, and data
/// descriptors in the local headers. A file it cannot make sense of fails with
/// a typed error rather than handing back bytes that were never in the archive.
struct ZipReader {

    /// One file in the archive, under the path it was written with.
    struct Entry: Equatable, Sendable {
        let name: String
        let data: Data

        /// The exporter zips a staging directory, so every entry carries its
        /// random folder name. Callers care about the leaf.
        var leafName: String {
            name.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? name
        }
    }

    /// Why the bytes could not be read as an archive.
    enum Failure: Error, Equatable {
        /// Not a ZIP at all, or its own index contradicts the archive.
        case notAnArchive
        /// An offset or a length points past the end of the data.
        case truncated
        /// An entry is compressed in a way this reader does not decode.
        case unsupportedCompression(Int)
        /// A valid ZIP feature the exporter never writes, such as encryption.
        case unsupportedArchive(String)
        /// An entry does not decompress to the length its index claims.
        case corruptEntry(String)
    }

    let entries: [Entry]

    /// Entry names without the staging folder, keyed to their bytes.
    var files: [String: Data] {
        entries.reduce(into: [String: Data]()) { files, entry in
            files[entry.leafName] = entry.data
        }
    }

    init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        entries = try Self.parse([UInt8](data))
    }
}

// MARK: - Layout

private extension ZipReader {

    enum Signature {
        static let endOfCentralDirectory = 0x0605_4B50
        static let centralDirectoryEntry = 0x0201_4B50
        static let localFileHeader = 0x0403_4B50
        static let endOfCentralDirectorySize = 22
        static let centralDirectoryEntrySize = 46
        static let localHeaderSize = 30
    }

    enum Method {
        static let stored = 0
        static let deflated = 8
    }

    /// Bit 0 of the general-purpose flags marks an encrypted entry.
    static let encryptedFlag = 0x0001

    static func parse(_ bytes: [UInt8]) throws -> [Entry] {
        let end = try endOfCentralDirectory(in: bytes)
        let count = try read16(bytes, end + 10)
        var cursor = try read32(bytes, end + 16)
        var entries: [Entry] = []

        for _ in 0..<count {
            let record = try record(in: bytes, at: cursor)
            entries.append(record.entry)
            cursor = record.next
        }
        return entries
    }

    /// One central-directory record: the entry it describes and where the next
    /// record starts.
    static func record(in bytes: [UInt8], at offset: Int) throws -> (entry: Entry, next: Int) {
        guard try read32(bytes, offset) == Signature.centralDirectoryEntry else {
            throw Failure.notAnArchive
        }
        let flags = try read16(bytes, offset + 8)
        guard flags & encryptedFlag == 0 else {
            throw Failure.unsupportedArchive("encrypted entry")
        }

        let method = try read16(bytes, offset + 10)
        let compressedSize = try read32(bytes, offset + 20)
        let uncompressedSize = try read32(bytes, offset + 24)
        let nameLength = try read16(bytes, offset + 28)
        let extraLength = try read16(bytes, offset + 30)
        let commentLength = try read16(bytes, offset + 32)
        let localOffset = try read32(bytes, offset + 42)

        let nameStart = offset + Signature.centralDirectoryEntrySize
        guard nameStart + nameLength <= bytes.count else { throw Failure.truncated }
        let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)

        // The local header repeats the name and the extra field, and only it
        // knows where the payload starts: the exporter's entries carry a data
        // descriptor, so the local sizes are zero and useless.
        guard try read32(bytes, localOffset) == Signature.localFileHeader else {
            throw Failure.notAnArchive
        }
        let payloadStart = localOffset
            + Signature.localHeaderSize
            + (try read16(bytes, localOffset + 26))
            + (try read16(bytes, localOffset + 28))
        guard payloadStart <= bytes.count, compressedSize <= bytes.count - payloadStart else {
            throw Failure.truncated
        }
        let payload = Array(bytes[payloadStart..<(payloadStart + compressedSize)])
        let data = try inflate(payload, method: method, size: uncompressedSize, name: name)

        return (Entry(name: name, data: data), nameStart + nameLength + extraLength + commentLength)
    }

    static func inflate(_ payload: [UInt8], method: Int, size: Int, name: String) throws -> Data {
        switch method {
        case Method.stored:
            return Data(payload)
        case Method.deflated:
            // An empty file still gets a two-byte deflate stream; anything the
            // index says is longer than zero needs a real one.
            guard size > 0 else { return Data() }
            var output = [UInt8](repeating: 0, count: size)
            // `COMPRESSION_ZLIB` is raw DEFLATE — exactly what a zip entry
            // holds, with no zlib wrapper to strip.
            let written = output.withUnsafeMutableBufferPointer { destination in
                payload.withUnsafeBufferPointer { source in
                    guard let destinationBase = destination.baseAddress,
                          let sourceBase = source.baseAddress
                    else { return 0 }
                    return compression_decode_buffer(
                        destinationBase,
                        destination.count,
                        sourceBase,
                        source.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            guard written == size else { throw Failure.corruptEntry(name) }
            return Data(output)
        default:
            throw Failure.unsupportedCompression(method)
        }
    }

    /// The archive's own index, found by scanning back from the end because a
    /// trailing comment may follow it.
    static func endOfCentralDirectory(in bytes: [UInt8]) throws -> Int {
        let lastPossible = bytes.count - Signature.endOfCentralDirectorySize
        guard lastPossible >= 0 else { throw Failure.notAnArchive }
        guard let start = stride(from: lastPossible, through: 0, by: -1)
            .first(where: { (try? read32(bytes, $0)) == Signature.endOfCentralDirectory })
        else { throw Failure.notAnArchive }
        return start
    }

    /// A little-endian field, refusing a window that runs off the data.
    static func read16(_ bytes: [UInt8], _ offset: Int) throws -> Int {
        guard offset + 2 <= bytes.count else { throw Failure.truncated }
        return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    static func read32(_ bytes: [UInt8], _ offset: Int) throws -> Int {
        guard offset + 4 <= bytes.count else { throw Failure.truncated }
        return Int(bytes[offset])
            | Int(bytes[offset + 1]) << 8
            | Int(bytes[offset + 2]) << 16
            | Int(bytes[offset + 3]) << 24
    }
}
