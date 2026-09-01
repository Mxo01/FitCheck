import Foundation

/// Writes the closet to a ZIP: one PNG per garment plus a JSON index.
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
        let colours: String
        let wornCount: Int
        let lastWorn: String?
        let image: String?
    }

    private struct Index: Encodable {
        let app = "Fit Check"
        let version = 1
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
            let filename = "\(String(format: "%03d", index + 1))_\(slug).png"
            let data = item.imageData ?? item.originalImageData

            return Payload(
                filename: filename,
                imageData: data,
                entry: IndexEntry(
                    name: item.name,
                    category: item.category.label,
                    warmth: item.warmth.label,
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
