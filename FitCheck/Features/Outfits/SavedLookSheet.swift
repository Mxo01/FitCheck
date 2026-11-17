import SwiftUI

/// One saved look in full: every piece it holds, and the two things a look is
/// for — wearing it again, and letting it go.
///
/// The row in Outfits is a summary on purpose. Its collage stops at four tiles
/// and summarises the rest in a "+N" pill, which says how much there is without
/// saying what. This sheet is where the rest lives, so it reads
/// `Outfit.orderedItems` rather than the tiles the collage had room for.
struct SavedLookSheet: View {
    let outfit: Outfit
    let onWear: () -> Void
    let onDelete: () -> Void
    @Binding var measuredHeight: CGFloat

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    // Every size below is the number this sheet is drawn at today, declared as
    // a metric so the default render does not move and the sheet grows with the
    // wearer's setting from there. Each takes the style its size belongs to,
    // because `Font.system` has no `relativeTo:` of its own.

    /// 22pt bold: the look's name as the sheet's title, at title2's size.
    @ScaledMetric(relativeTo: .title2) private var nameSize: CGFloat = 22
    /// 14pt: the saved date and weather under it, in footnote copy.
    @ScaledMetric(relativeTo: .footnote) private var metaSize: CGFloat = 14
    /// 11pt: the "PIECES" eyebrow above the list, at caption's size.
    @ScaledMetric(relativeTo: .caption) private var eyebrowSize: CGFloat = 11
    /// 15pt semibold: a garment's name in the list, in subheadline copy.
    @ScaledMetric(relativeTo: .subheadline) private var pieceNameSize: CGFloat = 15
    /// 13pt: the garment's category and wear count, at footnote's size.
    @ScaledMetric(relativeTo: .footnote) private var pieceMetaSize: CGFloat = 13
    /// 16pt: the destructive action's title and glyph, the size `GlassButton`
    /// draws its own label at, so the two actions read as one pair.
    @ScaledMetric(relativeTo: .subheadline) private var actionSize: CGFloat = 16

    /// The destructive action's height, resolved the same way the accent button
    /// above it resolves its own: 52pt at the default setting, growing with the
    /// text size rather than clipping a wrapped title.
    @ScaledControlHeight private var controlHeight

    /// The cut-out beside each name. An illustration rather than a label: it
    /// keeps its size at every setting, as the detail sheet's photograph does,
    /// and the words beside it are what grow. A nine-piece look with a
    /// headline-sized thumbnail per row would be a list nobody scrolls to the
    /// end of.
    private static let thumbnailSize = CGSize(width: 44, height: 48)

    /// The list's own gutter, so a divider starts under the name rather than
    /// under the cut-out: the thumbnail plus its spacing.
    private static let dividerInset: CGFloat = thumbnailSize.width + 12

    var body: some View {
        // Read once: `orderedItems` walks the relationship.
        let ordered = outfit.orderedItems

        VStack(alignment: .leading, spacing: 0) {
            header

            divider
                .padding(.top, 16)

            Text(l("Pieces", table: "Outfits"))
                .font(.system(size: eyebrowSize))
                .tracking(0.4)
                // Capitals are a visual treatment, not the value: baking them
                // into the string makes VoiceOver spell the word out.
                .textCase(.uppercase)
                .foregroundStyle(theme.foregroundTertiary)
                .padding(.top, 14)

            pieces(ordered)
                .padding(.top, 2)

            actions
                .padding(.top, 18)
        }
        .padding(.horizontal, SheetMetrics.horizontalPadding)
        .padding(.top, SheetMetrics.topPadding)
        .padding(.bottom, SheetMetrics.bottomPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sized by its content, never by a constant: the sheet is presented at
        // the height this reports, and a look with nine pieces is taller than
        // one with three. Past the sheet's ceiling `fittedDetent` presents the
        // whole thing inside a scroll view, so the last row and both actions
        // stay reachable at the accessibility sizes instead of being cut off.
        .fixedSize(horizontal: false, vertical: true)
        .reportingHeight(to: $measuredHeight)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.cardSecondary)
        // One container for the whole sheet, so VoiceOver enters it as "Saved
        // look" and then walks its heading, its pieces and its two actions —
        // rather than meeting a loose pile of text and buttons.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l("Saved look", table: "Outfits"))
        .accessibilityIdentifier("savedLookSheet")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(outfit.name)
                .font(.system(size: nameSize, weight: .bold))
                .foregroundStyle(theme.foreground)
                .multilineTextAlignment(.leading)
                // The sheet's heading, so the rotor can jump to it and the
                // first stop announces what was opened.
                .accessibilityAddTraits(.isHeader)

            Text(outfit.metaLabel(l))
                .font(.system(size: metaSize))
                .foregroundStyle(theme.foregroundSecondary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pieces(_ ordered: [ClothingItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(ordered) { item in
                piece(item)
                if item.persistentModelID != ordered.last?.persistentModelID {
                    divider
                        .padding(.leading, Self.dividerInset)
                }
            }
        }
    }

    /// One piece: its cut-out, its name, and the line the closet also gives it.
    private func piece(_ item: ClothingItem) -> some View {
        HStack(spacing: 12) {
            GarmentThumbnail(item: item, cornerRadius: 12, showsCaption: false)
                .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
                // The row's own label names the garment; the cut-out would say
                // it a second time.
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                // No line cap: the row grows under a long name at the
                // accessibility sizes rather than truncating the garment the
                // sheet exists to name in full.
                Text(item.name)
                    .font(.system(size: pieceNameSize, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                    .multilineTextAlignment(.leading)
                Text(item.metaLabel(l))
                    .font(.system(size: pieceMetaSize))
                    .foregroundStyle(theme.foregroundSecondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        // One stop per garment: the name and its meta line are one fact, and
        // the cut-out carries no words of its own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.name), \(item.metaLabel(l))"))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("savedLookPiece-\(item.name)")
    }

    private var actions: some View {
        VStack(spacing: 10) {
            // Wearing a look records every piece in it, which is exactly what
            // the row's leading swipe does. Same action, said in full here.
            AccentButton(
                title: l("Wore it today", table: "Outfits"),
                systemImage: "checkmark"
            ) {
                onWear()
            }
            .accessibilityHint(l("Marks every piece as worn today.", table: "Outfits"))
            .accessibilityIdentifier("savedLookWear")

            deleteAction
        }
    }

    /// The destructive half of the pair.
    ///
    /// Red on glass rather than a `GlassButton`, which draws every title in the
    /// foreground colour: this is the one action in the sheet that cannot be
    /// taken, and the selection toolbar already paints its delete this way. The
    /// confirm behind it still names the look and says the garments stay.
    private var deleteAction: some View {
        Button(action: onDelete) {
            HStack(spacing: 7) {
                Image(systemName: "trash")
                    .font(.system(size: actionSize, weight: .medium))
                // The title wraps and the slot is a floor, so a two-line
                // translated title grows the button instead of being clipped.
                Text(l("Delete Outfit", table: "Outfits"))
                    .font(.system(size: actionSize, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.red)
            .frame(maxWidth: .infinity)
            .frame(minHeight: controlHeight)
            .contentShape(.rect(cornerRadius: Theme.Radius.button))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.button))
        .accessibilityLabel(l("Delete Outfit", table: "Outfits"))
        .accessibilityHint(
            l(
                "Removes this look from your saved outfits. The garments stay in your closet.",
                table: "Outfits"
            )
        )
        .accessibilityIdentifier("savedLookDelete")
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
    }
}
