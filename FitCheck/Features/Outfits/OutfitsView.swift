import SwiftUI
import SwiftData

/// Saved looks, as their own tab.
///
/// These used to be the second half of a segmented control inside the closet.
/// A tab says the same thing without spending a control on it, and the bar
/// already names the destination — so this screen carries no title of its own.
struct OutfitsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context

    @Query(sort: \Outfit.createdAt, order: .reverse)
    private var outfits: [Outfit]

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("\(outfits.count) saved look\(outfits.count == 1 ? "" : "s")")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foregroundTertiary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            if outfits.isEmpty {
                emptyState
                Spacer()
            } else {
                list
            }
        }
    }

    /// A real `List`, purely so the rows get the system's trailing swipe —
    /// `swipeActions` exists nowhere else, and a hand-rolled drag would miss
    /// the full-swipe, the rubber-banding and the VoiceOver actions that come
    /// with it. The list's own chrome is stripped back to the card layout the
    /// rest of the app uses.
    private var list: some View {
        List {
            ForEach(outfits) { outfit in
                SavedOutfitRow(outfit: outfit)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    // Wearing a saved look is the natural moment to record
                    // it — and the record is what keeps the stylist from
                    // suggesting the same pieces again tomorrow.
                    .swipeActions(edge: .leading) {
                        Button("Wore it", systemImage: "checkmark") {
                            markWorn(outfit)
                        }
                        .tint(Theme.green)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            delete(outfit)
                        }
                        // The destructive role would paint itself red, but the
                        // app's black accent tint reaches the swipe action and
                        // wins — leaving a black button for a delete.
                        .tint(Theme.red)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            HangerIcon(size: 90)
            Text("No saved outfits")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text("Tap the heart on a generated look to keep it here.")
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                .frame(maxWidth: 240)
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity)
    }

    private func markWorn(_ outfit: Outfit) {
        let now = Date.now
        for item in outfit.items { item.markWorn(on: now) }
        try? (outfit.modelContext ?? context).save()
        app.showToast(.success, "Marked as worn", outfit.name)
    }

    private func delete(_ outfit: Outfit) {
        let context = outfit.modelContext ?? self.context
        let name = outfit.name

        app.confirm(
            message: "“\(name)” will be removed from your saved outfits. The garments stay in your closet.",
            action: "Delete Outfit"
        ) {
            if outfit.persistentModelID == app.savedOutfitID { app.savedOutfitID = nil }
            context.delete(outfit)
            try? context.save()
            app.showToast(.success, "Outfit deleted", name)
        }
    }
}
