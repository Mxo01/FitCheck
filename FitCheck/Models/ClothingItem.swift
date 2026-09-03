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

    /// Everything below is read off the photograph by Apple Intelligence and
    /// then editable by hand. Defaults are declared so an existing store
    /// migrates without a version plan — SwiftData needs a value for a new
    /// non-optional attribute, and a garment saved before these existed reads
    /// as the neutral choice rather than failing to load.
    var seasonRaw: String = Season.yearRound.rawValue
    var bodyAreaRaw: String = BodyArea.upperBody.rawValue
    var roleRaw: String = GarmentRole.essential.rawValue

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
        season: Season = .yearRound,
        bodyArea: BodyArea = .upperBody,
        role: GarmentRole = .essential,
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
        self.seasonRaw = season.rawValue
        self.bodyAreaRaw = bodyArea.rawValue
        self.roleRaw = role.rawValue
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

    var season: Season {
        get { Season(rawValue: seasonRaw) ?? .yearRound }
        set { seasonRaw = newValue.rawValue }
    }

    var bodyArea: BodyArea {
        get { BodyArea(rawValue: bodyAreaRaw) ?? .upperBody }
        set { bodyAreaRaw = newValue.rawValue }
    }

    /// Whether a look needs one of these, may take one, or only reaches for it
    /// when the day asks.
    ///
    /// Read off the garment, not derived from its category. It used to be a
    /// `switch` over `ClothingCategory`, which meant the app decided that a
    /// waistcoat was an accessory before anything had looked at it — and made
    /// the answer the same for every garment in a category.
    var role: GarmentRole {
        get { GarmentRole(rawValue: roleRaw) ?? .essential }
        set { roleRaw = newValue.rawValue }
    }

    var isAccessory: Bool { role == .accessory }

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

/// The kinds of garment the closet sorts by.
///
/// A category says what a thing *is*, and nothing more. Whether a look needs
/// one lives on the garment as `role`, decided per garment by the model.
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

    /// The order the collage stacks garments in — outerwear behind, shoes in
    /// front. This is z-order for a picture, not a judgement about what to
    /// wear: anything outside the list is drawn after it rather than dropped.
    static let layeringOrder: [ClothingCategory] = [.outerwear, .tops, .bottoms, .shoes]
}

// MARK: - Warmth

/// How much insulation a garment provides.
///
/// The labels are the whole point: they are what the stylist model reads to
/// judge a garment against the day. Nothing here compares them numerically —
/// deciding that "Warm" suits 8°C is the model's call, not a table's.
enum Warmth: String, Codable, CaseIterable, Identifiable, Sendable {
    case light = "Light"
    case allSeason = "All season"
    case midLayer = "Mid layer"
    case warm = "Warm"
    case heavy = "Heavy"

    var id: String { rawValue }
    var label: String { rawValue }

}

// MARK: - Season

/// The stretch of the year a garment is worth suggesting in.
///
/// Read off the photograph by Apple Intelligence alongside everything else: a
/// linen shirt and an oxford shirt are both "Tops", and only one of them
/// belongs in August.
enum Season: String, Codable, CaseIterable, Identifiable, Sendable {
    case spring = "Spring"
    case summer = "Summer"
    case autumn = "Autumn"
    case winter = "Winter"
    case yearRound = "Year-round"

    var id: String { rawValue }
    var label: String { rawValue }
}

// MARK: - Body area

/// What part of the body a garment covers.
///
/// This is what lets the model tell a complete look from a pile of clothes
/// without the app holding a list of what counts: two garments covering the
/// same area rarely go on together, and it needs no rule to see that.
enum BodyArea: String, Codable, CaseIterable, Identifiable, Sendable {
    case head = "Head"
    case eyes = "Eyes"
    case neck = "Neck"
    case upperBody = "Upper body"
    case waist = "Waist"
    case lowerBody = "Lower body"
    case hands = "Hands"
    case feet = "Feet"
    case wholeBody = "Whole body"

    var id: String { rawValue }
    var label: String { rawValue }
}

// MARK: - Role

/// What a garment contributes to a look.
///
/// Per garment, not per category — a waistcoat and a parka are both outerwear
/// and are not the same kind of decision.
enum GarmentRole: String, Codable, CaseIterable, Identifiable, Sendable {
    /// No complete outfit without one of these.
    case essential = "Essential"
    /// Worn over the essentials when the day calls for it.
    case layer = "Layer"
    /// Never required. Worn when the weather or the occasion invites it.
    case accessory = "Accessory"

    var id: String { rawValue }
    var label: String { rawValue }
}
