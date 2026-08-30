import SwiftUI

/// Top-level tab container: Home, Wardrobe, Settings — matching the app
/// structure described in the README.
struct RootView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }

            WardrobeView()
                .tabItem {
                    Label("Wardrobe", systemImage: "tshirt.fill")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [ClothingItem.self, Outfit.self], inMemory: true)
}
