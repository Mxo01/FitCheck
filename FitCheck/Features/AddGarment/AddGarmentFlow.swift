import SwiftUI
import SwiftData
import PhotosUI

/// Camera → Vision processing → review → save, plus the segmentation-failure
/// branch. Presented full-screen over the tabs.
struct AddGarmentFlow: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.localization) private var l

    @State private var camera = CameraController()
    @State private var pickerItem: PhotosPickerItem?
    @State private var lastCapture: UIImage?
    /// The cut-out from the last capture, when segmentation got that far.
    /// Kept so a description failure doesn't cost the user a cut-out that
    /// already worked.
    @State private var lastCutout: UIImage?

    /// The photo policy's check. A property rather than a call to the concrete
    /// adapter inside `process`, so the seam stays the one thing the flow
    /// knows about; the decision above it is `PhotoIntake`'s and is pure.
    private let photoSafety: any PhotoSafetyChecking = SystemPhotoSafety()

    var body: some View {
        ZStack {
            switch app.addFlow {
            case .camera:
                CaptureView(
                    camera: camera,
                    pickerItem: $pickerItem,
                    onShoot: shoot,
                    onCancel: askDiscard
                )
            case .processing:
                // Leaving `.processing` is what tells the running pass its
                // result is no longer wanted; see `isStillProcessing`.
                ProcessingView(onCancel: { app.addFlow = .camera })
            case .review:
                if let candidate = app.candidate {
                    ReviewView(
                        candidate: candidate,
                        onRetake: { app.addFlow = .camera },
                        onConfirm: save,
                        onDiscard: askDiscard
                    )
                }
            case .failed(let code, let reason):
                CaptureErrorView(
                    code: code,
                    modelReason: reason,
                    hasCutout: lastCutout != nil,
                    onRetake: { app.addFlow = .camera },
                    // A refused photo has nothing worth keeping: the button
                    // would offer to save exactly what the policy refuses.
                    onKeepOriginal: keepAction(for: code),
                    onCancel: askDiscard
                )
            case nil:
                EmptyView()
            }
        }
        .confirmationLayer()
        .task(id: app.addFlow) {
            // The session only runs while the viewfinder is on screen. Left
            // running through processing and review, it kept the camera — and
            // the green in-use indicator — live behind screens that show none.
            if app.addFlow == .camera {
                await camera.start()
            } else {
                camera.stop()
            }
        }
        .onDisappear { camera.stop() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            // Cleared straight away so picking the same photo again — after a
            // retake, say — is still a change the picker reports.
            pickerItem = nil
            Task { await loadFromLibrary(item) }
        }
    }

    // MARK: Capture

    private func shoot() {
        // A second tap while the first shot is in flight would start a second
        // capture over the first one's continuation.
        guard !camera.isCapturing else { return }
        Task {
            do {
                let photo = try await camera.capture()
                await process(photo)
            } catch is CancellationError {
                return
            } catch {
                lastCapture = nil
                app.addFlow = .failed(code: "capture_failed")
            }
        }
    }

    private func loadFromLibrary(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            app.showToast(
                .error,
                l("Couldn't read that photo", table: "AddGarment"),
                l("Try another image", table: "AddGarment")
            )
            return
        }
        await process(image)
    }

    /// Runs segmentation and classification, stepping the checklist as each
    /// stage completes.
    ///
    /// The photo policy comes first, before either of them: the segmenter and
    /// the classifier are the work a refused photo must never pay for, and a
    /// refusal must not leave a cut-out behind that the review screen could
    /// still offer to keep.
    private func process(_ photo: UIImage) async {
        lastCapture = photo
        lastCutout = nil
        app.processingStep = 0
        app.addFlow = .processing

        if let pixels = photo.cgImage {
            let verdict = await photoSafety.verdict(for: pixels)
            guard isStillProcessing(photo) else { return }
            if case .refuse = PhotoIntake(verdict) {
                // Nothing survives the refusal: no photo to keep, no cut-out,
                // no candidate, and so no `ClothingItem` to save.
                lastCapture = nil
                lastCutout = nil
                app.addFlow = .failed(code: PhotoIntake.refusedCode)
                return
            }
        }

        do {
            let cutout = try await GarmentSegmenter.segment(photo)
            guard isStillProcessing(photo) else { return }
            lastCutout = cutout
            app.processingStep = 2

            let candidate = try await GarmentClassifier.classify(
                cutout: cutout,
                original: photo,
                language: l.modelLanguage
            )
            guard isStillProcessing(photo) else { return }
            app.processingStep = 3

            // Let the final tick render before switching screens.
            try? await Task.sleep(for: .milliseconds(280))
            guard isStillProcessing(photo) else { return }
            app.candidate = candidate
            app.processingStep = 4
            app.addFlow = .review
        } catch let error as SegmentationError {
            guard isStillProcessing(photo) else { return }
            app.addFlow = .failed(code: error.code)
        } catch let error as ClassificationError {
            guard isStillProcessing(photo) else { return }
            // The cut-out worked; only the description didn't. The error
            // screen offers to keep it and label the garment by hand.
            app.addFlow = .failed(code: error.code, reason: error.reason)
        } catch {
            guard isStillProcessing(photo) else { return }
            app.addFlow = .failed(code: "processing_failed")
        }
    }

    /// Whether this photo's pass still owns the screen.
    ///
    /// Cancel, retake and discard all move the flow on while Vision and the
    /// model are still working, and nothing stops that work. Without this the
    /// abandoned pass landed afterwards and dragged the user from the
    /// viewfinder into the review — or the error screen — of a photo they had
    /// just cancelled.
    private func isStillProcessing(_ photo: UIImage) -> Bool {
        app.addFlow == .processing && lastCapture === photo
    }

    /// The keep action to offer for a failure, or nil when there is nothing to
    /// keep. Kept as a typed function rather than a ternary at the call site:
    /// it states the optional the error screen expects, and gives every other
    /// failure path the same closure it has always had.
    private func keepAction(for code: String) -> (() -> Void)? {
        if code == PhotoIntake.refusedCode { return nil }
        return keepOriginal
    }

    /// The escape hatch when processing fails: keep what there is and let the
    /// user label it by hand. That is the untouched photo when Vision couldn't
    /// isolate the garment, and the cut-out too when only the description
    /// failed.
    private func keepOriginal() {
        guard let photo = lastCapture else {
            app.addFlow = .camera
            return
        }
        // Nothing was read, so nothing is overridden: the category's own role
        // is what the review screen starts from.
        let category = ClothingCategory.tops
        app.candidate = GarmentCandidate(
            name: l("New Garment", table: "AddGarment"),
            category: category,
            warmth: .light,
            // Left unset rather than guessed: the wearer can fill them in,
            // and the stylist judges an unset garment from the rest.
            season: nil,
            bodyArea: nil,
            role: category.role,
            // Left blank on purpose: naming a colour is the model's job, and
            // it is the model that just failed. The user fills this in.
            colours: "",
            cutout: lastCutout,
            original: photo
        )
        app.addFlow = .review
    }

    // MARK: Save

    private func save(_ candidate: GarmentCandidate) {
        // Fall back to the original capture rather than storing a garment with
        // no image: an encode failure used to leave a placeholder tile with no
        // way to tell what went wrong.
        let cutoutData = candidate.cutout?.pngData()
        let originalData = candidate.original?.jpegData(compressionQuality: 0.85)

        if candidate.cutout != nil, cutoutData == nil {
            app.showToast(
                .warning,
                l("Kept the original photo", table: "AddGarment"),
                l("The cut-out couldn't be saved", table: "AddGarment")
            )
        }

        // Stored only when it is the wearer's: a role equal to the category's
        // own mapping was never chosen, and saved as an override it would pin
        // the garment to today's default instead of following a later category
        // change on the detail sheet.
        let roleOverride = candidate.role == candidate.category.role ? nil : candidate.role

        let item = ClothingItem(
            name: candidate.name,
            category: candidate.category,
            warmth: candidate.warmth,
            season: candidate.season,
            bodyArea: candidate.bodyArea,
            role: roleOverride,
            colours: candidate.colours,
            // Only a cut-out goes here. The original already has its own
            // field, which `displayImageData` falls back to; copying it in as
            // well stored every hand-labelled photo twice and put JPEG bytes
            // where the export expects a PNG.
            imageData: cutoutData,
            originalImageData: originalData
        )
        context.insert(item)
        try? context.save()

        app.addFlow = nil
        app.candidate = nil
        app.tab = .closet
        app.filter = nil
        app.showToast(
            .success,
            l("Added to your closet", table: "AddGarment"),
            l("\(candidate.name) · \(candidate.category.localizedLabel(l))", table: "AddGarment")
        )
    }

    /// Only asks when there is something to lose. Cancelling from the
    /// viewfinder before any shot has been taken discards nothing, so a
    /// confirmation there is just a second tap in the way.
    private func askDiscard() {
        guard lastCapture != nil || app.candidate != nil else {
            close()
            return
        }

        app.confirm(
            message: l("The photo and the detected details will be discarded. The garment won't be added to your closet.", table: "AddGarment"),
            action: l("Discard Photo", table: "AddGarment"),
            perform: close
        )
    }

    private func close() {
        app.addFlow = nil
        app.candidate = nil
        lastCapture = nil
        lastCutout = nil
    }
}

// MARK: - Capture

/// Live viewfinder with the framing guide and shutter.
struct CaptureView: View {
    let camera: CameraController
    @Binding var pickerItem: PhotosPickerItem?
    let onShoot: () -> Void
    let onCancel: () -> Void

    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The three sizes the unavailable state is set in — 28, 17 and 14 at the
    /// default setting — with the style `plan.md` assigns each bucket:
    /// largeTitle, body and footnote.
    @ScaledMetric(relativeTo: .largeTitle) private var unavailableGlyphSize: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var unavailableTitleSize: CGFloat = 17
    @ScaledMetric(relativeTo: .footnote) private var unavailableMessageSize: CGFloat = 14
    /// The framing tip: a 15pt glyph beside 13.5pt copy, scaled from
    /// subheadline and footnote respectively.
    @ScaledMetric(relativeTo: .subheadline) private var tipGlyphSize: CGFloat = 15
    @ScaledMetric(relativeTo: .footnote) private var tipSize: CGFloat = 13.5

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: l("New Item", table: "AddGarment"), onCancel: onCancel)

                // At the accessibility sizes the no-camera copy and the
                // controls are taller together than the screen, so everything
                // below the pinned chrome scrolls as one region: no slice of
                // the screen gets a scroll window of its own to cut a sentence
                // at. The live states keep the fixed stage and its controls.
                if dynamicTypeSize.isAccessibilitySize, let text = textCopy {
                    textRegion(text.title, text.message)
                } else {
                    stage
                    controls
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// The no-camera copy for the two text states, and nil for the live ones.
    ///
    /// The sentences live here rather than in the controller, which has no
    /// environment and so no resolved language.
    private var textCopy: (title: String, message: String)? {
        switch camera.status {
        case .denied:
            (
                l("Camera access is off", table: "AddGarment"),
                l("Enable it in Settings to photograph garments.", table: "AddGarment")
            )
        case .failed:
            (
                l("Camera unavailable", table: "AddGarment"),
                l("No camera is available on this device.", table: "AddGarment")
            )
        case .authorised, .idle:
            nil
        }
    }

    /// The middle region: the viewfinder, its loading stand-in, or the
    /// no-camera copy.
    ///
    /// The live states are one bounded stage — the picture fills it and the
    /// guide is laid over the picture. A text state reaches this only below the
    /// accessibility sizes, where the copy is far shorter than the stage; above
    /// them it is part of the scrolling region in `body`.
    @ViewBuilder
    private var stage: some View {
        if let text = textCopy {
            unavailableCopy(text.title, text.message, fillsStage: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x17171B))
                .clipped()
        } else {
            liveStage
        }
    }

    /// The viewfinder, or the progress stand-in while the session starts, under
    /// the framing guide.
    ///
    /// The guide is a fixed overlay here because the picture fills the stage:
    /// there is no copy whose height could size the box.
    private var liveStage: some View {
        ZStack {
            if case .authorised = camera.status {
                CameraPreview(session: camera.session)
                    .overlay {
                        guide
                            .padding(.horizontal, 36)
                            .padding(.vertical, 52)
                            .allowsHitTesting(false)
                    }
            } else {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        guide
                            .padding(.horizontal, 36)
                            .padding(.vertical, 52)
                            .allowsHitTesting(false)
                    }
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color(hex: 0x17171B))
        .clipped()
    }

    /// The two-point dashed rectangle. A shape, not a frame of its own: it
    /// takes the size of whatever it is drawn around, which is what lets the
    /// no-camera copy decide the box instead of escaping it.
    private var guide: some View {
        RoundedRectangle(cornerRadius: 20)
            .strokeBorder(
                .white.opacity(0.4),
                style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
            )
    }

    /// Air between the guide and the stage's edges: the design's 52pt at the
    /// standard sizes, where it is slack around a three-line block, and a few
    /// points at the accessibility sizes, where the copy needs the height far
    /// more than the frame needs the margin.
    private var guideAir: CGFloat { dynamicTypeSize.isAccessibilitySize ? 8 : 52 }

    /// The copy's own inset inside the guide. 4pt is what the message carried
    /// against the stage's edge before the guide was drawn around it — 36pt of
    /// frame plus these 4 make the resting 40pt it has always had — and at the
    /// accessibility sizes it widens to 12 so a much larger glyph keeps clear of
    /// the dashed stroke instead of sitting on it.
    private var copyInset: CGFloat { dynamicTypeSize.isAccessibilitySize ? 12 : 4 }

    /// The no-camera states at the accessibility sizes, where the copy is
    /// taller than the stage ever is: the whole region below the chrome scrolls
    /// as one.
    ///
    /// The copy, the tip caption and the shutter are taller together than the
    /// screen, and the chrome and the controls are fixed, so the slice between
    /// them can never hold three sentences at AX5. Scrolling the region — not
    /// the copy inside it — gives every part of it the height it asks for and
    /// leaves one gesture reaching all of it, with nothing cut mid-sentence:
    /// the guide is drawn around the copy, which is what lets the box grow with
    /// the words. A screen that looks static should not rubber-band.
    private func textRegion(_ title: String, _ message: String) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                unavailableCopy(title, message, fillsStage: false)
                    .frame(maxWidth: .infinity)
                    .background(Color(hex: 0x17171B))
                controls
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The framed copy. `fillsStage` is what the stage's height means here: the
    /// filled layout stretches the guide to the stage, the scrolling one lets
    /// the text decide, so nothing is proposed a height it would truncate into.
    private func unavailableCopy(
        _ title: String,
        _ message: String,
        fillsStage: Bool
    ) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.fill")
                .font(.system(size: unavailableGlyphSize))
                .foregroundStyle(.white.opacity(0.35))
            Text(title)
                .font(.system(size: unavailableTitleSize, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.system(size: unavailableMessageSize))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, copyInset)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: fillsStage ? .infinity : nil)
        .overlay { guide }
        .padding(.horizontal, 36)
        .padding(.vertical, guideAir)
    }

    private var controls: some View {
        VStack(spacing: 24) {
            HStack(spacing: 9) {
                Image(systemName: "info.circle")
                    .font(.system(size: tipGlyphSize))
                Text(l("Lay the garment flat on a plain surface. One item per photo.", table: "AddGarment"))
                    .font(.system(size: tipSize))
                    .lineSpacing(1.5)
                    // The whole sentence is the instruction, so the row takes
                    // the height it needs: left to the row's proposal, the
                    // last words were dropped for "…plain s" at AX5.
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))

            // The two glyph buttons are targets, not type: their 52pt and the
            // shutter's 60pt stay put, and only the glyphs inside them grow.
            HStack {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    LibraryGlyph()
                }
                // The button shows only a glyph, so VoiceOver had nothing to
                // read here but "button".
                .accessibilityLabel(l("Choose from library", table: "AddGarment"))
                .accessibilityHint(l("Picks a photo you already took", table: "AddGarment"))

                Spacer()

                Button(action: onShoot) {
                    Circle()
                        .fill(Color(hex: 0xFEFEFE))
                        .frame(width: 60, height: 60)
                        .padding(3.5)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.9), lineWidth: 3.5)
                        }
                }
                .buttonStyle(.plain)
                .disabled({
                    if case .authorised = camera.status { camera.isCapturing } else { true }
                }())
                // A drawn circle carries no label of its own: the shutter used
                // to be the one control on the screen VoiceOver could only
                // call "button".
                .accessibilityLabel(l("Take photo", table: "AddGarment"))
                .accessibilityHint(l("Captures the garment in the frame", table: "AddGarment"))

                Spacer()

                Color.clear.frame(width: 52, height: 52)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 40)
    }
}

/// The photo-library button's glyph.
///
/// A view of its own because `PhotosPicker` takes its label in a `@Sendable`
/// closure: reading a `@ScaledMetric` inside that closure is
/// main-actor-isolated state crossing into it, which Swift 6 rejects. Here the
/// wrapper is read in a main-actor `body` and only the `PhotosPicker` call site
/// — no metric, no `self` — sits inside the closure. 20pt at the default
/// setting, scaled from title3.
private struct LibraryGlyph: View {
    @ScaledMetric(relativeTo: .title3) private var glyphSize: CGFloat = 20

    var body: some View {
        Image(systemName: "photo.on.rectangle")
            .font(.system(size: glyphSize))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 52, height: 52)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))
    }
}

/// Shared top bar across the capture and review screens.
///
/// The three slots flip to two rows at the accessibility sizes: a title
/// wedged between two actions keeps about four characters of width per line
/// at AX5, so the title takes the full width and the two actions share the
/// row under it. Below that the bar is the single row it has always been —
/// the layout is a branch on the text size, never a smaller title.
struct CaptureChrome: View {
    let title: String
    let onCancel: () -> Void
    /// The leading action's copy. Nil is the capture screens' "Cancel", which
    /// is shared copy and lives in the Common catalog.
    var leadingLabel: String?
    var cancelTint: Color = .white.opacity(0.9)
    var titleTint: Color = .white.opacity(0.9)
    var saveTint: Color = .white.opacity(0.25)
    var padding = EdgeInsets(top: 12, leading: 20, bottom: 16, trailing: 20)

    @Environment(\.localization) private var l
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Both the actions and the title are 17pt at the default setting, so both
    /// scale from body; they are declared apart because they are different
    /// roles that happen to agree on the number today.
    @ScaledMetric(relativeTo: .body) private var actionSize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var titleSize: CGFloat = 17

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    titleText
                    HStack {
                        cancelButton
                        Spacer(minLength: 12)
                        saveLabel
                    }
                }
            } else {
                HStack {
                    cancelButton
                    Spacer()
                    titleText
                    Spacer()
                    saveLabel
                }
            }
        }
        .padding(padding)
    }

    private var cancelButton: some View {
        Button(
            leadingLabel ?? l("Cancel", table: "Common"),
            action: onCancel
        )
        .font(.system(size: actionSize))
        .foregroundStyle(cancelTint)
        .buttonStyle(.plain)
    }

    private var titleText: some View {
        Text(title)
            .font(.system(size: titleSize, weight: .semibold))
            .foregroundStyle(titleTint)
            // Multi-line in the stacked bar, and still allowed to wrap in the
            // one-row bar rather than truncating the screen's name.
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Inert chrome, not a control: it shows where saving happens, and the
    /// action that saves is "Add to Closet" at the foot of the review. Leaving
    /// it in the accessibility tree offered VoiceOver a "Save" that does
    /// nothing.
    private var saveLabel: some View {
        Text(l("Save", table: "Common"))
            .font(.system(size: actionSize))
            .foregroundStyle(saveTint)
            .accessibilityHidden(true)
    }
}
