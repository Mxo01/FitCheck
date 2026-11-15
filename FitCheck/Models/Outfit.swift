import Foundation
import SwiftData

/// A saved look. Deleting a garment leaves the outfit in place minus that
/// piece — the confirm copy warns about exactly this ("Saved outfits using
/// them will lose those pieces"), so the relationship nullifies rather than
/// cascading.
@Model
final class Outfit {
    var name: String
    var createdAt: Date
    var weatherSummary: String

    @Relationship(deleteRule: .nullify)
    var items: [ClothingItem]

    init(
        name: String,
        createdAt: Date = .now,
        weatherSummary: String = "",
        items: [ClothingItem] = []
    ) {
        self.name = name
        self.createdAt = createdAt
        self.weatherSummary = weatherSummary
        self.items = items
    }

    /// "Saved 30 Aug · 14°C overcast", with the date formatted in `l.locale`.
    ///
    /// The locale is passed in rather than read from the environment: the
    /// caption follows the language the interface resolved, which is not
    /// always the device's own.
    ///
    /// Only the "Saved" copy and the date are localised. `weatherSummary` is
    /// the English conditions string the look recorded at save time
    /// (`WeatherSnapshot.summary`), and it stays as written: it is data, not
    /// copy, and re-reading it through today's language would claim a
    /// forecast the look never saw.
    func metaLabel(_ l: Localization) -> String {
        let date = createdAt.formatted(
            .dateTime.day().month(.abbreviated).locale(l.locale)
        )
        return weatherSummary.isEmpty
            ? l("Saved \(date)", table: "Models")
            : l("Saved \(date) · \(weatherSummary)", table: "Models")
    }

    /// Every item in the look, ordered the way the collage stacks them.
    ///
    /// The invariant is that ordering may reorder, never drop: each garment
    /// appears exactly once. Ranked categories come first in
    /// `ClothingCategory.layeringOrder`; two garments of the same category
    /// both survive, side by side in the order they were added; anything
    /// unranked — a scarf, a belt — follows the ranked pieces in `items`
    /// order.
    ///
    /// The old version took one item per ranked category, so a look with two
    /// tops or an accessory showed three tiles and quietly lost the rest.
    var orderedItems: [ClothingItem] {
        // `sorted` is not stable, so the original index is the tie-break.
        items.enumerated()
            .sorted { lhs, rhs in
                let lhsRank = Self.layeringRank(lhs.element.category)
                let rhsRank = Self.layeringRank(rhs.element.category)
                return lhsRank == rhsRank
                    ? lhs.offset < rhs.offset
                    : lhsRank < rhsRank
            }
            .map(\.element)
    }

    /// How many tiles a saved-outfit collage shows. Everything past this is
    /// summarised in the "+N" pill.
    static let collageTileLimit = 4

    /// The tiles the collage draws, and how many garments they leave out.
    ///
    /// A view cannot summarise what it cannot count, and the row's own body is
    /// unreachable from the unit target — so the split lives here, where the
    /// ordering rule already does.
    func collage(limit: Int = Outfit.collageTileLimit) -> (visible: [ClothingItem], overflow: Int) {
        // Read once: `orderedItems` walks the relationship.
        let ordered = orderedItems
        let visible = Array(ordered.prefix(limit))
        return (visible, ordered.count - visible.count)
    }

    /// Where a category sits in the layering order. Unranked categories sort
    /// past every ranked one instead of being filtered out.
    private static func layeringRank(_ category: ClothingCategory) -> Int {
        ClothingCategory.layeringOrder.firstIndex(of: category)
            ?? ClothingCategory.layeringOrder.count
    }
}
