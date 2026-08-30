import SwiftUI
import SwiftData

/// Digital wardrobe: grid of clothing items plus a gallery of saved outfits.
///
/// Placeholder pending the Claude Design implementation.
struct WardrobeView: View {
    @Query private var items: [ClothingItem]

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "Your Wardrobe is Empty",
                        systemImage: "tshirt",
                        description: Text("Add your first item to get started.")
                    )
                } else {
                    List(items) { item in
                        Text(item.name)
                    }
                }
            }
            .navigationTitle("Wardrobe")
        }
    }
}

#Preview {
    WardrobeView()
        .modelContainer(for: [ClothingItem.self, Outfit.self], inMemory: true)
}
