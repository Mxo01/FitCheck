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

    /// The season and the covered area are read off the photograph by Apple
    /// Intelligence; the role is the wearer's override of the one the category
    /// implies. All three are editable by hand.
    ///
    /// Optional so an existing store migrates without a version plan, and so
    /// a garment saved before these existed is *recognisably* unset. A fixed
    /// default could not be told apart from a real reading: every migrated
    /// pair of shoes used to come back as an essential that covers the upper
    /// body. Unset stays unset — the stylist is told so, and judges that
    /// garment from its category and name. For `roleRaw` an unset value means
    /// no override: the category's own role stands in.
    var seasonRaw: String?
    var bodyAreaRaw: String?
    var roleRaw: String?

    /// Photos are large blobs; keeping them out of the row keeps closet
    /// queries from dragging every image into memory.
    @Attribute(.externalStorage) var imageData: Data?
    @Attribute(.externalStorage) var originalImageData: Data?

    var wornCount: Int
    var lastWornDate: Date?
    var createdAt: Date

    /// The saved looks holding this garment.
    ///
    /// This is not for the interface to read: it is the other end of
    /// `Outfit.items`, and it is what keeps a garment wearable in several
    /// looks at once. Without it the link is one-sided, and SwiftData resolves
    /// it on the next save by moving the shared row to the newer look — the
    /// older look then reads back empty from a fresh context even though the
    /// outfit on screen still shows the garment beside its name.
    ///
    /// Nullifies in both directions, the way the delete-confirmation copy
    /// promises: removing a garment leaves its looks minus that piece, and
    /// removing a look never removes the garment.
    @Relationship(deleteRule: .nullify, inverse: \Outfit.items)
    var outfits: [Outfit] = []

    init(
        name: String,
        category: ClothingCategory,
        warmth: Warmth,
        season: Season? = nil,
        bodyArea: BodyArea? = nil,
        role: GarmentRole? = nil,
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
        self.seasonRaw = season?.rawValue
        self.bodyAreaRaw = bodyArea?.rawValue
        self.roleRaw = role?.rawValue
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
        get { Warmth.read(warmthRaw) ?? .light }
        set { warmthRaw = newValue.rawValue }
    }

    var season: Season? {
        get { seasonRaw.flatMap(Season.init(rawValue:)) }
        set { seasonRaw = newValue?.rawValue }
    }

    var bodyArea: BodyArea? {
        get { bodyAreaRaw.flatMap(BodyArea.init(rawValue:)) }
        set { bodyAreaRaw = newValue?.rawValue }
    }

    /// Whether a look needs one of these, may take one, or only reaches for it
    /// when the day asks: the wearer's override when there is one, otherwise
    /// the role the category implies.
    ///
    /// A category is enough for almost every garment — a shirt is an essential,
    /// a coat goes over it, a belt is decoration — which is why the mapping is
    /// the default rather than a guess the model has to make from one
    /// photograph. The pickers on the review and detail screens store a choice
    /// here when the wearer disagrees, and clearing it returns the category's
    /// answer. Kept optional-shaped so every existing reader keeps its
    /// nil-check; `category.role` means it is never actually nil.
    var role: GarmentRole? {
        get { roleRaw.flatMap(GarmentRole.init(rawValue:)) ?? category.role }
        set { roleRaw = newValue?.rawValue }
    }

    /// The bytes to render for this garment: the cut-out when there is one,
    /// otherwise the untouched capture.
    ///
    /// Choosing "Keep original photo" after a failed segmentation leaves
    /// `imageData` empty, and reading only that field showed a placeholder
    /// tile for a garment whose photo was sitting right there.
    var displayImageData: Data? { imageData ?? originalImageData }

    /// "Worn 6 times" — the badge shown on the detail sheet, in the language
    /// `l` resolved.
    ///
    /// The count is a catalog argument rather than an interpolated word so a
    /// language that inflects can say "1 time" and "6 times" itself.
    func wornLabel(_ l: Localization) -> String {
        l("Worn \(wornCount) times", table: "Models")
    }

    /// "Today", "12 Aug", or "Never", with the copy and the date in `l`.
    func lastWornLabel(_ l: Localization) -> String {
        guard let lastWornDate else { return l("Never", table: "Models") }
        // Whether a wear counts as today is a calendar question, not a
        // formatting one: the locale changes how the date is written, never
        // which day it falls on.
        if Calendar.current.isDateInToday(lastWornDate) { return l("Today", table: "Models") }
        return lastWornDate.formatted(
            .dateTime.day().month(.abbreviated).locale(l.locale)
        )
    }

    /// Subtitle in the list layout: "Tops · warm · worn 11 times".
    ///
    /// The warmth is lowercased in `l.locale` because case mapping is a
    /// language rule — Turkish spells the dotless i, Italian does not. Both
    /// halves are catalog copy, so the joined line is one format key rather
    /// than fragments glued together.
    func metaLabel(_ l: Localization) -> String {
        let categoryCopy = category.localizedLabel(l)
        let warmthCopy = warmth.localizedLabel(l).lowercased(with: l.locale)
        return l("\(categoryCopy) · \(warmthCopy) · worn \(wornCount) times", table: "Models")
    }

    /// How many days since this was last worn, used to bias generation away
    /// from garments worn recently. `nil` means never worn.
    ///
    /// Counted in calendar days, the way `lastWornLabel` reads them. Counting
    /// 24-hour periods called a garment worn at 22:00 last night "worn today"
    /// at 09:00 this morning.
    var daysSinceWorn: Int? {
        guard let lastWornDate else { return nil }
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: lastWornDate),
            to: calendar.startOfDay(for: .now)
        ).day
    }

    /// Records a wear. Feeds the recency the stylist reads, and the history
    /// Settings can reset.
    func markWorn(on date: Date = .now) {
        wornCount += 1
        lastWornDate = date
    }
}

// MARK: - Category

/// A stored value with an English form for the model and a localised one for
/// the screen.
///
/// The two are deliberately separate: the stylist prompt, the closet export and
/// the stored raw values read `label`, while a picker or a caption asks for
/// `localizedLabel(_:)`. One protocol rather than a key-path argument per call
/// site keeps a new attribute to one conformance.
protocol LocalizedLabel {
    func localizedLabel(_ l: Localization) -> String
}

/// The kinds of garment the closet sorts by.
///
/// A category says what a thing *is*, plus the one thing that follows from it:
/// the role a garment of that kind plays in a look. That role is a default, and
/// a garment can override it when the wearer disagrees.
enum ClothingCategory: String, Codable, CaseIterable, Identifiable, Sendable, LocalizedLabel {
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

    /// The category as the interface writes it. `label` stays English: the
    /// stylist prompt, the closet export and the stored raw value read it.
    func localizedLabel(_ l: Localization) -> String {
        switch self {
        case .outerwear: l("Outerwear", table: "Models")
        case .tops: l("Tops", table: "Models")
        case .bottoms: l("Bottoms", table: "Models")
        case .shoes: l("Shoes", table: "Models")
        case .hats: l("Hats", table: "Models")
        case .scarves: l("Scarves", table: "Models")
        case .glasses: l("Glasses", table: "Models")
        case .jewellery: l("Jewellery", table: "Models")
        case .belts: l("Belts", table: "Models")
        case .socks: l("Socks", table: "Models")
        }
    }

    /// The role a garment of this kind plays in a look, unless the wearer
    /// overrides it on the garment itself.
    ///
    /// Every top, bottom and pair of shoes is required for a complete look,
    /// outerwear goes over them, and everything worn as decoration or hosiery
    /// is optional. That follows from what the garment is, so it needs no look
    /// at a photograph — and the override exists for the garments a category
    /// cannot tell apart, not because the default is unreliable.
    var role: GarmentRole {
        switch self {
        case .tops, .bottoms, .shoes: .essential
        case .outerwear: .layer
        case .hats, .scarves, .glasses, .jewellery, .belts, .socks: .accessory
        }
    }

    /// The order the collage stacks garments in — outerwear behind, shoes in
    /// front. This is z-order for a picture, not a judgement about what to
    /// wear: anything outside the list is drawn after it rather than dropped.
    static let layeringOrder: [ClothingCategory] = [.outerwear, .tops, .bottoms, .shoes]
}

// MARK: - Warmth

/// How much insulation a garment provides.
///
/// Four levels, and no "All season": that value answered a question about the
/// year while sitting in the insulation scale, and it gave the model a way to
/// skip judging warmth entirely. Stores and exports written while it existed
/// still spell it, so `read(_:)` translates it rather than dropping it.
///
/// The labels are the whole point: they are what the stylist model reads to
/// judge a garment against the day. Nothing here compares them numerically —
/// deciding that "Warm" suits 8°C is the model's call, not a table's.
enum Warmth: String, Codable, CaseIterable, Identifiable, Sendable, LocalizedLabel {
    case light = "Light"
    case midLayer = "Mid layer"
    case warm = "Warm"
    case heavy = "Heavy"

    var id: String { rawValue }
    var label: String { rawValue }

    /// The fifth level the scale used to carry, before it shrank to the four a
    /// garment can actually be read as. A closet exported then still spells it
    /// this way, so it is read rather than rejected.
    static let legacyAllSeason = "All season"

    /// The level a stored raw value names, or `nil` for one this app has no
    /// case for.
    ///
    /// The one rule both readers share: the model's getter falls back to
    /// `light` on `nil`, while the importer counts a `nil` as an entry it
    /// cannot store. A legacy "All season" is the least insulated level, so it
    /// reads as `light` instead of disappearing — the wearer chose a value the
    /// next export should not lose.
    static func read(_ rawValue: String?) -> Warmth? {
        guard let rawValue else { return nil }
        if rawValue == legacyAllSeason { return .light }
        return Warmth(rawValue: rawValue)
    }

    /// The warmth as the interface writes it. `label` stays English: this is
    /// the word the stylist model judges a garment by.
    func localizedLabel(_ l: Localization) -> String {
        switch self {
        case .light: l("Light", table: "Models")
        case .midLayer: l("Mid layer", table: "Models")
        case .warm: l("Warm", table: "Models")
        case .heavy: l("Heavy", table: "Models")
        }
    }
}

// MARK: - Season

/// The stretch of the year a garment is worth suggesting in.
///
/// Read off the photograph by Apple Intelligence alongside everything else: a
/// linen shirt and an oxford shirt are both "Tops", and only one of them
/// belongs in August.
enum Season: String, Codable, CaseIterable, Identifiable, Sendable, LocalizedLabel {
    case spring = "Spring"
    case summer = "Summer"
    case autumn = "Autumn"
    case winter = "Winter"
    case yearRound = "Year-round"

    var id: String { rawValue }
    var label: String { rawValue }

    /// The season as the interface writes it. `label` stays English: it is
    /// what the stylist prompt lists for a garment.
    func localizedLabel(_ l: Localization) -> String {
        switch self {
        case .spring: l("Spring", table: "Models")
        case .summer: l("Summer", table: "Models")
        case .autumn: l("Autumn", table: "Models")
        case .winter: l("Winter", table: "Models")
        case .yearRound: l("Year-round", table: "Models")
        }
    }
}

// MARK: - Body area

/// What part of the body a garment covers.
///
/// This is what lets the model tell a complete look from a pile of clothes
/// without the app holding a list of what counts: two garments covering the
/// same area rarely go on together, and it needs no rule to see that.
enum BodyArea: String, Codable, CaseIterable, Identifiable, Sendable, LocalizedLabel {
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

    /// The covered area as the interface writes it. `label` stays English: the
    /// prompt it feeds answers which garments cover the same part of the body.
    func localizedLabel(_ l: Localization) -> String {
        switch self {
        case .head: l("Head", table: "Models")
        case .eyes: l("Eyes", table: "Models")
        case .neck: l("Neck", table: "Models")
        case .upperBody: l("Upper body", table: "Models")
        case .waist: l("Waist", table: "Models")
        case .lowerBody: l("Lower body", table: "Models")
        case .hands: l("Hands", table: "Models")
        case .feet: l("Feet", table: "Models")
        case .wholeBody: l("Whole body", table: "Models")
        }
    }
}

// MARK: - Role

/// What a garment contributes to a look.
///
/// The role starts from the category — every top is an essential, every coat a
/// layer, every belt an accessory — because that is the answer for almost every
/// garment. The override is real all the same: a waistcoat and a parka are both
/// outerwear and need not be the same decision, so the garment keeps the
/// wearer's own choice when they make one.
enum GarmentRole: String, Codable, CaseIterable, Identifiable, Sendable, LocalizedLabel {
    /// No complete outfit without one of these.
    case essential = "Essential"
    /// Worn over the essentials when the day calls for it.
    case layer = "Layer"
    /// Never required. Worn when the weather or the occasion invites it.
    case accessory = "Accessory"

    var id: String { rawValue }
    var label: String { rawValue }

    /// The role as the interface writes it. `label` stays English: it is the
    /// word the stylist reads to decide what a look still needs.
    func localizedLabel(_ l: Localization) -> String {
        switch self {
        case .essential: l("Essential", table: "Models")
        case .layer: l("Layer", table: "Models")
        case .accessory: l("Accessory", table: "Models")
        }
    }
}
