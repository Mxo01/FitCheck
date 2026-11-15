import AVFoundation
import SwiftUI

/// Thin wrapper over an `AVCaptureSession` configured for single-shot photo
/// capture of a garment laid flat.
@MainActor
@Observable
final class CameraController: NSObject {
    /// `.failed` carries no copy: a controller has no environment and cannot
    /// know the resolved language, so the sentence lives in the catalog and is
    /// read by the view that shows it.
    enum Status { case idle, authorised, denied, failed }

    private(set) var status: Status = .idle
    /// True from the shutter press until the photo (or its error) arrives.
    private(set) var isCapturing = false

    /// `AVCaptureSession` is internally synchronised but not `Sendable`.
    /// AVFoundation's own contract is that configuration and start/stop happen
    /// on one serial queue, which `sessionQueue` provides — so the unchecked
    /// annotation is describing a guarantee the queue actually enforces.
    nonisolated(unsafe) let session = AVCaptureSession()
    nonisolated(unsafe) private let output = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.mxo01.FitCheck.camera")

    private var captureContinuation: CheckedContinuation<UIImage, Error>?
    private var isConfigured = false

    func start() async {
        guard await authorise() else {
            status = .denied
            return
        }
        configure()
        guard case .authorised = status else { return }

        // `startRunning` blocks until the first frame; never on the main actor.
        await withCheckedContinuation { continuation in
            sessionQueue.async { [session] in
                if !session.isRunning { session.startRunning() }
                continuation.resume()
            }
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func capture() async throws -> UIImage {
        // One shot at a time. A second capture used to overwrite the first's
        // continuation, which then never resumed: its task hung for good.
        guard captureContinuation == nil else { throw CancellationError() }
        isCapturing = true
        return try await withCheckedThrowingContinuation { continuation in
            captureContinuation = continuation
            let settings = AVCapturePhotoSettings()
            settings.flashMode = .auto
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: Setup

    private func authorise() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }

    private func configure() {
        guard !isConfigured else {
            status = .authorised
            return
        }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(
            .builtInWideAngleCamera, for: .video, position: .back
        ),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input),
              session.canAddOutput(output)
        else {
            session.commitConfiguration()
            status = .failed
            return
        }

        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()

        isConfigured = true
        status = .authorised
    }

    private func finish(_ result: Result<UIImage, Error>) {
        guard let continuation = captureContinuation else { return }
        captureContinuation = nil
        isCapturing = false
        continuation.resume(with: result)
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let result: Result<UIImage, Error>
        if let error {
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation(),
                  let image = UIImage(data: data) {
            result = .success(image)
        } else {
            result = .failure(SegmentationError.invalidImage)
        }
        Task { @MainActor in finish(result) }
    }
}

/// Hosts the `AVCaptureVideoPreviewLayer`.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
