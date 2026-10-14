import SwiftUI

/// Vision is isolating the garment. The step list is real progress: each tick
/// corresponds to a stage that actually completed.
struct ProcessingView: View {
    let onCancel: () -> Void

    @Environment(AppState.self) private var app

    private let steps = [
        "Garment isolated",
        "Background removed",
        "Detecting category & colours",
        "Saving to closet",
    ]

    private var percent: Int { Int(Double(app.processingStep) / 4 * 100) }

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(
                    title: "New Item",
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
                Text("Processing photo")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(percent)%")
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
                Text("Vision runs on device. Photo never uploaded.")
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
                    Button("Retake", action: onRetake)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.blue)
                        .buttonStyle(.plain)
                    Spacer()
                    Text("New Item")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Spacer()
                    Text("Save")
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

                        SectionCaption(text: "Read on device")
                            .padding(.top, 20)

                        InsetCard {
                            InsetRow(title: "Name") {
                                TextField("Name", text: $edited.name)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Category") {
                                Picker("", selection: $edited.category) {
                                    ForEach(ClothingCategory.allCases) { category in
                                        Text(category.label).tag(category)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Warmth") {
                                Picker("", selection: $edited.warmth) {
                                    ForEach(Warmth.allCases) { warmth in
                                        Text(warmth.label).tag(warmth)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Season") {
                                Picker("", selection: $edited.season) {
                                    ForEach(Season.allCases) { season in
                                        Text(season.label).tag(season)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Covers") {
                                Picker("", selection: $edited.bodyArea) {
                                    ForEach(BodyArea.allCases) { area in
                                        Text(area.label).tag(area)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Role") {
                                Picker("", selection: $edited.role) {
                                    ForEach(GarmentRole.allCases) { role in
                                        Text(role.label).tag(role)
                                    }
                                }
                                .tint(theme.foregroundSecondary)
                            }
                            InsetRow(title: "Colours", showsDivider: false) {
                                TextField("Colours", text: $edited.colours)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.foregroundSecondary)
                            }
                        }
                        .padding(.horizontal, 20)

                        SectionFootnote(text: "Read off the photo by Apple Intelligence. Correct anything it got wrong before saving.")
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                // Correcting the kind of garment carries what that kind
                // usually covers and contributes with it. Left alone, turning
                // a misread "Tops" into "Shoes" saved a pair of shoes that
                // covers the upper body.
                .onChange(of: edited.category) { old, new in
                    if edited.bodyArea == old.typicalBodyArea { edited.bodyArea = new.typicalBodyArea }
                    if edited.role == old.typicalRole { edited.role = new.typicalRole }
                }

                VStack(spacing: 10) {
                    AccentButton(title: "Add to Closet", systemImage: "checkmark") {
                        onConfirm(edited)
                    }
                    GlassButton(title: "Discard", action: onDiscard)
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
                            Text("Background removed")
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

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: "New Item", onCancel: onCancel)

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
        if isModelFailure { return "Couldn't describe the garment" }
        switch code {
        case "capture_failed": return "Couldn't take the photo"
        case "invalid_image": return "Couldn't read that photo"
        case "subject_not_found": return "Couldn't isolate the garment"
        default: return "Couldn't process the photo"
        }
    }

    private var message: String {
        if let modelReason {
            switch modelReason {
            case .failed(let reason):
                return "\(reason) Your photo is still here. Nothing was saved."
            default:
                return "Fit Check names and sorts garments with Apple Intelligence. \(modelReason.message) Your photo is still here. Nothing was saved."
            }
        }
        if isModelFailure {
            return "Fit Check names and sorts garments with Apple Intelligence, and it isn't available right now. Your photo is still here. Nothing was saved."
        }
        switch code {
        case "capture_failed":
            return "The camera didn't return a picture. Nothing was saved."
        case "subject_not_found":
            return "The subject blends into the background. Your photo is still here. Nothing was saved."
        default:
            return "Something went wrong reading this photo. Your photo is still here. Nothing was saved."
        }
    }

    private var tips: [String] {
        if let modelReason {
            switch modelReason {
            case .notEnabled:
                return ["Check Settings › Apple Intelligence & Siri", "Or keep the photo and label it yourself"]
            case .modelNotReady:
                return ["A first-time download can take a few minutes", "Or keep the photo and label it yourself"]
            case .deviceNotEligible:
                return ["Keep the photo and label it yourself"]
            case .failed:
                return ["Try again in a moment", "Or keep the photo and label it yourself"]
            }
        }
        if isModelFailure {
            return [
                "Check Settings › Apple Intelligence & Siri",
                "A first-time download can take a few minutes",
                "Or keep the photo and label it yourself",
            ]
        }
        if code == "capture_failed" {
            return ["Try the shutter again", "Or pick a photo from your library"]
        }
        return [
            "Use a plain, contrasting surface",
            "Fit the whole garment inside the frame",
            "Avoid strong shadows and folds",
        ]
    }

    /// With a cut-out in hand there is nothing "original" about what is kept.
    private var keepTitle: String {
        hasCutout ? "Label it myself" : "Keep original photo"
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
                        Text("Retake Photo")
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

            Text("ERROR · \(code.uppercased())")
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
