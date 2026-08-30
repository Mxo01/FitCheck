import Foundation
import SwiftData

/// A saved or generated combination of wardrobe items.
@Model
final class Outfit {
    var createdAt: Date
    var isFavorite: Bool
    var items: [ClothingItem]

    init(
        createdAt: Date = .now,
        isFavorite: Bool = false,
        items: [ClothingItem] = []
    ) {
        self.createdAt = createdAt
        self.isFavorite = isFavorite
        self.items = items
    }
}
