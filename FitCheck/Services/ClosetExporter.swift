import Foundation

/// Writes the closet to a ZIP: one image per garment (the PNG cut-out, or the
/// JPEG capture for a garment labelled by hand) plus a JSON index.
///
/// The settings copy promises exactly this, so the format is part of the
/// contract. Nothing is uploaded — the archive lands in the app's temporary
/// directory for the share sheet to hand on.
enum ClosetExporter {

    /// One entry in `index.json`.
    private struct IndexEntry: Encodable {
        let name: String
        let category: String
        let warmth: String
        /// `nil` when nothing was recorded for the garment.
        let season: String?
        let covers: String?
        let role: String?
        let colours: String
        let wornCount: Int
        let lastWorn: String?
        let image: String?
    }

    private struct Index: Encodable {
        let app = "Fit Check"
        /// 2 added season, covers and role, and named images by their real
        /// format rather than calling every one a PNG.
        let version = 2
        let exportedAt: Date
        let garments: [IndexEntry]
    }

    /// Snapshot of one garment, taken on the main actor so the SwiftData
    /// models never cross into the file-writing task.
    private struct Payload: Sendable {
        let filename: String
        let imageData: Data?
        let entry: IndexEntry
    }

    @MainActor
    static func export(items: [ClothingItem]) async throws -> URL {
        let payloads = items.enumerated().map { index, item -> Payload in
            let slug = item.name
                .lowercased()
                .replacingOccurrences(of: " ", with: "_")
                .filter { $0.isLetter || $0.isNumber || $0 == "_" }
            let data = item.imageData ?? item.originalImageData
            // A hand-labelled garment has only its original capture, which is
            // a JPEG. Naming it `.png` made a file nothing would open.
            let ext = data.map(Self.fileExtension(for:)) ?? "png"
            let filename = "\(String(format: "%03d", index + 1))_\(slug).\(ext)"

            return Payload(
                filename: filename,
                imageData: data,
                entry: IndexEntry(
                    name: item.name,
                    category: item.category.label,
                    warmth: item.warmth.label,
                    season: item.season?.label,
                    covers: item.bodyArea?.label,
                    role: item.role?.label,
                    colours: item.colours,
                    wornCount: item.wornCount,
                    lastWorn: item.lastWornDate?.ISO8601Format(),
                    image: data == nil ? nil : filename
                )
            )
        }

        return try await Task.detached(priority: .userInitiated) {
            try write(payloads)
        }.value
    }

    /// Reads the format off the bytes themselves: cut-outs are PNG, original
    /// captures JPEG, and older garments may hold either in either field.
    private static func fileExtension(for data: Data) -> String {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        let jpegSignature: [UInt8] = [0xFF, 0xD8, 0xFF]
        let head = [UInt8](data.prefix(4))
        if head.starts(with: pngSignature) { return "png" }
        if head.starts(with: jpegSignature) { return "jpg" }
        return "img"
    }

    private static func write(_ payloads: [Payload]) throws -> URL {
        let fileManager = FileManager.default
        let staging = fileManager.temporaryDirectory
            .appending(path: "FitCheckExport-\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        for payload in payloads {
            guard let data = payload.imageData else { continue }
            try data.write(to: staging.appending(path: payload.filename))
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let index = Index(exportedAt: .now, garments: payloads.map(\.entry))
        try encoder.encode(index).write(to: staging.appending(path: "index.json"))

        // `FileManager` has no zip primitive; `NSFileCoordinator`'s
        // `.forUploading` option produces one for a directory.
        let destination = fileManager.temporaryDirectory
            .appending(path: "FitCheck-Closet-\(Date.now.formatted(.iso8601.year().month().day())).zip")
        try? fileManager.removeItem(at: destination)

        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(
            readingItemAt: staging,
            options: .forUploading,
            error: &coordinatorError
        ) { zipped in
            do {
                try fileManager.copyItem(at: zipped, to: destination)
            } catch {
                copyError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
        return destination
    }
}
