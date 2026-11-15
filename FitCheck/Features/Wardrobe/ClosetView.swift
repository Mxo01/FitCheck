import SwiftUI
import SwiftData

/// The closet tab: garments in grid or list, multi-select and bulk delete.
/// Saved looks live in their own tab.
struct ClosetView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    @Query(sort: \ClothingItem.createdAt, order: .reverse)
    private var items: [ClothingItem]

    @State private var cellFrames = CellFrames()

    /// Set while a hold is being delivered, so the tap the button fires on
    /// release doesn't toggle back off what the hold just selected.
    @State private var holdInProgress = false

    private var visibleItems: [ClothingItem] {
        guard let filter = app.filter else { return items }
        return items.filter { $0.category == filter }
    }

    private var visibleIDs: Set<PersistentIdentifier> {
        Set(visibleItems.map(\.persistentModelID))
    }

    var body: some View {
        @Bindable var app = app

        ScrollView {
            itemsSection
        }
        .scrollIndicators(.hidden)
        // Only while a hold is live. The recognizer runs simultaneously with
        // the scroll view's pan — that is what keeps flicks scrolling — but
        // once the press has been recognised the finger is selecting, not
        // scrolling, and leaving the pan enabled made the list slide away
        // under the drag instead of picking up rows.
        .scrollDisabled(holdInProgress)
        // Selection only ever covers what is on screen. Switching the filter
        // mid-selection used to keep the hidden garments selected, and
        // "Delete" took them too.
        .onChange(of: app.filter) {
            guard app.isSelecting else { return }
            let visible = visibleIDs
            app.selectedIDs.formIntersection(visible)
        }
        .sensoryFeedback(.selection, trigger: app.isSelecting)
        // Lives here rather than at the root: it only belongs to this tab, and
        // the system tab bar already reserves the space beneath it.
        .overlay(alignment: .bottomTrailing) {
            if !app.isSelecting {
                Button { app.addFlow = .camera } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.accentForeground)
                        .frame(width: 60, height: 60)
                        .background(theme.accent, in: .circle)
                        .shadow(color: .black.opacity(0.28), radius: 13, y: 10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l("Add garment", table: "Wardrobe"))
                .padding(.trailing, 22)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: Items

    private var itemsSection: some View {
        VStack(spacing: 0) {
            filterChips
                .padding(.top, 14)

            HStack {
                Text(countLabel)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foregroundTertiary)
                Spacer()
                layoutToggle
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            if visibleItems.isEmpty {
                // Two different nothings: an empty closet is a first-run
                // state, an empty filter is a dead end the user can back out
                // of. Showing "your closet is empty" over a closet with five
                // garments in it was simply wrong.
                if let filter = app.filter, !items.isEmpty {
                    emptyFilter(filter)
                } else {
                    emptyCloset
                }
            } else if app.layout == .grid {
                itemGrid
            } else {
                itemList
            }
        }
        .environment(cellFrames)
        // One recognizer for the whole grid: it hit-tests the cell frames
        // itself, so the cells stay plain buttons and the scroll view keeps
        // its own pan.
        .gesture(
            HoldAndDragSelect(
                onBegan: { point in beginSelecting(at: point) },
                onMoved: { point in extendSelection(to: point) },
                onEnded: {
                    // A short grace period rather than an assumption about
                    // ordering: the button's tap and the recognizer's end
                    // both arrive on release, in no guaranteed order, and
                    // clearing on the very next turn made whichever came
                    // second win at random. Clearing here at all — rather
                    // than only in `tap` — is what stops a hold the user
                    // drags away from leaving the flag armed against a
                    // later, genuine tap.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        holdInProgress = false
                    }
                }
            )
        )
    }

    /// Doubles as the selection read-out, which the page title used to carry.
    private var countLabel: String {
        guard app.isSelecting else {
            return l("\(visibleItems.count) items · background removed on device", table: "Wardrobe")
        }
        let count = app.selectedIDs.count
        guard count > 0 else { return l("Tap garments to select them", table: "Wardrobe") }
        return l("\(count) selected", table: "Wardrobe")
    }

    /// A glass chip's specular edge and shadow render outside its own frame,
    /// and this scroll view's clip cut them off in a straight line across the
    /// width. Padding the content could not hide it — the shadow reaches
    /// further than any workable inset — so the clip is lifted here.
    ///
    /// Safe to lift only because the enclosing vertical scroll view still
    /// clips: disabling it *there* is what let rows ride over the status bar.
    private var filterChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                FilterChip(label: l("All", table: "Wardrobe"), isSelected: app.filter == nil) {
                    app.filter = nil
                }
                ForEach(ClothingCategory.allCases) { category in
                    FilterChip(
                        label: category.localizedLabel(l),
                        isSelected: app.filter == category
                    ) {
                        app.filter = category
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    /// The system picker again, rather than a second hand-built thumb.
    ///
    /// Selected segment solid, unselected outlined — the same reading the tab
    /// bar gives. Both symbols are named in their base form and the variant is
    /// chosen per segment, because a control that forces `.fill` on its items
    /// ignores an explicitly outlined *name*; only the variant itself sticks.
    private var layoutToggle: some View {
        @Bindable var app = app

        return Picker(l("Layout", table: "Wardrobe"), selection: $app.layout) {
            layoutSymbol("square.grid.3x3", label: l("Grid layout", table: "Wardrobe"), layout: .grid)
                .tag(AppState.Layout.grid)
            layoutSymbol("rectangle.grid.1x2", label: l("List layout", table: "Wardrobe"), layout: .list)
                .tag(AppState.Layout.list)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 96)
    }

    private func layoutSymbol(_ symbol: String, label: String, layout: AppState.Layout) -> some View {
        Image(systemName: symbol)
            .environment(\.symbolVariants, app.layout == layout ? .fill : .none)
            .accessibilityLabel(label)
    }

    private var itemGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
            spacing: 10
        ) {
            ForEach(visibleItems) { item in
                ClosetGridCell(item: item, onTap: { tap(item) })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    private var itemList: some View {
        LazyVStack(spacing: 12) {
            ForEach(visibleItems) { item in
                ClosetListRow(item: item, onTap: { tap(item) })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    private var emptyCloset: some View {
        VStack(spacing: 10) {
            HangerIcon(size: 90)
            Text(l("Your closet is empty", table: "Wardrobe"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text(l("Tap the + button to add your first garment.", table: "Wardrobe"))
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                .frame(maxWidth: 240)
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity)
    }

    /// The closet has garments, just none in this category. Ends with a way
    /// back out rather than leaving the user to work out that a chip up there
    /// is what emptied the screen.
    private func emptyFilter(_ category: ClothingCategory) -> some View {
        VStack(spacing: 10) {
            CategoryGlyph(category: category, size: 54)
                .frame(height: 72)
            Text(l("No \(category.localizedLabel(l).lowercased(with: l.locale)) yet", table: "Wardrobe"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text(l("You have \(items.count) garments in other categories.", table: "Wardrobe"))
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                .frame(maxWidth: 240)

            Button(l("Show all garments", table: "Wardrobe")) {
                withAnimation(.snappy) { app.filter = nil }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.blue)
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity)
    }

    // MARK: Actions

    /// A hold selects the garment it started on, the way Photos does — landing
    /// in selection mode with nothing selected would make the gesture feel
    /// like it half-worked.
    private func beginSelecting(at point: CGPoint) {
        guard let id = cellFrames.item(at: point, among: visibleIDs) else { return }
        holdInProgress = true
        withAnimation(.snappy) {
            app.isSelecting = true
            app.selectedIDs.insert(id)
        }
    }

    /// The drag only ever adds. Toggling would make a finger that wanders back
    /// over its own trail undo the selection it just made.
    private func extendSelection(to point: CGPoint) {
        guard app.isSelecting, let id = cellFrames.item(at: point, among: visibleIDs) else { return }
        app.selectedIDs.insert(id)
    }

    private func tap(_ item: ClothingItem) {
        guard !holdInProgress else {
            holdInProgress = false
            return
        }
        if app.isSelecting {
            let id = item.persistentModelID
            if app.selectedIDs.contains(id) {
                app.selectedIDs.remove(id)
            } else {
                app.selectedIDs.insert(id)
            }
        } else {
            app.detailItem = item
        }
    }
}
