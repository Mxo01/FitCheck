import Foundation
import SwiftData

/// A single garment in the closet, stored locally via SwiftData.
///
/// `imageData` holds the cut-out PNG produced by `GarmentSegmenter`;
/// `originalImageData` keeps the untouched capture so the user can fall back
/// to it when segmentation fails ("Keep original photo").
@Model
final class ClothingItem {
    var name: String
    var categoryRaw: String
    var warmthRaw: String
    var colours: String

    /// Photos are large blobs; keeping them out of the row keeps closet
    /// queries from dragging every image into memory.
    @Attribute(.externalStorage) var imageData: Data?
    @Attribute(.externalStorage) var originalImageData: Data?

    var wornCount: Int
    var lastWornDate: Date?
    var createdAt: Date

    init(
        name: String,
        category: ClothingCategory,
        warmth: Warmth,
        colours: String = "",
        imageData: Data? = nil,
        originalImageData: Data? = nil,
        wornCount: Int = 0,
        lastWornDate: Date? = nil,
        createdAt: Date = .now
    ) {
        self.name = name
        self.categoryRaw = category.rawValue
        self.warmthRaw = warmth.rawValue
        self.colours = colours
        self.imageData = imageData
        self.originalImageData = originalImageData
        self.wornCount = wornCount
        self.lastWornDate = lastWornDate
        self.createdAt = createdAt
    }

    /// SwiftData stores the raw string; these project it back to the enum.
    /// An unrecognised value falls back rather than trapping, so a schema
    /// change can never make the closet unopenable.
    var category: ClothingCategory {
        get { ClothingCategory(rawValue: categoryRaw) ?? .tops }
        set { categoryRaw = newValue.rawValue }
    }

    var warmth: Warmth {
        get { Warmth(rawValue: warmthRaw) ?? .allSeason }
        set { warmthRaw = newValue.rawValue }
    }

    /// The bytes to render for this garment: the cut-out when there is one,
    /// otherwise the untouched capture.
    ///
    /// Choosing "Keep original photo" after a failed segmentation leaves
    /// `imageData` empty, and reading only that field showed a placeholder
    /// tile for a garment whose photo was sitting right there.
    var displayImageData: Data? { imageData ?? originalImageData }

    /// "Worn 6×" — the badge shown on the detail sheet.
    var wornLabel: String { "Worn \(wornCount)×" }

    /// "Today", "12 Aug", or "Never".
    var lastWornLabel: String {
        guard let lastWornDate else { return "Never" }
        if Calendar.current.isDateInToday(lastWornDate) { return "Today" }
        return lastWornDate.formatted(.dateTime.day().month(.abbreviated))
    }

    /// Subtitle in the list layout: "Tops · warm · worn 11×".
    var metaLabel: String {
        "\(category.label) · \(warmth.label.lowercased()) · worn \(wornCount)×"
    }

    /// How many days since this was last worn, used to bias generation away
    /// from garments worn recently. `nil` means never worn.
    var daysSinceWorn: Int? {
        guard let lastWornDate else { return nil }
        return Calendar.current.dateComponents([.day], from: lastWornDate, to: .now).day
    }
}

// MARK: - Category

/// Mirrors the prototype's four categories. Generation treats tops, bottoms
/// and shoes as essentials; outerwear is optional and weather-dependent.
enum ClothingCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case outerwear = "Outerwear"
    case tops = "Tops"
    case bottoms = "Bottoms"
    case shoes = "Shoes"
    case hats = "Hats"
    case scarves = "Scarves"
    case glasses = "Glasses"
    case jewellery = "Jewellery"
    case belts = "Belts"
    case socks = "Socks"

    var id: String { rawValue }
    var label: String { rawValue }

    /// What a category contributes to a look, which is what decides whether
    /// generation must fill it, may fill it, or only reaches for it when the
    /// day or the occasion asks.
    enum Role {
        /// No outfit without one of each.
        case essential
        /// Weather-dependent layer.
        case layer
        /// Never required. Suggested only when a rule calls for it.
        case accessory
    }

    var role: Role {
        switch self {
        case .tops, .bottoms, .shoes: .essential
        case .outerwear: .layer
        case .hats, .scarves, .glasses, .jewellery, .belts, .socks: .accessory
        }
    }

    /// The order the collage and the generation checklist step through. Only
    /// the look itself — accessories are appended after it, in `allCases`
    /// order, once the rules have decided which of them belong.
    static let layeringOrder: [ClothingCategory] = [.outerwear, .tops, .bottoms, .shoes]

    /// A complete outfit needs one of each of these.
    static let essentials: [ClothingCategory] = [.tops, .bottoms, .shoes]

    static let accessories: [ClothingCategory] = allCases.filter { $0.role == .accessory }
}

// MARK: - Warmth

/// How much insulation a garment provides. Ordered coldest-suited last so
/// `rank` can be compared against a temperature band.
enum Warmth: String, Codable, CaseIterable, Identifiable, Sendable {
    case light = "Light"
    case allSeason = "All season"
    case midLayer = "Mid layer"
    case warm = "Warm"
    case heavy = "Heavy"

    var id: String { rawValue }
    var label: String { rawValue }

    var rank: Int {
        switch self {
        case .light: 0
        case .allSeason: 1
        case .midLayer: 2
        case .warm: 3
        case .heavy: 4
        }
    }

    /// The warmth band that suits a given feels-like temperature.
    /// Shifted by the user's cold-sensitivity setting before use.
    static func suited(toFeelsLike celsius: Double) -> ClosedRange<Int> {
        switch celsius {
        case ..<4: 3...4
        case 4..<11: 2...4
        case 11..<18: 1...3
        case 18..<25: 0...2
        default: 0...1
        }
    }
}
