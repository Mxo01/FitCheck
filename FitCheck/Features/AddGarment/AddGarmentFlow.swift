import SwiftUI
import SwiftData
import PhotosUI

/// Camera → Vision processing → review → save, plus the segmentation-failure
/// branch. Presented full-screen over the tabs.
struct AddGarmentFlow: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context

    @State private var camera = CameraController()
    @State private var pickerItem: PhotosPickerItem?
    @State private var lastCapture: UIImage?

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
            case .failed(let code):
                CaptureErrorView(
                    code: code,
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
            if app.addFlow == .camera { await camera.start() }
        }
        .onDisappear { camera.stop() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadFromLibrary(item) }
        }
    }

    // MARK: Capture

    private func shoot() {
        Task {
            do {
                let photo = try await camera.capture()
                await process(photo)
            } catch {
                lastCapture = nil
                app.addFlow = .failed(code: "capture_failed")
            }
        }
    }

    private func loadFromLibrary(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            app.showToast(.error, "Couldn't read that photo", "Try another image")
            return
        }
        await process(image)
    }

    /// Runs segmentation and classification, stepping the checklist as each
    /// stage completes.
    private func process(_ photo: UIImage) async {
        lastCapture = photo
        app.processingStep = 0
        app.addFlow = .processing

        do {
            let cutout = try await GarmentSegmenter.segment(photo)
            app.processingStep = 2

            let candidate = try await GarmentClassifier.classify(cutout: cutout, original: photo)
            app.processingStep = 3

            // Let the final tick render before switching screens.
            try? await Task.sleep(for: .milliseconds(280))
            app.candidate = candidate
            app.processingStep = 4
            app.addFlow = .review
        } catch let error as SegmentationError {
            app.addFlow = .failed(code: error.code)
        } catch let error as ClassificationError {
            // The cut-out worked; only the description didn't. "Keep original
            // photo" still leads to the review screen, where every field is
            // editable by hand.
            app.addFlow = .failed(code: error.code)
        } catch {
            app.addFlow = .failed(code: "processing_failed")
        }
    }

    /// The escape hatch when Vision can't isolate the garment: keep the
    /// untouched photo and let the user label it by hand.
    private func keepOriginal() {
        guard let photo = lastCapture else {
            app.addFlow = .camera
            return
        }
        app.candidate = GarmentCandidate(
            name: "New Garment",
            category: .tops,
            warmth: .allSeason,
            season: .yearRound,
            bodyArea: .upperBody,
            role: .essential,
            // Left blank on purpose: naming a colour is the model's job, and
            // it is the model that just failed. The user fills this in.
            colours: "",
            cutout: nil,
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
            app.showToast(.warning, "Kept the original photo", "The cut-out couldn't be saved")
        }

        let item = ClothingItem(
            name: candidate.name,
            category: candidate.category,
            warmth: candidate.warmth,
            season: candidate.season,
            bodyArea: candidate.bodyArea,
            role: candidate.role,
            colours: candidate.colours,
            imageData: cutoutData ?? originalData,
            originalImageData: originalData
        )
        context.insert(item)
        try? context.save()

        app.addFlow = nil
        app.candidate = nil
        app.tab = .closet
        app.filter = nil
        app.showToast(.success, "Added to your closet", "\(candidate.name) · \(candidate.category.label)")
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
            message: "The photo and the detected details will be discarded. The garment won't be added to your closet.",
            action: "Discard Photo",
            perform: close
        )
    }

    private func close() {
        app.addFlow = nil
        app.candidate = nil
        lastCapture = nil
    }
}

// MARK: - Capture

/// Live viewfinder with the framing guide and shutter.
struct CaptureView: View {
    let camera: CameraController
    @Binding var pickerItem: PhotosPickerItem?
    let onShoot: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color(hex: 0x0A0A0C).ignoresSafeArea()

            VStack(spacing: 0) {
                CaptureChrome(title: "New Item", onCancel: onCancel)

                ZStack {
                    switch camera.status {
                    case .authorised:
                        CameraPreview(session: camera.session)
                    case .denied:
                        unavailable(
                            "Camera access is off",
                            "Enable it in Settings to photograph garments."
                        )
                    case .failed(let reason):
                        unavailable("Camera unavailable", reason)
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
                Text("Lay the garment flat on a plain surface. One item per photo.")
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
                .disabled({ if case .authorised = camera.status { false } else { true } }())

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

    var body: some View {
        HStack {
            Button("Cancel", action: onCancel)
                .font(.system(size: 17))
                .foregroundStyle(cancelTint)
                .buttonStyle(.plain)

            Spacer()

            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))

            Spacer()

            Text("Save")
                .font(.system(size: 17))
                .foregroundStyle(.white.opacity(0.25))
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
}
