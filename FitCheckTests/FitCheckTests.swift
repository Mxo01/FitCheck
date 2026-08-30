import Testing
@testable import FitCheck

struct FitCheckTests {
    @Test func clothingItemDefaults() {
        let item = ClothingItem(name: "T-Shirt", category: .top)
        #expect(item.name == "T-Shirt")
        #expect(item.category == .top)
        #expect(item.isFavorite == false)
    }
}
