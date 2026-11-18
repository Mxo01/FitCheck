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

    /// The look whose sheet is open. Held here rather than in `AppState`: it is
    /// this tab's own detail sheet, the way the closet keeps `detailItem`.
    @State private var selectedOutfit: Outfit?
    /// The sheet's own content height, so its detent fits what it draws — the
    /// same measure-then-present the weather and garment sheets use.
    @State private var lookSheetHeight: CGFloat = 320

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
        // The sheet is the only place a look is shown in full: the row is a
        // four-tile summary, and its "+N" pill only counts what it left out.
        // Both actions close the sheet first — the wear toast and the root's
        // confirm alert are presented above the tab, and a sheet still on
        // screen would be dismissed by them as a side effect — so the order is
        // the same every time.
        .sheet(item: $selectedOutfit) { outfit in
            SavedLookSheet(
                outfit: outfit,
                onWear: {
                    selectedOutfit = nil
                    markWorn(outfit)
                },
                onDelete: {
                    selectedOutfit = nil
                    delete(outfit)
                },
                measuredHeight: $lookSheetHeight
            )
            .fittedDetent(lookSheetHeight, minimum: 260)
            .presentationDragIndicator(.visible)
            .presentationBackground(theme.cardSecondary)
        }
    }

    /// A real `List`, purely so the rows get the system's trailing swipe —
    /// `swipeActions` exists nowhere else, and a hand-rolled drag would miss
    /// the full-swipe, the rubber-banding and the VoiceOver actions that come
    /// with it. The list's own chrome is stripped back to the card layout the
    /// rest of the app uses.
    ///
    /// The identifier is what tells the shell's swipe reader that the rows under
    /// a finger here own their sideways drag, so it stands aside for them —
    /// and only for them: the closet's grid and list scroll the same way and
    /// still hand the drag to the shell.
    private var list: some View {
        List {
            ForEach(outfits) { outfit in
                // The row opens the look. The whole card is the target, and
                // the label and hint are said once for it instead of VoiceOver
                // walking the collage's four tiles before reaching the name.
                Button {
                    selectedOutfit = outfit
                } label: {
                    SavedOutfitRow(outfit: outfit)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(outfit.name), \(outfit.metaLabel(l))"))
                .accessibilityHint(l("Shows every piece in this look", table: "Outfits"))
                .accessibilityIdentifier("savedLook-\(outfit.name)")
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
        .accessibilityIdentifier(TabSwipePolicy.savedOutfitsListIdentifier)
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
