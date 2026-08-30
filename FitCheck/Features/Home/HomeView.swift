import SwiftUI

/// Daily control center: current weather, today's suggested outfit, and
/// quick actions (Worn Today / Regenerate / Save to Favorites).
///
/// Placeholder pending the Claude Design implementation.
struct HomeView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Today's Outfit",
                systemImage: "sparkles",
                description: Text("Your smart outfit suggestion will appear here.")
            )
            .navigationTitle("Home")
        }
    }
}

#Preview {
    HomeView()
}
