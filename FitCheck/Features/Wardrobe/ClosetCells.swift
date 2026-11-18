import SwiftUI
import SwiftData

/// Where the closet's cells are, in window coordinates.
///
/// The hold-and-drag recognizer reports its position in the window, so the
/// frames are recorded there too: one space, no conversion, nothing to go
/// stale when the grid scrolls under the finger.
@MainActor
@Observable
final class CellFrames {
    /// Each frame remembers which cell reported it. The grid and the list
    /// draw the same garment under the same id, and when the layout flips the
    /// new row reports before the old cell disappears — so a cell may only
    /// withdraw a frame it still owns.
    private var frames: [PersistentIdentifier: (frame: CGRect, owner: UUID)] = [:]

    func record(_ id: PersistentIdentifier, _ frame: CGRect, owner: UUID) {
        frames[id] = (frame, owner)
    }

    /// A cell that left the screen — scrolled out of the lazy grid, filtered
    /// away, swapped for the other layout — stops reporting, so its last
    /// frame has to go with it.
    func forget(_ id: PersistentIdentifier, owner: UUID) {
        if frames[id]?.owner == owner { frames[id] = nil }
    }

    /// The garment under `point`, among the ones actually on screen.
    ///
    /// `among` is the backstop for a frame that outlived its cell: a stale
    /// rectangle overlapping a visible one let a hold select a garment the
    /// user couldn't see — which "Delete" then deleted.
    func item(at point: CGPoint, among visible: Set<PersistentIdentifier>) -> PersistentIdentifier? {
        frames.first { visible.contains($0.key) && $0.value.frame.contains(point) }?.key
    }
}

/// Press and hold to start selecting, then drag on to add more — as one UIKit
/// recognizer on the grid rather than a SwiftUI gesture on every cell.
///
/// This is not a stylistic preference. A `LongPressGesture` attached to cells
/// inside a `ScrollView` **stops the closet scrolling**: SwiftUI holds the
/// touch while it works out whether the press will win, and a flick is over
/// before that resolves. A `UILongPressGestureRecognizer` negotiates with the
/// scroll view's own pan the way UIKit intends — the pan wins the moment the
/// finger moves, the press wins if it doesn't — so both gestures work.
///
/// It also cancels the touch in the view it fires over, which is what stops
/// the button underneath from delivering a tap on release and toggling off
/// the garment the hold just selected.
struct HoldAndDragSelect: UIGestureRecognizerRepresentable {
    let onBegan: (CGPoint) -> Void
    let onMoved: (CGPoint) -> Void
    let onEnded: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.45
        // Generous, so a finger that shifts slightly while pressing still
        // counts as a hold rather than a failed one.
        recognizer.allowableMovement = 16
        // Without this the buttons underneath win the touch outright and the
        // press is never recognised — the hold just opened the detail sheet.
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Simultaneous with everything, including the scroll view's pan —
        /// which is what keeps the closet scrolling.
        ///
        /// Excluding the cell buttons was tried and is worse: they win the
        /// touch outright and the press is never recognised at all. Sharing
        /// with them means the button also fires its tap on release, and a tap
        /// in selection mode toggles — so the caller swallows that one tap.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }

    func handleUIGestureRecognizerAction(
        _ recognizer: UILongPressGestureRecognizer,
        context: Context
    ) {
        let point = recognizer.location(in: nil)
        switch recognizer.state {
        case .began: onBegan(point)
        case .changed: onMoved(point)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }
}

/// Records a cell's frame for the recognizer to hit-test against.
private struct SelectableCell: ViewModifier {
    let id: PersistentIdentifier
    let onTap: () -> Void

    @Environment(CellFrames.self) private var cellFrames
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        Button(action: onTap) { content }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                cellFrames.record(id, frame, owner: owner)
            }
            .onDisappear { cellFrames.forget(id, owner: owner) }
    }
}

extension View {
    /// A closet cell: a plain button that also publishes where it is.
    func selectableCell(
        id: PersistentIdentifier,
        onTap: @escaping () -> Void
    ) -> some View {
        modifier(SelectableCell(id: id, onTap: onTap))
    }
}

/// One garment in the 3-column grid.
struct ClosetGridCell: View {
    let item: ClothingItem
    let onTap: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    private var isSelected: Bool {
        app.selectedIDs.contains(item.persistentModelID)
    }

    var body: some View {
        Group {
            GarmentThumbnail(item: item)
                .aspectRatio(1 / 1.12, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if app.isSelecting {
                        SelectionBadge(isSelected: isSelected)
                            .padding(6)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            isSelected ? Theme.blue : theme.cardBorder,
                            lineWidth: isSelected ? 2 : 0.5
                        )
                }
                .shadow(
                    color: isSelected ? Theme.blue.opacity(0.18) : .black.opacity(0.05),
                    radius: 4, y: 2
                )
        }
        .selectableCell(id: item.persistentModelID, onTap: onTap)
        // The badge's tick is the only visible mark of selection, and it is a
        // glyph: the state belongs on the button so VoiceOver reads "selected"
        // rather than an unlabelled image.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One garment in the list layout, with name and metadata.
struct ClosetListRow: View {
    let item: ClothingItem
    let onTap: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 17pt semibold: the garment's own name, in body copy.
    @ScaledMetric(relativeTo: .body) private var nameSize: CGFloat = 17
    /// 13pt: the category-and-wear line reads at footnote's size.
    @ScaledMetric(relativeTo: .footnote) private var metaSize: CGFloat = 13
    /// The 88×96 cut-out beside the text. A cell that grew by its words alone
    /// left the photo a stamp next to a three-line name, so it grows on the
    /// same `.body` basis.
    @ScaledMetric(relativeTo: .body) private var thumbnailWidth: CGFloat = 88
    @ScaledMetric(relativeTo: .body) private var thumbnailHeight: CGFloat = 96

    /// The width the photograph is allowed once it sits above the words.
    ///
    /// Scaled on `.body`, the 88pt reaches about 264pt at AX5 — nearly the
    /// whole card — so letting it keep its growth left the name a column two
    /// letters wide ("Wo / ol / So / ck / s"). 180 is the picture at roughly
    /// `xxxLarge`: still big enough to tell one garment from another, and it
    /// leaves the text the card's full width.
    private static let stackedThumbnailWidth: CGFloat = 180

    private var isSelected: Bool {
        app.selectedIDs.contains(item.persistentModelID)
    }

    /// The photograph at the size the current arrangement wants it.
    ///
    /// Stacked, it is shrunk about its own centre when the cap bites, so the
    /// 88×96 shape is kept instead of being stretched to the ceiling.
    private var thumbnailSize: CGSize {
        guard dynamicTypeSize.isAccessibilitySize else {
            return CGSize(width: thumbnailWidth, height: thumbnailHeight)
        }
        let scale = min(1, Self.stackedThumbnailWidth / thumbnailWidth)
        return CGSize(width: thumbnailWidth * scale, height: thumbnailHeight * scale)
    }

    var body: some View {
        Group {
            arrangement
                .padding(14)
                .background(theme.card, in: .rect(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(isSelected ? Theme.blue : .clear, lineWidth: 2)
                }
                .shadow(color: .black.opacity(0.05), radius: 6, y: 3)
        }
        .selectableCell(id: item.persistentModelID, onTap: onTap)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The row's two arrangements, and why it has two.
    ///
    /// Photograph beside the words is right at every setting up to
    /// `xxxLarge`: a card is wider than a picture and a name, and the two
    /// share the strip with a 14pt gap. At the accessibility sizes it is not
    /// right, because both halves scale from `.body` and compete for that same
    /// strip — the thumbnail alone takes most of the card, and the name it
    /// introduces wraps after two letters. So there the photograph goes on top,
    /// capped by `stackedThumbnailWidth`, and the name and its meta line take
    /// the card's full width underneath it: the row grows taller instead of
    /// narrower. Same card, same 14pt gap, same scaled type either way.
    @ViewBuilder
    private var arrangement: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                // The selection badge rides the picture rather than a column of
                // its own, which at this size would take width off the words
                // again — the same corner the grid cell puts it in.
                thumbnail
                    .overlay(alignment: .topTrailing) {
                        if app.isSelecting {
                            SelectionBadge(isSelected: isSelected)
                        }
                    }
                words
            }
        } else {
            HStack(spacing: 14) {
                thumbnail
                words
                if app.isSelecting {
                    SelectionBadge(isSelected: isSelected)
                }
            }
        }
    }

    private var thumbnail: some View {
        GarmentThumbnail(item: item, cornerRadius: 14)
            .frame(width: thumbnailSize.width, height: thumbnailSize.height)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            // No line cap on either line: the row is tall enough to hold the
            // name at the accessibility sizes, and a garment truncated to
            // "Wool co…" is a garment the reader has to open to identify.
            Text(item.name)
                .font(.system(size: nameSize, weight: .semibold))
                .foregroundStyle(theme.foreground)
                .multilineTextAlignment(.leading)
            Text(item.metaLabel(l))
                .font(.system(size: metaSize))
                .foregroundStyle(theme.foregroundSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SelectionBadge: View {
    let isSelected: Bool

    /// The badge follows the glyph it holds, not `Theme.minHitArea`: it is not
    /// a control of its own — the whole cell is the button — so a 44pt floor
    /// here would put a badge over a third of the artwork.
    @ScaledMetric(relativeTo: .caption2) private var badgeSize: CGFloat = 24
    /// 12pt: the tick sits at caption's size.
    @ScaledMetric(relativeTo: .caption) private var tickSize: CGFloat = 12

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Theme.blue : Color.white.opacity(0.9))
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: tickSize, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(Color(hex: 0x3C3C43).opacity(0.25), lineWidth: 1.5)
            }
        }
        .frame(width: badgeSize, height: badgeSize)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        // Selection is announced as a trait on the cell; the tick read on its
        // own was a nameless image.
        .accessibilityHidden(true)
    }
}

/// A saved look: a 2×2 mini-collage, name and meta.
///
/// Deletion is a trailing swipe on the row rather than a button inside it —
/// the system affordance, and one less control competing with the collage.
struct SavedOutfitRow: View {
    let outfit: Outfit

    /// The collage is 2×2: a look with more pieces summarises the rest in the
    /// "+N" pill rather than pretending it is complete.
    private static let tileCornerRadius: CGFloat = 9

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 17pt semibold: the look's name, in body copy.
    @ScaledMetric(relativeTo: .body) private var nameSize: CGFloat = 17
    /// 13pt: the piece count reads at footnote's size.
    @ScaledMetric(relativeTo: .footnote) private var metaSize: CGFloat = 13
    /// 11pt: the overflow pill sits inside a tile, so it takes caption's size.
    @ScaledMetric(relativeTo: .caption) private var pillSize: CGFloat = 11
    /// The pill's 18pt floor: a two-digit count has to stay inside it.
    @ScaledMetric(relativeTo: .caption) private var pillMinimum: CGFloat = 18
    /// The 2×2 block's 96pt width, scaled from `.caption` like the tile it is
    /// made of: the picture grows with the words it introduces.
    @ScaledMetric(relativeTo: .caption) private var collageWidth: CGFloat = Theme.savedCollageWidth

    var body: some View {
        // Read once: `collage` walks the relationship, and indexing it per
        // tile rebuilt the whole list eight times a row.
        let collage = outfit.collage()

        arrangement(tiles: collage.visible, overflow: collage.overflow)
            .padding(14)
            .background(theme.card, in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(theme.cardBorder, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.05), radius: 6, y: 3)
    }

    /// The row's two arrangements, and why it has two.
    ///
    /// Collage beside the words is right at every setting up to the
    /// accessibility sizes. Past `xxLarge` it is not: the block keeps its own
    /// width while "3 pezzi" becomes three lines and the look's name wraps
    /// after a syllable, because each is taking width from the other. So at an
    /// accessibility size the collage goes on top and the words take the full
    /// width of the card underneath it — stacked rather than shrunk, since the
    /// picture is what the row is for and a name broken to one word a line is
    /// unreadable at any width the collage would leave it.
    ///
    /// The picture keeps its scaled width instead of the card's: the 2×2 grid
    /// is square, so full width would add a screen-wide photo above two lines
    /// of text and push the row past the fold. Same 14pt gap either way.
    @ViewBuilder
    private func arrangement(tiles: [ClothingItem], overflow: Int) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                collageGrid(tiles: tiles, overflow: overflow)
                words
            }
        } else {
            HStack(spacing: 14) {
                collageGrid(tiles: tiles, overflow: overflow)
                words
            }
        }
    }

    private func collageGrid(tiles: [ClothingItem], overflow: Int) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 2),
            spacing: 5
        ) {
            ForEach(0..<Outfit.collageTileLimit, id: \.self) { index in
                Group {
                    if index < tiles.count {
                        GarmentThumbnail(
                            item: tiles[index],
                            cornerRadius: Self.tileCornerRadius,
                            showsCaption: false
                        )
                    } else {
                        RoundedRectangle(cornerRadius: Self.tileCornerRadius)
                            .fill(theme.tile)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
            }
        }
        .frame(width: collageWidth)
        .overlay(alignment: .bottomTrailing) {
            if overflow > 0 {
                overflowPill(count: overflow)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(outfit.name)
                .font(.system(size: nameSize, weight: .semibold))
                .foregroundStyle(theme.foreground)
                .multilineTextAlignment(.leading)
            Text(outfit.metaLabel(l))
                .font(.system(size: metaSize))
                .foregroundStyle(theme.foregroundSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How many garments the collage left out.
    ///
    /// The tiles sit on `theme.card`, so a theme fill reads here where a
    /// material would pick up whatever photo it happens to cover.
    private func overflowPill(count: Int) -> some View {
        Text("+\(count)")
            .font(.system(size: pillSize, weight: .semibold))
            .foregroundStyle(theme.foreground)
            .padding(.horizontal, 5)
            .frame(minWidth: pillMinimum, minHeight: pillMinimum)
            .background(theme.fill, in: .rect(cornerRadius: Self.tileCornerRadius))
            .padding(4)
            .accessibilityLabel(l("\(count) more pieces", table: "Wardrobe"))
    }
}

// MARK: - Item detail

/// The bottom sheet shown when a garment is tapped outside selection mode.
struct ItemDetailSheet: View {
    let item: ClothingItem
    let onClose: () -> Void
    let onDelete: () -> Void
    @Binding var measuredHeight: CGFloat

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 22pt bold: the garment's name as the sheet's title, at title2's size.
    @ScaledMetric(relativeTo: .title2) private var nameSize: CGFloat = 22
    /// 12.5pt sits between caption's 12 and footnote's 13; the nearer of the
    /// two, caption, carries it — a badge that grew faster than the name above
    /// it would read as the headline.
    @ScaledMetric(relativeTo: .caption) private var badgeTextSize: CGFloat = 12.5
    /// The badge's 26pt slot as a floor, so a two-word badge wraps inside a
    /// taller capsule instead of being clipped by a fixed height.
    @ScaledMetric(relativeTo: .caption) private var badgeMinimumHeight: CGFloat = 26
    /// 11pt: the "COLOUR PALETTE" eyebrow, at caption's size.
    @ScaledMetric(relativeTo: .caption) private var eyebrowSize: CGFloat = 11
    /// 14pt: the palette line and the rest of the sheet's reading copy.
    @ScaledMetric(relativeTo: .footnote) private var bodySize: CGFloat = 14
    /// 17pt: the editable values and the "last worn" reading, in body copy.
    @ScaledMetric(relativeTo: .body) private var valueSize: CGFloat = 17
    /// 15pt: the "Wore it today" action.
    @ScaledMetric(relativeTo: .subheadline) private var actionSize: CGFloat = 15
    /// The trash button's 50pt slot: a hit area above `Theme.minHitArea`'s 44,
    /// so it is declared here and scaled on the same `.body` basis the rest of
    /// the sheet's controls use, with the glyph inside it growing too.
    @ScaledMetric(relativeTo: .body) private var deleteButtonSize: CGFloat = 50
    /// 17pt: the trash glyph itself, in body copy — it grows with the slot
    /// around it so the two never drift apart.
    @ScaledMetric(relativeTo: .body) private var deleteGlyphSize: CGFloat = 17

    var body: some View {
        // The fields the stylist reads are editable here, warmth excepted: it
        // stays whatever the model inferred. A garment saved before these
        // fields existed, or one the model misread, had no way to be put right
        // short of deleting it and photographing it again.
        @Bindable var item = item

        VStack(spacing: 0) {
            header

            InsetCard {
                // The two fields a person can judge on sight, and the ones the
                // stylist reads first: a misread name or palette had no route
                // to correction short of deleting the garment.
                InsetRow(title: l("Name", table: "Wardrobe")) {
                    TextField(l("Name", table: "Wardrobe"), text: $item.name)
                        .font(.system(size: valueSize))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.trailing)
                        .tint(theme.foregroundSecondary)
                        .submitLabel(.done)
                }
                InsetRow(title: l("Colours", table: "Wardrobe")) {
                    // Empty stays empty on the model: the placeholder says the
                    // palette is unrecorded rather than writing a guess into it.
                    TextField(l("Not detected", table: "Wardrobe"), text: $item.colours)
                        .font(.system(size: valueSize))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.trailing)
                        .tint(theme.foregroundSecondary)
                        .submitLabel(.done)
                }
                InsetRow(title: l("Category", table: "Wardrobe")) {
                    picker(ClothingCategory.allCases, selection: $item.category) { $0.localizedLabel(l) }
                }
                InsetRow(title: l("Season", table: "Wardrobe")) {
                    picker(Season.allCases, selection: $item.season) { $0.localizedLabel(l) }
                }
                InsetRow(title: l("Covers", table: "Wardrobe")) {
                    picker(BodyArea.allCases, selection: $item.bodyArea) { $0.localizedLabel(l) }
                }
                InsetRow(title: l("Role", table: "Wardrobe")) {
                    picker(GarmentRole.allCases, selection: $item.role) { $0.localizedLabel(l) }
                }
                InsetRow(title: l("Last worn", table: "Wardrobe"), showsDivider: false) {
                    // The reading and the action stay on one line while they
                    // fit; past that the action drops under the reading rather
                    // than squeezing both to a couple of characters.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            lastWornText(item)
                            woreItButton(item)
                        }
                        VStack(alignment: .trailing, spacing: 6) {
                            lastWornText(item)
                            woreItButton(item)
                        }
                    }
                }
            }
            .padding(.top, 18)

            HStack(spacing: 10) {
                AccentButton(title: l("Done", table: "Wardrobe"), height: 50, action: onClose)

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: deleteGlyphSize))
                        .foregroundStyle(Theme.pink)
                        .frame(width: deleteButtonSize, height: deleteButtonSize)
                        .background(theme.card, in: .rect(cornerRadius: 16))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(theme.cardBorder, lineWidth: 0.5)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l("Delete garment", table: "Wardrobe"))
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, SheetMetrics.horizontalPadding)
        .padding(.top, SheetMetrics.topPadding)
        .padding(.bottom, SheetMetrics.bottomPadding)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .reportingHeight(to: $measuredHeight)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.cardSecondary)
        // Edits land on the model as they're made; this makes sure they
        // reach the store even if the app is closed before autosave runs.
        .onDisappear { try? item.modelContext?.save() }
    }

    /// The sheet's opening: the garment's photograph and the facts read off it.
    ///
    /// Side by side is the default, because a 132pt picture and a name share
    /// the sheet's width comfortably. At the accessibility sizes it is not:
    /// both halves scale, the picture keeps its 132pt beside a name that now
    /// needs the whole width, and the badges it sits under wrap mid-word. So
    /// there the picture goes on top and the words take the full width below
    /// it — "Giubbotti" and "Indossato" then break at their spaces.
    @ViewBuilder
    private var header: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 16) {
                photograph
                nameAndReadings
            }
        } else {
            HStack(alignment: .top, spacing: 16) {
                photograph
                nameAndReadings
                Spacer(minLength: 0)
            }
        }
    }

    private var photograph: some View {
        // The photograph keeps its 132×150 frame at every text size:
        // it is not a label, and the name beside it needs the width
        // more than the picture needs the height.
        GarmentThumbnail(item: item, cornerRadius: 20)
            .frame(width: 132, height: 150)
            .shadow(color: .black.opacity(0.07), radius: 9, y: 6)
    }

    private var nameAndReadings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.name)
                .font(.system(size: nameSize, weight: .bold))
                .foregroundStyle(theme.foreground)

            // Side by side at the default size, stacked past it: at
            // AX5 "Autunno" beside "Mai indossato" is two truncated
            // words, and a wrapped pair reads where neither fits.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    badge(item.category.localizedLabel(l))
                    badge(item.wornLabel(l))
                }
                VStack(alignment: .leading, spacing: 6) {
                    badge(item.category.localizedLabel(l))
                    badge(item.wornLabel(l))
                }
            }

            Text(l("COLOUR PALETTE", table: "Wardrobe"))
                .font(.system(size: eyebrowSize))
                .tracking(0.5)
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 4)

            Text(item.colours.isEmpty ? l("Not detected", table: "Wardrobe") : item.colours)
                .font(.system(size: bodySize))
                .foregroundStyle(theme.foreground)
        }
    }

    /// `label` is a closure rather than a key path: the English form lives on
    /// the enum for the prompt and the export, and what a person reads is
    /// `localizedLabel(_:)`, which a key path cannot carry.
    private func picker<Value: Hashable>(
        _ values: [Value],
        selection: Binding<Value>,
        label: @escaping (Value) -> String
    ) -> some View {
        Picker("", selection: selection) {
            ForEach(values, id: \.self) { value in
                Text(label(value)).tag(value)
            }
        }
        .labelsHidden()
        .tint(theme.foregroundSecondary)
    }

    /// For the attributes that may be unrecorded: "Not set" is a real choice,
    /// and the stylist is told about it rather than handed a guess.
    private func picker<Value: Hashable>(
        _ values: [Value],
        selection: Binding<Value?>,
        label: @escaping (Value) -> String
    ) -> some View {
        Picker("", selection: selection) {
            Text(l("Not set", table: "Wardrobe")).tag(Value?.none)
            ForEach(values, id: \.self) { value in
                Text(label(value)).tag(Optional(value))
            }
        }
        .labelsHidden()
        .tint(theme.foregroundSecondary)
    }

    /// The "last worn" reading on its own.
    ///
    /// `ViewThatFits` needs each half of the row twice — once beside the action
    /// and once under it — so the two are their own small views rather than a
    /// copied block.
    private func lastWornText(_ item: ClothingItem) -> some View {
        Text(item.lastWornLabel(l))
            .font(.system(size: valueSize))
            .foregroundStyle(theme.foregroundSecondary)
    }

    /// The only way a wear gets recorded. Without one, every garment read
    /// "never worn" to the stylist forever.
    ///
    /// Compared on the stored date, not on the rendered label: a copy
    /// comparison stopped meaning "worn today" the moment the label came from
    /// a catalog. `nil` is never worn, which is a wear to record as much as an
    /// older one is.
    @ViewBuilder
    private func woreItButton(_ item: ClothingItem) -> some View {
        if item.daysSinceWorn != 0 {
            Button(l("Wore it today", table: "Wardrobe")) { item.markWorn() }
                .font(.system(size: actionSize, weight: .semibold))
                .foregroundStyle(Theme.blue)
                .buttonStyle(.plain)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: badgeTextSize, weight: .medium))
            .foregroundStyle(theme.foregroundSecondary)
            .padding(.horizontal, 10)
            // A floor, not a height: at the accessibility sizes the badge's own
            // word wraps inside a taller capsule instead of being cut by it.
            .frame(minHeight: badgeMinimumHeight)
            .background(theme.fill, in: .rect(cornerRadius: 8))
    }
}
