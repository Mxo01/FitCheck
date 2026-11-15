import SwiftUI

/// Vision is isolating the garment. The step list is real progress: each tick
/// corresponds to a stage that actually completed.
struct ProcessingView: View {
    let onCancel: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.localization) private var l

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

                ShimmerPanel()
                    .frame(maxHeight: .infinity)

                panel
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                Text(l("Processing photo", table: "AddGarment"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 12, design: .monospaced))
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
                                .font(.system(size: 16))
                                .foregroundStyle(.white, Theme.green)
                        } else {
                            Circle()
                                .strokeBorder(.white.opacity(0.3), lineWidth: 2)
                                .frame(width: 17, height: 17)
                        }

                        Text(label)
                            .font(.system(size: 14.5))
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
                    .font(.system(size: 12))
                Text(l("Vision runs on device. Photo never uploaded.", table: "AddGarment"))
                    .font(.system(size: 12.5))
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
        _edited = State(initialValue: candidate)
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button(l("Retake", table: "AddGarment"), action: onRetake)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.blue)
                        .buttonStyle(.plain)
                    Spacer()
                    Text(l("New Item", table: "AddGarment"))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Spacer()
                    Text(l("Save", table: "AddGarment"))
                        .font(.system(size: 17))
                        .foregroundStyle(theme.foregroundTertiary)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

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
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Category", table: "AddGarment")) {
                                Picker("", selection: $edited.category) {
                                    ForEach(ClothingCategory.allCases) { category in
                                        Text(category.localizedLabel(l)).tag(category)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: l("Warmth", table: "AddGarment")) {
                                Picker("", selection: $edited.warmth) {
                                    ForEach(Warmth.allCases) { warmth in
                                        Text(warmth.localizedLabel(l)).tag(warmth)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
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
                                    .font(.system(size: 17))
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
                    GlassButton(title: l("Discard", table: "AddGarment"), action: onDiscard)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
    }

    private var preview: some View {
        ZStack {
            theme.stage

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
                                .font(.system(size: 11, weight: .bold))
                            Text(l("Background removed", table: "AddGarment"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Theme.greenDeep)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(Theme.green.opacity(0.14), in: .capsule)
                        Spacer()
                    }
                    Spacer()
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
    let onKeepOriginal: () -> Void
    let onCancel: () -> Void

    @Environment(\.localization) private var l

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: l("New Item", table: "AddGarment"), onCancel: onCancel)

                ZStack {
                    Color(hex: 0x17171B)
                    HatchPattern(color: .white.opacity(0.05), spacing: 8)
                        .opacity(0.35)
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Theme.red.opacity(0.5), lineWidth: 1.5)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 52)
                }
                .frame(maxHeight: .infinity)
                .clipped()

                panel
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
    }

    // The failures reach the same screen but are not the same problem: one
    // is about the photograph, one about the device, one about the camera.
    // Telling a user to move to a plainer surface when Apple Intelligence is
    // switched off sends them to fix something that was never wrong.
    private var isModelFailure: Bool { modelReason != nil || code == "ai_unavailable" }

    private var title: String {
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
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Color(hex: 0xFF453A))
                    .frame(width: 44, height: 44)
                    .background(Theme.red.opacity(0.16), in: .circle)

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(tips, id: \.self) { tip in
                    Text("· \(tip)")
                        .font(.system(size: 13.5))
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x0B0B0F))
                    .frame(maxWidth: .infinity)
                    .frame(height: Theme.controlHeight)
                    .background(.white, in: .rect(cornerRadius: Theme.Radius.button))
                }
                .buttonStyle(.plain)

                Button(action: onKeepOriginal) {
                    Text(keepTitle)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: Theme.controlHeight)
                        .contentShape(.rect(cornerRadius: Theme.Radius.button))
                }
                // Same reason as `GlassButton`: `.buttonStyle(.glass)` sizes
                // itself and this one came out taller than the white button
                // above it.
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.button))
            }
            .padding(.top, 18)

            Text(l("ERROR · \(code.uppercased())", table: "AddGarment"))
                .font(.system(size: 10.5, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.28))
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}
