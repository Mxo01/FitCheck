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

    /// "Saved 30 Aug · 14°C overcast"
    var metaLabel: String {
        let date = createdAt.formatted(.dateTime.day().month(.abbreviated))
        return weatherSummary.isEmpty
            ? "Saved \(date)"
            : "Saved \(date) · \(weatherSummary)"
    }

    /// Items ordered the way the collage lays them out.
    ///
    /// Anything outside the layering order — a scarf, a belt — follows it
    /// rather than being dropped. The old version returned only the four
    /// layered categories, so a saved look with an accessory in it showed
    /// three tiles and quietly lost the fourth.
    var orderedItems: [ClothingItem] {
        let layered = ClothingCategory.layeringOrder.compactMap { category in
            items.first { $0.category == category }
        }
        let rest = items.filter { item in
            !layered.contains { $0.persistentModelID == item.persistentModelID }
        }
        return layered + rest
    }
}
