import Foundation
import SwiftData

/// A single wardrobe item, stored locally via SwiftData.
@Model
final class ClothingItem {
    var name: String
    var category: ClothingCategory
    var imageData: Data?
    var isFavorite: Bool
    var lastWornDate: Date?
    var createdAt: Date

    init(
        name: String,
        category: ClothingCategory,
        imageData: Data? = nil,
        isFavorite: Bool = false,
        lastWornDate: Date? = nil,
        createdAt: Date = .now
    ) {
        self.name = name
        self.category = category
        self.imageData = imageData
        self.isFavorite = isFavorite
        self.lastWornDate = lastWornDate
        self.createdAt = createdAt
    }
}

enum ClothingCategory: String, Codable, CaseIterable, Identifiable {
    case top
    case bottom
    case outerwear
    case shoes
    case accessory

    var id: String { rawValue }
}
