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

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: Metrics
    //
    // Every number below is exactly the point size it replaces, so the default
    // render does not move; each scales from the style its text belongs to.

    /// The add button's resting diameter. It is also a hit area well above
    /// `Theme.minHitArea`'s 44, and it grows from `.title2` — the style the
    /// plus inside it is set in — so the glyph never outgrows its circle.
    @ScaledMetric(relativeTo: .title2) private var addButtonSize: CGFloat = 60
    @ScaledMetric(relativeTo: .title2) private var addGlyphSize: CGFloat = 24
    /// The gap the add button keeps from the bottom edge. The clearance below
    /// is its diameter plus this margin, so the two cannot drift apart.
    private let addButtonMargin: CGFloat = 16
    /// The add button's diameter (60) plus its 16pt margin: the room the grid
    /// and the list owe under their last cell, or nothing scrolled to the
    /// bottom can get a row's meta line out from under the circle. Scaled from
    /// `.title2` like `addButtonSize`, so the clear space grows with the
    /// button. Conditional — see `contentBottomInset` — for the same reason as
    /// `HomeView`'s clearance: at the default size it adds height below the
    /// fold and moves nothing on screen, and it is only owed while a button
    /// actually floats over the content.
    @ScaledMetric(relativeTo: .title2) private var addButtonClearance: CGFloat = 76
    /// 13pt: the count line sits at footnote's size.
    @ScaledMetric(relativeTo: .footnote) private var countSize: CGFloat = 13
    /// 17pt semibold, the empty states' headline.
    @ScaledMetric(relativeTo: .body) private var emptyTitleSize: CGFloat = 17
    /// 14pt sits between footnote's 13 and subheadline's 15; the closer of the
    /// two by the body copy it sits under is footnote.
    @ScaledMetric(relativeTo: .footnote) private var emptyBodySize: CGFloat = 14
    /// 15pt, the "Show all garments" link.
    @ScaledMetric(relativeTo: .subheadline) private var linkSize: CGFloat = 15
    /// The segmented toggle's 96pt width. Its two segments are symbols drawn
    /// at the body size, so the control has to widen as they grow.
    @ScaledMetric(relativeTo: .body) private var layoutToggleWidth: CGFloat = 96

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
                        .font(.system(size: addGlyphSize, weight: .semibold))
                        .foregroundStyle(theme.accentForeground)
                        .frame(width: addButtonSize, height: addButtonSize)
                        .background(theme.accent, in: .circle)
                        .shadow(color: .black.opacity(0.28), radius: 13, y: 10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l("Add garment", table: "Wardrobe"))
                .padding(.trailing, 22)
                .padding(.bottom, addButtonMargin)
            }
        }
    }

    // MARK: Items

    /// What the grid and the list keep under their last cell.
    ///
    /// The 24pt is the breathing room they have always had. The add button's
    /// footprint joins it only while that button is on screen: in selection
    /// mode the toolbar replaces it, so the inset would be empty space under a
    /// page that has nothing to clear. Same condition as the overlay that draws
    /// the button, rather than a second rule that could drift from it.
    private var contentBottomInset: CGFloat {
        let restingInset: CGFloat = 24
        return app.isSelecting ? restingInset : restingInset + addButtonClearance
    }

    private var itemsSection: some View {
        VStack(spacing: 0) {
            filterChips
                .padding(.top, 14)

            headerRow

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

    /// The count line and the layout toggle.
    ///
    /// One row down to the default setting, two past it: at the accessibility
    /// sizes "12 items · background removed on device" is wider than half the
    /// screen, and squeezing it beside a toggle that is still a hardware-sized
    /// control leaves three words a line. Past `xxLarge` the count takes the
    /// full width and the toggle drops under it, right-aligned where it was.
    /// A vertical stack rather than a horizontal scroll: neither of the two is
    /// a list to browse, and a toggle that can be scrolled out of reach is a
    /// control the user cannot find.
    @ViewBuilder
    private var headerRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                countText
                HStack {
                    Spacer(minLength: 0)
                    layoutToggle
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        } else {
            HStack {
                countText
                Spacer()
                layoutToggle
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
    }

    private var countText: some View {
        Text(countLabel)
            .font(.system(size: countSize))
            .foregroundStyle(theme.foregroundTertiary)
            // No line cap: the sentence is the page's one read-out, so at the
            // accessibility sizes it wraps to as many lines as it needs rather
            // than ending in an ellipsis.
            .fixedSize(horizontal: false, vertical: true)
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
    ///
    /// The chips scroll rather than wrap, by design and now for the
    /// accessibility sizes too: at AX5 one category name is wider than the
    /// screen, and a wrapping row would stack six capsules into a wall above
    /// the closet. A scroll keeps the row one tap deep.
    ///
    /// Every chip is pinned to its own label's width. A chip left free to
    /// accept the width it is offered is a chip whose text can be compressed,
    /// and at the accessibility sizes that turned "Giacche e Giubbotti" into
    /// "Giacche e Giub…" — the Italian names are longer than the English ones
    /// the layout was drawn against. Fixed wide, a long label pushes the row
    /// further into its scroll instead of being shortened; at the default size
    /// a chip is already exactly its text plus padding, so nothing moves.
    private var filterChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                FilterChip(label: l("All", table: "Wardrobe"), isSelected: app.filter == nil) {
                    app.filter = nil
                }
                // "All" on its own names a quantity, not a filter: read as the
                // category that clears the others.
                .accessibilityLabel(l("All garments", table: "Wardrobe"))
                .accessibilityHint(l("Filters the closet", table: "Wardrobe"))
                .fixedSize(horizontal: true, vertical: false)

                ForEach(ClothingCategory.allCases) { category in
                    FilterChip(
                        label: category.localizedLabel(l),
                        isSelected: app.filter == category
                    ) {
                        app.filter = category
                    }
                    .accessibilityHint(l("Filters the closet", table: "Wardrobe"))
                    .fixedSize(horizontal: true, vertical: false)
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
        // Hides the word "Layout" from the eye, not from VoiceOver: the
        // control keeps it as its own name, which is what the two segments
        // read under.
        .labelsHidden()
        .accessibilityHint(l("Switches between the grid and the list.", table: "Wardrobe"))
        .frame(width: layoutToggleWidth)
    }

    private func layoutSymbol(_ symbol: String, label: String, layout: AppState.Layout) -> some View {
        Image(systemName: symbol)
            .environment(\.symbolVariants, app.layout == layout ? .fill : .none)
            .accessibilityLabel(label)
    }

    /// Two columns once the text is at an accessibility size: three cells of
    /// about 110pt leave the category caption under each thumbnail — and the
    /// selection badge over it — less than a word of room, so the cells grow
    /// by giving up the third column.
    private var gridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    private var itemGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: 10) {
            ForEach(visibleItems) { item in
                ClosetGridCell(item: item, onTap: { tap(item) })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, contentBottomInset)
    }

    private var itemList: some View {
        LazyVStack(spacing: 12) {
            ForEach(visibleItems) { item in
                ClosetListRow(item: item, onTap: { tap(item) })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, contentBottomInset)
    }

    /// The empty states are centred copy, and 240pt is the measure a sentence
    /// wants at the default size. At the accessibility sizes that same measure
    /// is three words a line, so the copy takes the width it is given and only
    /// the centring is kept.
    private var emptyCopyWidth: CGFloat? {
        dynamicTypeSize.isAccessibilitySize ? nil : 240
    }

    private var emptyCloset: some View {
        VStack(spacing: 10) {
            HangerIcon(size: 90)
            Text(l("Your closet is empty", table: "Wardrobe"))
                .font(.system(size: emptyTitleSize, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text(l("Tap the + button to add your first garment.", table: "Wardrobe"))
                .font(.system(size: emptyBodySize))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                .frame(maxWidth: emptyCopyWidth)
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
            Text(l("No garments in this category", table: "Wardrobe"))
                .font(.system(size: emptyTitleSize, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text(l("You have \(items.count) garments in other categories.", table: "Wardrobe"))
                .font(.system(size: emptyBodySize))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.foregroundSecondary)
                .frame(maxWidth: emptyCopyWidth)

            Button(l("Show all garments", table: "Wardrobe")) {
                withAnimation(.snappy) { app.filter = nil }
            }
            .font(.system(size: linkSize, weight: .semibold))
            .foregroundStyle(Theme.blue)
            .buttonStyle(.plain)
            .padding(.top, 2)
            .accessibilityHint(l("Clears the category filter.", table: "Wardrobe"))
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
