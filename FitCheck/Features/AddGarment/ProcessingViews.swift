import SwiftUI

/// Vision is isolating the garment. The step list is real progress: each tick
/// corresponds to a stage that actually completed.
struct ProcessingView: View {
    let onCancel: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 16, 12, 16, 14.5, 12 and 12.5 at the default setting, each scaled from
    /// the style `plan.md` puts it in: subheadline for 16, caption for the
    /// 12s, and subheadline for the step copy at 14.5 — the nearer of
    /// footnote's 13 and subheadline's 15.
    @ScaledMetric(relativeTo: .subheadline) private var headingSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption) private var percentSize: CGFloat = 12
    @ScaledMetric(relativeTo: .subheadline) private var tickSize: CGFloat = 16
    @ScaledMetric(relativeTo: .subheadline) private var stepSize: CGFloat = 14.5
    @ScaledMetric(relativeTo: .caption) private var lockSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption) private var privacySize: CGFloat = 12.5

    private var steps: [String] {
        [
            l("Garment isolated", table: "AddGarment"),
            l("Background removed", table: "AddGarment"),
            l("Detecting category & colours", table: "AddGarment"),
            l("Saving to closet", table: "AddGarment"),
        ]
    }

    private var progress: Double { Double(app.processingStep) / 4 }

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(
                    title: l("New Item", table: "AddGarment"),
                    onCancel: onCancel,
                    cancelTint: .white.opacity(0.6)
                )

                stages
            }
        }
        .preferredColorScheme(.dark)
    }

    /// Past the accessibility sizes the shimmer is dropped and the panel
    /// scrolls: the steps and the privacy line grow well past what the panel
    /// held, and a decorative hatch pattern is not worth pushing the progress
    /// list off the screen for.
    @ViewBuilder private var stages: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView { panelBody }
        } else {
            ShimmerPanel()
                .frame(maxHeight: .infinity)
            panelBody
        }
    }

    private var panelBody: some View {
        panel
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 40)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                Text(l("Processing photo", table: "AddGarment"))
                    .font(.system(size: headingSize, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: percentSize, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }

            // Progress track
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule()
                        .fill(.white)
                        .frame(width: proxy.size.width * Double(app.processingStep) / 4)
                }
            }
            .frame(height: 4)
            .padding(.top, 14)
            .animation(.easeOut(duration: 0.4), value: app.processingStep)

            VStack(alignment: .leading, spacing: 11) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, label in
                    HStack(spacing: 9) {
                        if index < app.processingStep {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: tickSize))
                                .foregroundStyle(.white, Theme.green)
                        } else {
                            Circle()
                                .strokeBorder(.white.opacity(0.3), lineWidth: 2)
                                .frame(width: 17, height: 17)
                        }

                        Text(label)
                            .font(.system(size: stepSize))
                            .foregroundStyle(
                                index < app.processingStep ? .white.opacity(0.85)
                                    : (index == app.processingStep ? .white : .white.opacity(0.4))
                            )
                    }
                }
            }
            .padding(.top, 16)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 16)

            HStack(spacing: 7) {
                Image(systemName: "lock.shield")
                    .font(.system(size: lockSize))
                Text(l("Vision runs on device. Photo never uploaded.", table: "AddGarment"))
                    .font(.system(size: privacySize))
            }
            .foregroundStyle(.white.opacity(0.45))
            .padding(.top, 14)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}

/// The animated placeholder behind the processing panel.
struct ShimmerPanel: View {
    @State private var offset: CGFloat = -1

    var body: some View {
        ZStack {
            Color(hex: 0x17171B)
            HatchPattern(color: .white.opacity(0.05), spacing: 8)
                .opacity(0.5)

            GeometryReader { proxy in
                LinearGradient(
                    colors: [.clear, .white.opacity(0.14), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: proxy.size.width)
                .offset(x: offset * proxy.size.width)
            }

            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(0.22), lineWidth: 1.5)
                .padding(.horizontal, 36)
                .padding(.vertical, 52)
        }
        .clipped()
        .onAppear {
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                offset = 1
            }
        }
    }
}

// MARK: - Review

/// What Vision detected, offered for correction before saving.
struct ReviewView: View {
    let candidate: GarmentCandidate
    let onRetake: () -> Void
    let onConfirm: (GarmentCandidate) -> Void
    let onDiscard: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.localization) private var l
    @State private var edited: GarmentCandidate
    /// The cut-out Vision produced, kept so choosing the original photo is
    /// reversible: the control takes `edited.cutout` to nil, and this brings
    /// it back.
    private let segmentationCutout: UIImage?

    /// 17 at the default setting for the chrome's actions (body), the fields
    /// they sit beside (body again), and the preview badge's 11 and 12
    /// (caption, the nearer of caption's 12 and caption2's 11 for the glyph).
    @ScaledMetric(relativeTo: .body) private var fieldSize: CGFloat = 17
    @ScaledMetric(relativeTo: .caption) private var badgeGlyphSize: CGFloat = 11
    @ScaledMetric(relativeTo: .caption) private var badgeSize: CGFloat = 12
    /// The badge's 28pt slot and 11pt side padding hold that copy, so both
    /// grow with it instead of clipping the second line.
    @ScaledMetric(relativeTo: .caption) private var badgeHeight: CGFloat = 28
    @ScaledMetric(relativeTo: .caption) private var badgePadding: CGFloat = 11

    init(
        candidate: GarmentCandidate,
        onRetake: @escaping () -> Void,
        onConfirm: @escaping (GarmentCandidate) -> Void,
        onDiscard: @escaping () -> Void
    ) {
        self.candidate = candidate
        self.onRetake = onRetake
        self.onConfirm = onConfirm
        self.onDiscard = onDiscard
        self.segmentationCutout = candidate.cutout
        _edited = State(initialValue: candidate)
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(
                    title: l("New Item", table: "AddGarment"),
                    onCancel: onRetake,
                    leadingLabel: l("Retake", table: "AddGarment"),
                    cancelTint: Theme.blue,
                    titleTint: theme.foreground,
                    saveTint: theme.foregroundTertiary,
                    padding: EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20)
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        preview
                            .padding(.horizontal, 20)
                            .padding(.top, 12)

                        SectionCaption(text: l("Read on device", table: "AddGarment"))
                            .padding(.top, 20)

                        InsetCard {
                            InsetRow(title: l("Name", table: "AddGarment")) {
                                TextField(l("Name", table: "AddGarment"), text: $edited.name)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: fieldSize))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Category", table: "AddGarment")) {
                                Picker("", selection: $edited.category) {
                                    ForEach(ClothingCategory.allCases) { category in
                                        Text(category.localizedLabel(l)).tag(category)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                                // A role still sitting on the previous
                                // category's mapping was never chosen, so it
                                // follows the new category; one the wearer
                                // picked is an override and stays picked.
                                .onChange(of: edited.category) { oldCategory, newCategory in
                                    if edited.role == oldCategory.role {
                                        edited.role = newCategory.role
                                    }
                                }
                            }
                            InsetRow(title: l("Season", table: "AddGarment")) {
                                Picker("", selection: $edited.season) {
                                    Text(l("Not set", table: "AddGarment")).tag(Season?.none)
                                    ForEach(Season.allCases) { season in
                                        Text(season.localizedLabel(l)).tag(Optional(season))
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Covers", table: "AddGarment")) {
                                Picker("", selection: $edited.bodyArea) {
                                    Text(l("Not set", table: "AddGarment")).tag(BodyArea?.none)
                                    ForEach(BodyArea.allCases) { area in
                                        Text(area.localizedLabel(l)).tag(Optional(area))
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Role", table: "AddGarment")) {
                                Picker("", selection: $edited.role) {
                                    Text(l("Not set", table: "AddGarment")).tag(GarmentRole?.none)
                                    ForEach(GarmentRole.allCases) { role in
                                        Text(role.localizedLabel(l)).tag(Optional(role))
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Colours", table: "AddGarment"), showsDivider: false) {
                                TextField(l("Colours", table: "AddGarment"), text: $edited.colours)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: fieldSize))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                        }
                        .padding(.horizontal, 20)

                        SectionFootnote(text: l("Read off the photo by Apple Intelligence. Correct anything it got wrong before saving.", table: "AddGarment"))
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)

                VStack(spacing: 10) {
                    AccentButton(title: l("Add to Closet", table: "AddGarment"), systemImage: "checkmark") {
                        onConfirm(edited)
                    }
                    // The glyph is from the design system, so the hint is the
                    // only place that says what saving does with the photo.
                    .accessibilityHint(l("Saves the garment to your closet", table: "AddGarment"))

                    GlassButton(title: l("Discard", table: "AddGarment"), action: onDiscard)
                        .accessibilityHint(l("Discards the photo and the detected details", table: "AddGarment"))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
    }

    private var preview: some View {
        ZStack {
            // The cut-out has no background of its own, so the ground behind
            // it is what the garment is read against: the mid-tone check keeps
            // a black garment and a white one both visible, where the dark
            // stage hid the first. The original photo brings its own backdrop,
            // and the stage still suits it.
            if edited.cutout != nil {
                Checkerboard()
            } else {
                theme.stage
            }

            if let image = edited.cutout ?? edited.original {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(24)
                    .shadow(color: .black.opacity(0.1), radius: 12, y: 10)
            }

            if edited.cutout != nil {
                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: badgeGlyphSize, weight: .bold))
                            Text(l("Background removed", table: "AddGarment"))
                                .font(.system(size: badgeSize, weight: .semibold))
                        }
                        .foregroundStyle(Theme.greenDeep)
                        .padding(.horizontal, badgePadding)
                        .frame(minHeight: badgeHeight)
                        .background(Theme.green.opacity(0.14), in: .capsule)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(14)
            }

            // Segmentation succeeding is not the user choosing the cut-out.
            // The photo is one tap away, and the corner is free: the status
            // badge owns the other one.
            if segmentationCutout != nil {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        photoControl
                    }
                }
                .padding(14)
            }
        }
        .frame(height: 232)
        .clipShape(.rect(cornerRadius: 26))
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(theme.cardBorder, lineWidth: 0.5)
        }
    }

    /// Whether the preview has fallen back to the untouched photo.
    private var showsOriginal: Bool {
        segmentationCutout != nil && edited.cutout == nil
    }

    /// One tap between the cut-out and the photo it came from.
    ///
    /// Saving uses the cut-out whenever there is one, so choosing the original
    /// sets it to nil: the garment is stored with the whole photo instead, and
    /// the name and details corrected below survive either way. The control is
    /// a toggle so a tap made by mistake costs another tap, not a retake.
    private var photoControl: some View {
        Button {
            edited.cutout = showsOriginal ? segmentationCutout : nil
        } label: {
            HStack(spacing: 6) {
                Image(systemName: showsOriginal ? "person.crop.rectangle" : "photo")
                    .font(.system(size: badgeGlyphSize, weight: .bold))
                Text(showsOriginal
                     ? l("Cut-out", table: "AddGarment")
                     : l("Original photo", table: "AddGarment"))
                    .font(.system(size: badgeSize, weight: .semibold))
            }
            .foregroundStyle(theme.foreground)
            .padding(.horizontal, badgePadding)
            .frame(minHeight: badgeHeight)
            .background(theme.card, in: .capsule)
        }
        .buttonStyle(.plain)
        .overlay {
            Capsule().strokeBorder(theme.cardBorder, lineWidth: 0.5)
        }
        // The chip's two words change with the state, so the label says what
        // the tap shows rather than what the chip is currently named.
        .accessibilityLabel(showsOriginal
            ? l("Show the cut-out", table: "AddGarment")
            : l("Show the original photo", table: "AddGarment"))
        .accessibilityHint(showsOriginal
            ? l("Saves the garment with its background removed", table: "AddGarment")
            : l("Saves the whole photo instead of the cut-out", table: "AddGarment"))
    }
}

// MARK: - Capture error

/// Processing failed. The copy is explicit that nothing was lost and offers
/// to keep what there is and label it by hand.
struct CaptureErrorView: View {
    let code: String
    /// Set when Apple Intelligence was the part that failed.
    var modelReason: ModelUnavailability? = nil
    /// Whether Vision's cut-out survived, so the fallback keeps it.
    var hasCutout = false
    let onRetake: () -> Void
    /// Nil when there is nothing to keep — a refused photo is not offered back
    /// under another name.
    var onKeepOriginal: (() -> Void)? = nil
    let onCancel: () -> Void

    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledControlHeight private var controlHeight

    /// 22, 18, 14, 13.5, 17, 16 and 10.5 at the default setting, scaled from
    /// title2, body, footnote, footnote, body, subheadline and caption — the
    /// nearer of caption's 12 and caption2's 10 for the monospaced code.
    @ScaledMetric(relativeTo: .title2) private var alertGlyphSize: CGFloat = 22
    /// The glyph's 44pt circle holds it: fixed at 44 it clipped a title2 glyph
    /// at AX5, so the slot scales with the glyph it frames.
    @ScaledMetric(relativeTo: .title2) private var alertSlot: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var titleSize: CGFloat = 18
    @ScaledMetric(relativeTo: .footnote) private var messageSize: CGFloat = 14
    @ScaledMetric(relativeTo: .footnote) private var tipSize: CGFloat = 13.5
    @ScaledMetric(relativeTo: .body) private var primaryActionSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var secondaryActionSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption) private var codeSize: CGFloat = 10.5

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: l("New Item", table: "AddGarment"), onCancel: onCancel)

                stages
            }
        }
        .preferredColorScheme(.dark)
    }

    /// The placeholder is decoration; past the accessibility sizes it steps
    /// aside so the panel — the title, the tips and the two actions, all of
    /// which grow — has the screen and can scroll. Without it the actions sat
    /// below the bottom edge and could not be reached at all.
    @ViewBuilder private var stages: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView { panelBody }
        } else {
            stage
                .frame(maxHeight: .infinity)
                .clipped()
            panelBody
        }
    }

    private var stage: some View {
        ZStack {
            Color(hex: 0x17171B)
            HatchPattern(color: .white.opacity(0.05), spacing: 8)
                .opacity(0.35)
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Theme.red.opacity(0.5), lineWidth: 1.5)
                .padding(.horizontal, 36)
                .padding(.vertical, 52)
        }
    }

    private var panelBody: some View {
        panel
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 40)
    }

    // The failures reach the same screen but are not the same problem: one
    // is about the photograph, one about the device, one about the camera.
    // Telling a user to move to a plainer surface when Apple Intelligence is
    // switched off sends them to fix something that was never wrong.
    private var isModelFailure: Bool { modelReason != nil || code == "ai_unavailable" }

    /// The photo policy said no. It has its own words because it is not a
    /// failure of the photo's quality and not one the user can retry past.
    private var isRefusal: Bool { code == PhotoIntake.refusedCode }

    private var title: String {
        if isRefusal { return l("This photo can't be used", table: "AddGarment") }
        if isModelFailure { return l("Couldn't describe the garment", table: "AddGarment") }
        switch code {
        case "capture_failed": return l("Couldn't take the photo", table: "AddGarment")
        case "invalid_image": return l("Couldn't read that photo", table: "AddGarment")
        case "subject_not_found": return l("Couldn't isolate the garment", table: "AddGarment")
        default: return l("Couldn't process the photo", table: "AddGarment")
        }
    }

    private var message: String {
        // One whole sentence per failure. The reason's own wording is never
        // spliced into a catalog sentence: the framework's English arriving in
        // the middle of a translated paragraph was the half-translated line
        // this screen used to show. The model layer owns the one sentence for
        // `.failed`; the availability cases and the bare `ai_unavailable` code
        // share this screen's sentence, and the tips below carry the detail.
        if isRefusal {
            return l("Fit Check doesn't add photos with sexual content or graphic violence. Nothing was saved, and the photo wasn't kept.", table: "AddGarment")
        }
        if let modelReason, case .failed = modelReason {
            return modelReason.message(l)
        }
        if isModelFailure {
            return l("Fit Check names and sorts garments with Apple Intelligence, and it isn't available right now. Your photo is still here. Nothing was saved.", table: "AddGarment")
        }
        switch code {
        case "capture_failed":
            return l("The camera didn't return a picture. Nothing was saved.", table: "AddGarment")
        case "subject_not_found":
            return l("The subject blends into the background. Your photo is still here. Nothing was saved.", table: "AddGarment")
        default:
            return l("Something went wrong reading this photo. Your photo is still here. Nothing was saved.", table: "AddGarment")
        }
    }

    private var tips: [String] {
        if isRefusal {
            return [
                l("Photograph the garment on its own", table: "AddGarment"),
                l("Or pick a different photo from your library", table: "AddGarment"),
            ]
        }
        if let modelReason {
            switch modelReason {
            case .notEnabled:
                return [
                    l("Check Settings › Apple Intelligence & Siri", table: "AddGarment"),
                    l("Or keep the photo and label it yourself", table: "AddGarment"),
                ]
            case .modelNotReady:
                return [
                    l("A first-time download can take a few minutes", table: "AddGarment"),
                    l("Or keep the photo and label it yourself", table: "AddGarment"),
                ]
            case .deviceNotEligible:
                return [l("Keep the photo and label it yourself", table: "AddGarment")]
            case .failed:
                return [
                    l("Try again in a moment", table: "AddGarment"),
                    l("Or keep the photo and label it yourself", table: "AddGarment"),
                ]
            }
        }
        if isModelFailure {
            return [
                l("Check Settings › Apple Intelligence & Siri", table: "AddGarment"),
                l("A first-time download can take a few minutes", table: "AddGarment"),
                l("Or keep the photo and label it yourself", table: "AddGarment"),
            ]
        }
        if code == "capture_failed" {
            return [
                l("Try the shutter again", table: "AddGarment"),
                l("Or pick a photo from your library", table: "AddGarment"),
            ]
        }
        return [
            l("Use a plain, contrasting surface", table: "AddGarment"),
            l("Fit the whole garment inside the frame", table: "AddGarment"),
            l("Avoid strong shadows and folds", table: "AddGarment"),
        ]
    }

    /// With a cut-out in hand there is nothing "original" about what is kept.
    private var keepTitle: String {
        hasCutout
            ? l("Label it myself", table: "AddGarment")
            : l("Keep original photo", table: "AddGarment")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: alertGlyphSize, weight: .light))
                    .foregroundStyle(Color(hex: 0xFF453A))
                    .frame(width: alertSlot, height: alertSlot)
                    .background(Theme.red.opacity(0.16), in: .circle)

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: titleSize, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.system(size: messageSize))
                        .lineSpacing(2)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(tips, id: \.self) { tip in
                    Text("· \(tip)")
                        .font(.system(size: tipSize))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 16))
            .padding(.top, 16)

            VStack(spacing: 9) {
                Button(action: onRetake) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise")
                        Text(l("Retake Photo", table: "AddGarment"))
                    }
                    .font(.system(size: primaryActionSize, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x0B0B0F))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: controlHeight)
                    .background(.white, in: .rect(cornerRadius: Theme.Radius.button))
                }
                .buttonStyle(.plain)

                // Only when there is something to keep. The refusal passes no
                // closure at all, so no screen states an outcome the policy
                // has just ruled out.
                if let onKeepOriginal {
                    Button(action: onKeepOriginal) {
                        Text(keepTitle)
                            .font(.system(size: secondaryActionSize, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: controlHeight)
                            .contentShape(.rect(cornerRadius: Theme.Radius.button))
                    }
                    // Same reason as `GlassButton`: `.buttonStyle(.glass)` sizes
                    // itself and this one came out taller than the white button
                    // above it.
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.button))
                }
            }
            .padding(.top, 18)

            Text(l("ERROR · \(code.uppercased())", table: "AddGarment"))
                .font(.system(size: codeSize, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.28))
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}
