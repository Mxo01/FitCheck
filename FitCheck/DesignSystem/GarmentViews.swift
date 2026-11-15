import SwiftUI

/// A garment's cut-out. Falls back to the prototype's diagonal hatch when the
/// item has no image yet, so an empty closet still reads as intentional.
struct GarmentThumbnail: View {
    let item: ClothingItem
    var cornerRadius: CGFloat = 16
    var showsCaption = true

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(theme.card)

            if let image = GarmentImageCache.image(for: item) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                // The glyph is the whole placeholder now: it says both that
                // there is no photo yet and what the garment is, which the
                // diagonal hatch it replaced only ever managed the first half
                // of.
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height)
                    CategoryGlyph(category: item.category, size: side * 0.34)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }

                if showsCaption {
                    Text(item.category.localizedLabel(l).uppercased(with: l.locale))
                        .font(.system(size: 8.5, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(theme.foregroundTertiary)
                        .padding(8)
                }
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
    }
}

// MARK: - Category glyph

/// What a garment looks like before it has a cut-out.
///
/// Half the categories are SF Symbols. The other half — trousers, scarves,
/// belts, socks — have no symbol in this release, so they are drawn here at
/// the same hairline weight rather than approximated with unrelated glyphs.
struct CategoryGlyph: View {
    let category: ClothingCategory
    var size: CGFloat = 34

    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let symbol = category.symbolName {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .ultraLight))
            } else {
                drawn
            }
        }
        .foregroundStyle(theme.foregroundTertiary)
    }

    @ViewBuilder
    private var drawn: some View {
        let stroke = StrokeStyle(
            lineWidth: max(size * 0.045, 1),
            lineCap: .round,
            lineJoin: .round
        )

        switch category {
        case .scarves:
            Scarf().stroke(style: stroke)
                .frame(width: size * 0.80, height: size * 1.06)
        case .belts:
            Belt().stroke(style: stroke)
                .frame(width: size * 1.12, height: size * 0.46)
        case .socks:
            Sock().stroke(style: stroke)
                .frame(width: size * 0.88, height: size * 0.98)
        default:
            Trousers().stroke(style: stroke)
                .frame(width: size * 0.82, height: size * 1.06)
        }
    }
}

extension ClothingCategory {
    /// `nil` where SF Symbols has nothing that reads as the garment. Read by
    /// `CategoryGlyph`, and by the test that checks these still resolve.
    var symbolName: String? {
        switch self {
        case .outerwear: "jacket"
        case .tops: "tshirt"
        case .bottoms: nil
        case .shoes: "shoe"
        case .hats: "hat.cap"
        case .glasses: "sunglasses"
        case .jewellery: "ring"
        case .scarves, .belts, .socks: nil
        }
    }
}

/// A loop at the neck with both ends hanging from it, fringed.
private struct Scarf: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }

        var path = Path()
        // The loop, drawn as a flattened ring.
        path.addEllipse(in: CGRect(
            x: rect.minX + rect.width * 0.16,
            y: rect.minY,
            width: rect.width * 0.68,
            height: rect.height * 0.34
        ))

        // Two tails, side by side, falling from under the loop.
        path.move(to: point(0.30, 0.30))
        path.addLine(to: point(0.30, 0.92))
        path.addLine(to: point(0.47, 0.92))
        path.addLine(to: point(0.47, 0.30))

        path.move(to: point(0.53, 0.30))
        path.addLine(to: point(0.53, 0.80))
        path.addLine(to: point(0.70, 0.80))
        path.addLine(to: point(0.70, 0.30))

        return path
    }
}

/// A strap across the frame with a buckle set into it.
private struct Belt: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(
            in: CGRect(
                x: rect.minX,
                y: rect.minY + rect.height * 0.28,
                width: rect.width,
                height: rect.height * 0.44
            ),
            cornerSize: CGSize(width: rect.height * 0.2, height: rect.height * 0.2)
        )
        path.addRoundedRect(
            in: CGRect(
                x: rect.minX + rect.width * 0.38,
                y: rect.minY + rect.height * 0.12,
                width: rect.width * 0.24,
                height: rect.height * 0.76
            ),
            cornerSize: CGSize(width: rect.height * 0.12, height: rect.height * 0.12)
        )
        return path
    }
}

/// Cuff, leg, then the turn into the foot — one closed outline.
private struct Sock: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }

        var path = Path()
        path.move(to: point(0.20, 0.04))
        path.addLine(to: point(0.56, 0.04))
        path.addLine(to: point(0.56, 0.60))
        // Out along the top of the foot, round the toe, back along the sole.
        path.addLine(to: point(0.86, 0.66))
        path.addQuadCurve(to: point(0.86, 0.94), control: point(1.0, 0.80))
        path.addLine(to: point(0.30, 0.94))
        path.addQuadCurve(to: point(0.20, 0.72), control: point(0.20, 0.90))
        path.closeSubpath()

        // The cuff's welt.
        path.move(to: point(0.20, 0.18))
        path.addLine(to: point(0.56, 0.18))

        return path
    }
}

/// One closed outline: across the waist, down the outside of each leg, up to
/// the crotch between them.
private struct Trousers: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }

        var path = Path()
        path.move(to: point(0.14, 0.04))
        path.addLine(to: point(0.86, 0.04))
        path.addLine(to: point(0.78, 0.97))
        path.addLine(to: point(0.57, 0.97))
        path.addLine(to: point(0.5, 0.42))
        path.addLine(to: point(0.43, 0.97))
        path.addLine(to: point(0.22, 0.97))
        path.closeSubpath()

        // Waistband.
        path.move(to: point(0.15, 0.16))
        path.addLine(to: point(0.85, 0.16))

        return path
    }
}

/// The 2×2 collage on the home tab. Pieces are laid out in layering order.
struct OutfitCollage: View {
    let items: [ClothingItem]

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        // The stage is a *background*, not a sibling in a stack. As a sibling
        // its gradient was infinitely flexible, so in a VStack it soaked up
        // every spare point alongside the spacer and left a half-empty panel
        // under three garments. Behind the grid it paints only what the grid
        // takes, which is what makes the panel fit its contents.
        Group {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        // Artwork in the flow rather than in the background
                        // layer, so the two spacers centre it in whatever room
                        // the name and category leave. Behind them, a real
                        // cut-out ran straight through the text.
                        Spacer(minLength: 0)

                        Group {
                            if let image = GarmentImageCache.image(for: item) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                            } else {
                                CategoryGlyph(category: item.category, size: 24)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: 46)

                        Spacer(minLength: 0)
                        Text(item.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.foreground)
                            .lineLimit(1)
                        Text(item.category.localizedLabel(l).uppercased(with: l.locale))
                            .font(.system(size: 8.5, design: .monospaced))
                            .tracking(0.5)
                            .foregroundStyle(theme.foregroundTertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .frame(height: 105)
                    .background(.clear, in: .rect(cornerRadius: 18))
                    .clipShape(.rect(cornerRadius: 18))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(
                                theme.foreground.opacity(0.16),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )
                    }
                    .shadow(color: .black.opacity(0.07), radius: 10, y: 8)
                }
            }
            .padding(16)
        }
        .background(theme.stage)
        .clipShape(.rect(cornerRadius: 28))
        .overlay {
            RoundedRectangle(cornerRadius: 28)
                .strokeBorder(theme.cardBorder, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 15, y: 12)
    }
}

// MARK: - Empty state

/// The hanger illustration used for "No full look" and "No saved outfits".
struct HangerIcon: View {
    var size: CGFloat = 86
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "hanger")
            .font(.system(size: size * 0.62, weight: .light))
            .foregroundStyle(theme.foregroundTertiary)
            .frame(width: size, height: size * 0.8)
    }
}

// MARK: - Toast

struct ToastView: View {
    let message: ToastMessage
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: message.symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(message.tint, in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(message.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                Text(message.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foregroundSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        // Enters from the top edge it now sits against.
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - Confirmation dialog

/// Presents pending confirmations using the system action sheet.
///
/// This replaced a hand-built dialog. The rebuild was the source of a whole
/// class of bug: drawn as an overlay it sat *below* any presented sheet or
/// cover, so destructive buttons appeared inert, and hosting a copy per layer
/// put two live dialogs in the view tree. `confirmationDialog` is presented by
/// the system above whatever is on screen, so the layering question disappears
/// — along with the per-layer routing it needed.
struct ConfirmationLayer: ViewModifier {
    /// Whether this layer presents. Only the topmost one should: the root and
    /// the add-garment cover both host a layer, and with both bound to the
    /// same confirmation the covered root tried to present underneath — the
    /// two-live-dialogs problem this type exists to avoid.
    var isActive = true

    @Environment(AppState.self) private var app
    @Environment(\.localization) private var l

    func body(content: Content) -> some View {
        // `alert`, not `confirmationDialog`. On iOS 26 the dialog presents here
        // as a compact card that renders no Cancel button — explicit or
        // automatic — leaving a destructive action dismissable only by tapping
        // outside. An alert always shows both choices.
        content.alert(
            app.confirmation?.actionTitle ?? "",
            isPresented: Binding(
                get: { isActive && app.confirmation != nil },
                set: { if !$0 { app.confirmation = nil } }
            ),
            presenting: app.confirmation
        ) { confirmation in
            Button(confirmation.actionTitle, role: .destructive) {
                app.acceptConfirmation()
            }
            Button(l("Cancel", table: "Wardrobe"), role: .cancel) {
                app.confirmation = nil
            }
        } message: { confirmation in
            Text(confirmation.message)
        }
    }
}

extension View {
    func confirmationLayer(isActive: Bool = true) -> some View {
        modifier(ConfirmationLayer(isActive: isActive))
    }
}
