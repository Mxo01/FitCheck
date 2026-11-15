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
    }
}

/// One garment in the list layout, with name and metadata.
struct ClosetListRow: View {
    let item: ClothingItem
    let onTap: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    private var isSelected: Bool {
        app.selectedIDs.contains(item.persistentModelID)
    }

    var body: some View {
        Group {
            HStack(spacing: 14) {
                GarmentThumbnail(item: item, cornerRadius: 14)
                    .frame(width: 88, height: 96)

                VStack(alignment: .leading, spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Text(item.metaLabel(l))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.foregroundSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if app.isSelecting {
                    SelectionBadge(isSelected: isSelected)
                }
            }
            .padding(14)
            .background(theme.card, in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(isSelected ? Theme.blue : .clear, lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.05), radius: 6, y: 3)
        }
        .selectableCell(id: item.persistentModelID, onTap: onTap)
    }
}

struct SelectionBadge: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Theme.blue : Color.white.opacity(0.9))
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(Color(hex: 0x3C3C43).opacity(0.25), lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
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

    var body: some View {
        // Read once: `collage` walks the relationship, and indexing it per
        // tile rebuilt the whole list eight times a row.
        let collage = outfit.collage()
        let tiles = collage.visible
        let overflow = collage.overflow

        HStack(spacing: 14) {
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
            .frame(width: 96)
            .overlay(alignment: .bottomTrailing) {
                if overflow > 0 {
                    overflowPill(count: overflow)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(outfit.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                Text(outfit.metaLabel(l))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foregroundSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(theme.card, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(theme.cardBorder, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: 6, y: 3)
    }

    /// How many garments the collage left out.
    ///
    /// The tiles sit on `theme.card`, so a theme fill reads here where a
    /// material would pick up whatever photo it happens to cover.
    private func overflowPill(count: Int) -> some View {
        Text("+\(count)")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.foreground)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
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

    var body: some View {
        // Every field the stylist reads is editable here. A garment saved
        // before these fields existed, or one the model misread, had no way
        // to be put right short of deleting it and photographing it again.
        @Bindable var item = item

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                GarmentThumbnail(item: item, cornerRadius: 20)
                    .frame(width: 132, height: 150)
                    .shadow(color: .black.opacity(0.07), radius: 9, y: 6)

                VStack(alignment: .leading, spacing: 8) {
                    Text(item.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(theme.foreground)

                    HStack(spacing: 6) {
                        badge(item.category.localizedLabel(l))
                        badge(item.wornLabel(l))
                    }

                    Text(l("COLOUR PALETTE", table: "Wardrobe"))
                        .font(.system(size: 11))
                        .tracking(0.5)
                        .foregroundStyle(theme.foregroundTertiary)
                        .padding(.top, 4)

                    Text(item.colours.isEmpty ? l("Not detected", table: "Wardrobe") : item.colours)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.foreground)
                }

                Spacer(minLength: 0)
            }

            InsetCard {
                // The two fields a person can judge on sight, and the ones the
                // stylist reads first: a misread name or palette had no route
                // to correction short of deleting the garment.
                InsetRow(title: l("Name", table: "Wardrobe")) {
                    TextField(l("Name", table: "Wardrobe"), text: $item.name)
                        .font(.system(size: 17))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.trailing)
                        .tint(theme.foregroundSecondary)
                        .submitLabel(.done)
                }
                InsetRow(title: l("Colours", table: "Wardrobe")) {
                    // Empty stays empty on the model: the placeholder says the
                    // palette is unrecorded rather than writing a guess into it.
                    TextField(l("Not detected", table: "Wardrobe"), text: $item.colours)
                        .font(.system(size: 17))
                        .foregroundStyle(theme.foreground)
                        .multilineTextAlignment(.trailing)
                        .tint(theme.foregroundSecondary)
                        .submitLabel(.done)
                }
                InsetRow(title: l("Category", table: "Wardrobe")) {
                    picker(ClothingCategory.allCases, selection: $item.category) { $0.localizedLabel(l) }
                }
                InsetRow(title: l("Warmth", table: "Wardrobe")) {
                    picker(Warmth.allCases, selection: $item.warmth) { $0.localizedLabel(l) }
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
                    HStack(spacing: 10) {
                        Text(item.lastWornLabel(l))
                            .font(.system(size: 17))
                            .foregroundStyle(theme.foregroundSecondary)
                        // The only way a wear gets recorded. Without one, every
                        // garment read "never worn" to the stylist forever.
                        //
                        // Compared on the stored date, not on the rendered
                        // label: a copy comparison stopped meaning "worn today"
                        // the moment the label came from a catalog. `nil` is
                        // never worn, which is a wear to record as much as an
                        // older one is.
                        if item.daysSinceWorn != 0 {
                            Button(l("Wore it today", table: "Wardrobe")) { item.markWorn() }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.blue)
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.top, 18)

            HStack(spacing: 10) {
                AccentButton(title: l("Done", table: "Wardrobe"), height: 50, action: onClose)

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.pink)
                        .frame(width: 50, height: 50)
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

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(theme.foregroundSecondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(theme.fill, in: .rect(cornerRadius: 8))
    }
}
