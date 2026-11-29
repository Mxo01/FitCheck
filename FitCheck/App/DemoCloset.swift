import Foundation
import SwiftData

/// The wardrobe used for screenshots and renders, seeded with `-seedDemo`.
///
/// The garments themselves live in `Mocks/`, not in this file: a catalogue is
/// content, and thirty-nine entries written out in Swift meant recompiling the
/// app to change a colour name. This type only knows how to read that folder,
/// and only does so when the launch argument asks for it.
///
/// The photographs come from Unsplash, whose licence allows free use including
/// commercially — which is why they are there and a retailer's product shots
/// are not: those would carry someone else's copyright into whatever the
/// render is used for. Each one was cut out with
/// `VNGenerateForegroundInstanceMaskRequest`, the same Vision request the
/// add-garment flow runs, so the files are transparent exactly like a garment
/// the user photographs.
///
/// Separate from `-seedCloset` on purpose. That one is the five-garment
/// fixture the UI tests assert against down to the item count, and it must not
/// move because the screenshots want a fuller closet.
enum DemoCloset {

    /// What a seeding pass did, so the caller can tell an empty demo closet
    /// from an absent one. Silence was the old answer, and it read as a bug in
    /// the screenshot run rather than as a folder that never reached the bundle.
    enum Outcome: Equatable {
        case seeded(garments: Int)
        /// `Mocks/` is not in this build — the folder is local-only.
        case assetsUnavailable
    }

    /// Where the folder reference lands inside the app bundle.
    private static let folder = "Mocks"
    private static let garmentsFolder = "Mocks/Garments"

    /// Whether the demo wardrobe reached the bundle at all. The folder is
    /// local-only, so a tree without it builds and runs — it just has no
    /// closet to seed, and this is how a caller finds that out before asking.
    static var isBundled: Bool {
        catalogueURL != nil
    }

    /// The catalogue's own location, resolved once so `isBundled` and the
    /// loader cannot disagree about what "present" means.
    private static var catalogueURL: URL? {
        Bundle.main.url(
            forResource: "closet", withExtension: "json", subdirectory: folder
        )
    }

    /// The shape of `Mocks/closet.json`.
    ///
    /// `ClothingCategory` and `Warmth` are `Codable` over their own raw
    /// values, so the file spells them the way the rest of the app does —
    /// "Mid layer", not an index nobody can read.
    private struct Catalogue: Decodable {
        let garments: [Garment]
        let outfits: [Look]

        struct Garment: Decodable {
            let asset: String
            let name: String
            let category: ClothingCategory
            let warmth: Warmth
            /// Absent in an older catalogue; the model writes these for a real
            /// capture, and the seed file spells them out so a demo closet
            /// describes itself to the stylist as accurately as a photographed
            /// one does.
            let season: Season?
            let bodyArea: BodyArea?
            let role: GarmentRole?
            let colours: String
            let wornCount: Int
            /// Days since it was last worn. Absent reads as "Never".
            let lastWornDaysAgo: Int?
        }

        /// Named for what it is rather than `Outfit`, which is the SwiftData
        /// model this gets turned into.
        struct Look: Decodable {
            let name: String
            /// Garments by name, so the file doesn't carry indices that break
            /// the moment someone reorders the list.
            let garments: [String]
            let weather: String
        }
    }

    @discardableResult
    static func seed(into context: ModelContext) -> Outcome {
        guard let catalogue else { return .assetsUnavailable }

        var inserted: [String: ClothingItem] = [:]

        for garment in catalogue.garments {
            let item = ClothingItem(
                name: garment.name,
                category: garment.category,
                warmth: garment.warmth,
                // Absent reads as what the category implies, not as one
                // fixed answer for every garment.
                season: garment.season,
                bodyArea: garment.bodyArea,
                role: garment.role,
                colours: garment.colours,
                imageData: cutout(named: garment.asset),
                wornCount: garment.wornCount,
                lastWornDate: garment.lastWornDaysAgo.flatMap {
                    Calendar.current.date(byAdding: .day, value: -$0, to: .now)
                }
            )
            context.insert(item)
            inserted[garment.name] = item
        }

        for (index, look) in catalogue.outfits.enumerated() {
            context.insert(
                Outfit(
                    name: look.name,
                    createdAt: Calendar.current.date(
                        byAdding: .day, value: -(index + 1), to: .now
                    ) ?? .now,
                    weatherSummary: look.weather,
                    items: look.garments.compactMap { inserted[$0] }
                )
            )
        }

        try? context.save()

        return .seeded(garments: catalogue.garments.count)
    }

    private static var catalogue: Catalogue? {
        // Absent is not a failure: the folder is local-only, and `isBundled`
        // is what the screen reads to say so.
        guard let url = catalogueURL else { return nil }

        do {
            return try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: url))
        } catch {
            // Loud in debug, silent in release: a malformed catalogue should
            // stop whoever is editing it, not the person running the app. The
            // assertion stays — the file is there, so this is a defect.
            assertionFailure("\(folder)/closet.json could not be read: \(error)")
            return nil
        }
    }

    /// The bundled PNG, stored on the item the same way a real cut-out is —
    /// as bytes — so nothing downstream can tell a seeded garment from a
    /// photographed one.
    private static func cutout(named asset: String) -> Data? {
        guard let url = Bundle.main.url(
            forResource: asset, withExtension: "png", subdirectory: garmentsFolder
        ) else {
            assertionFailure("\(garmentsFolder)/\(asset).png is missing from the bundle")
            return nil
        }
        return try? Data(contentsOf: url)
    }
}
