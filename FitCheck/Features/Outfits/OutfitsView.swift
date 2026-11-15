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
    @Environment(\.localization) private var l

    @Query(sort: \Outfit.createdAt, order: .reverse)
    private var outfits: [Outfit]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 13pt at the default setting — the count reads at footnote's size, the
    /// nearest style to it.
    @ScaledMetric(relativeTo: .footnote) private var countSize: CGFloat = 13
    /// 17pt semibold: the empty state's headline sits at body's size, so body
    /// carries its scaling.
    @ScaledMetric(relativeTo: .body) private var emptyTitleSize: CGFloat = 17
    /// 14pt — between footnote's 13 and subheadline's 15; the nearer of the
    /// two carries the sentence, as the header's count already does.
    @ScaledMetric(relativeTo: .footnote) private var emptyBodySize: CGFloat = 14

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                // One format key with plural variations in both languages:
                // "1 look salvato" and "3 look salvati" are two forms, not two
                // fragments concatenated at the call site.
                Text(l("\(outfits.count) saved look", table: "Outfits"))
                    .font(.system(size: countSize))
                    .foregroundStyle(theme.foregroundTertiary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            if outfits.isEmpty {
                // Scrolls rather than sitting under a spacer: at AX5 the icon,
                // the headline and the sentence are taller than the space left
                // below the count, and a spacer would push the last line off
                // the screen instead of letting it move.
                ScrollView {
                    emptyState
                }
                .scrollIndicators(.hidden)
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
                        Button(l("Wore it", table: "Outfits"), systemImage: "checkmark") {
                            markWorn(outfit)
                        }
                        .tint(Theme.green)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(l("Delete", table: "Outfits"), systemImage: "trash", role: .destructive) {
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
            Text(l("No saved outfits", table: "Outfits"))
                .font(.system(size: emptyTitleSize, weight: .semibold))
                .foregroundStyle(theme.foreground)
                .multilineTextAlignment(.center)
            Text(l("Tap the heart on a generated look to keep it here.", table: "Outfits"))
                .font(.system(size: emptyBodySize))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                // 240pt at the default setting keeps the sentence off the
                // edges; past `xxLarge` that column would be a few characters
                // wide, so the cap lifts and the sentence uses the screen.
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : 240)
        }
        .padding(.top, 60)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }

    private func markWorn(_ outfit: Outfit) {
        let now = Date.now
        for item in outfit.items { item.markWorn(on: now) }
        try? (outfit.modelContext ?? context).save()
        app.showToast(.success, l("Marked as worn", table: "Outfits"), outfit.name)
    }

    private func delete(_ outfit: Outfit) {
        let context = outfit.modelContext ?? self.context
        let name = outfit.name

        app.confirm(
            message: l(
                "“\(name)” will be removed from your saved outfits. The garments stay in your closet.",
                table: "Outfits"
            ),
            action: l("Delete Outfit", table: "Outfits")
        ) {
            if outfit.persistentModelID == app.savedOutfitID { app.savedOutfitID = nil }
            context.delete(outfit)
            try? context.save()
            app.showToast(.success, l("Outfit deleted", table: "Outfits"), name)
        }
    }
}
