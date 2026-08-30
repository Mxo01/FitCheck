import SwiftUI
import SwiftData

@main
struct FitCheckApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [ClothingItem.self, Outfit.self])
    }
}
