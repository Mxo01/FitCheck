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
                    onKeepOriginal: keepOriginal,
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
    private func process(_ photo: UIImage) async {
        lastCapture = photo
        lastCutout = nil
        app.processingStep = 0
        app.addFlow = .processing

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

    /// The escape hatch when processing fails: keep what there is and let the
    /// user label it by hand. That is the untouched photo when Vision couldn't
    /// isolate the garment, and the cut-out too when only the description
    /// failed.
    private func keepOriginal() {
        guard let photo = lastCapture else {
            app.addFlow = .camera
            return
        }
        app.candidate = GarmentCandidate(
            name: l("New Garment", table: "AddGarment"),
            category: .tops,
            warmth: .allSeason,
            // Left unset rather than guessed: the wearer can fill them in,
            // and the stylist judges an unset garment from the rest.
            season: nil,
            bodyArea: nil,
            role: nil,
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

        let item = ClothingItem(
            name: candidate.name,
            category: candidate.category,
            warmth: candidate.warmth,
            season: candidate.season,
            bodyArea: candidate.bodyArea,
            role: candidate.role,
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

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: l("New Item", table: "AddGarment"), onCancel: onCancel)

                ZStack {
                    switch camera.status {
                    case .authorised:
                        CameraPreview(session: camera.session)
                    case .denied:
                        unavailable(
                            l("Camera access is off", table: "AddGarment"),
                            l("Enable it in Settings to photograph garments.", table: "AddGarment")
                        )
                    case .failed:
                        unavailable(
                            l("Camera unavailable", table: "AddGarment"),
                            l("No camera is available on this device.", table: "AddGarment")
                        )
                    case .idle:
                        ProgressView().tint(.white)
                    }

                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(
                            .white.opacity(0.4),
                            style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                        )
                        .padding(.horizontal, 36)
                        .padding(.vertical, 52)
                        .allowsHitTesting(false)
                }
                .frame(maxHeight: .infinity)
                .background(Color(hex: 0x17171B))
                .clipped()

                controls
            }
        }
        .preferredColorScheme(.dark)
    }

    private func unavailable(_ title: String, _ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.fill")
                .font(.system(size: 28))
                .foregroundStyle(.white.opacity(0.35))
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 40)
        }
    }

    private var controls: some View {
        VStack(spacing: 24) {
            HStack(spacing: 9) {
                Image(systemName: "info.circle")
                    .font(.system(size: 15))
                Text(l("Lay the garment flat on a plain surface. One item per photo.", table: "AddGarment"))
                    .font(.system(size: 13.5))
                    .lineSpacing(1.5)
            }
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))

            HStack {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 52, height: 52)
                        .glassEffect(.regular, in: .rect(cornerRadius: 12))
                }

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

                Spacer()

                Color.clear.frame(width: 52, height: 52)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 40)
    }
}

/// Shared top bar across the capture screens.
struct CaptureChrome: View {
    let title: String
    let onCancel: () -> Void
    var cancelTint: Color = .white.opacity(0.9)

    @Environment(\.localization) private var l

    var body: some View {
        HStack {
            Button(l("Cancel", table: "AddGarment"), action: onCancel)
                .font(.system(size: 17))
                .foregroundStyle(cancelTint)
                .buttonStyle(.plain)

            Spacer()

            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))

            Spacer()

            Text(l("Save", table: "AddGarment"))
                .font(.system(size: 17))
                .foregroundStyle(.white.opacity(0.25))
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
}
