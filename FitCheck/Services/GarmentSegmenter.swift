import Foundation
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

enum SegmentationError: LocalizedError {
    /// Vision found no foreground instance — the garment blends into the
    /// background. This is the prototype's `subject_not_found` state.
    case subjectNotFound
    case invalidImage
    case processingFailed(String)

    var errorDescription: String? {
        switch self {
        case .subjectNotFound:
            "The subject blends into the background."
        case .invalidImage:
            "That photo couldn't be read."
        case .processingFailed(let reason):
            reason
        }
    }

    var code: String {
        switch self {
        case .subjectNotFound: "subject_not_found"
        case .invalidImage: "invalid_image"
        case .processingFailed: "processing_failed"
        }
    }
}

/// One colour the segmenter measured, and how much of the garment it covers.
///
/// A share rather than a word: `#3A4A78` at 61% and `#F4F1EA` at 3% say the
/// indigo is the garment's own colour and the near-white is a highlight. What
/// the colour is *called* stays the model's judgement.
struct ColourShare: Equatable, Sendable {
    let hex: String
    /// 0...1 of the cut-out's opaque pixels.
    let share: Double
}

/// Lifts a garment off its background using Vision's foreground instance
/// mask, then samples the cut-out for its dominant colours as raw values.
///
/// Everything here runs on-device; the photo is never uploaded.
struct GarmentSegmenter {
    private static let context = CIContext()

    /// Returns the garment isolated on transparency.
    ///
    /// The largest instance is the garment — a photo of one item on a surface
    /// can still hand back a speck of shadow or a fold as a subject of its
    /// own, and the frame is not the place to show which one Vision preferred.
    /// Its mask becomes a matte that `CutoutMatte` erodes, feathers and pads,
    /// and the photo's own pixels are composited through it.
    static func segment(_ image: UIImage) async throws -> UIImage {
        // Vision and the compositor have to agree on which pixel is where, so
        // the orientation is applied once here rather than passed around: a
        // `.right` capture would otherwise be upright to one and sideways to
        // the other.
        guard let upright = uprightCGImage(image) else { throw SegmentationError.invalidImage }

        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: upright)

        do {
            try handler.perform([request])
        } catch {
            throw SegmentationError.processingFailed(error.localizedDescription)
        }

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty else {
            throw SegmentationError.subjectNotFound
        }

        let mattes = try mattes(of: observation, from: handler)
        guard let largest = CutoutMatte.largestIndex(among: mattes),
              let refined = CutoutMatte.refined(mattes[largest]) else {
            throw SegmentationError.subjectNotFound
        }

        let fitted = CutoutMatte.fittedToContent(refined)
        let source = CIImage(cgImage: upright)

        guard let composite = CutoutMatte.composite(source, through: fitted),
              let output = context.createCGImage(composite, from: composite.extent) else {
            throw SegmentationError.processingFailed("Couldn't render the cut-out.")
        }

        return UIImage(cgImage: output)
    }

    // MARK: - Instances and masks

    /// One matte per foreground instance Vision found, in its own order.
    ///
    /// The scaled mask covers the whole frame at the photo's own size, so an
    /// instance's coverage is a straight count of the pixels it keeps —
    /// `CutoutMatte.largestIndex` does the counting and picks the garment.
    private static func mattes(
        of observation: VNInstanceMaskObservation,
        from handler: VNImageRequestHandler
    ) throws -> [CutoutMatte.Matte] {
        var mattes: [CutoutMatte.Matte] = []

        for index in observation.allInstances.sorted() {
            let mask: CVPixelBuffer
            do {
                mask = try observation.generateScaledMaskForImage(
                    forInstances: IndexSet(integer: index),
                    from: handler
                )
            } catch {
                throw SegmentationError.processingFailed(error.localizedDescription)
            }

            guard let instance = matte(from: mask) else {
                throw SegmentationError.processingFailed("Couldn't read the garment's outline.")
            }
            mattes.append(instance)
        }

        return mattes
    }

    /// Copies a one-component mask out of its pixel buffer.
    ///
    /// Rows are padded to the buffer's stride, so the mask is copied row by
    /// row rather than wholesale.
    private static func matte(from mask: CVPixelBuffer) -> CutoutMatte.Matte? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }

        let width = CVPixelBufferGetWidth(mask)
        let height = CVPixelBufferGetHeight(mask)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }

        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        var alpha = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            alpha.replaceSubrange(
                row * width..<((row + 1) * width),
                with: UnsafeBufferPointer(start: pixels + row * rowBytes, count: width)
            )
        }

        return CutoutMatte.matte(alpha: alpha, width: width, height: height)
    }

    /// The photo as pixels with no orientation left to apply.
    private static func uprightCGImage(_ image: UIImage) -> CGImage? {
        guard let cgImage = image.cgImage else { return nil }
        guard image.imageOrientation != .up else { return cgImage }

        let oriented = CIImage(cgImage: cgImage)
            .oriented(image.imageOrientation.cgOrientation)
        return context.createCGImage(oriented, from: oriented.extent)
    }

    /// The most prominent colours in the cut-out, with the share of the
    /// garment's visible area each covers.
    ///
    /// This measures the image and stops there: turning `#3A4A78` into
    /// "Indigo" is a judgement, and judgements belong to the model. An earlier
    /// version matched each pixel against a fixed list of nineteen colour
    /// names here, which meant the app decided what a colour was called before
    /// anything had looked at the garment.
    static func colourShares(in image: UIImage, limit: Int = 3) -> [ColourShare] {
        guard let cgImage = image.cgImage else { return [] }
        let ciImage = CIImage(cgImage: cgImage)

        // Downsample hard: we only need broad colour mass, not detail.
        let side = 32
        guard let buffer = renderSwatch(ciImage, side: side) else { return [] }

        // Bucket into a coarse 6×6×6 cube so near-identical pixels group, then
        // report each bucket's true average rather than the bucket's centre.
        var bins: [Int: Bin] = [:]

        for pixel in buffer where pixel.alpha > 0.5 {
            let level = { (value: Double) in min(5, max(0, Int(value * 6))) }
            let key = level(pixel.red) * 36 + level(pixel.green) * 6 + level(pixel.blue)
            var bin = bins[key] ?? Bin()
            bin.red += pixel.red
            bin.green += pixel.green
            bin.blue += pixel.blue
            bin.count += 1
            bins[key] = bin
        }

        // Transparency is not garment: the denominator is the same opaque
        // pixels the bins counted, so the shares of the reported colours are a
        // fraction of what is visible.
        let visible = bins.values.reduce(0) { $0 + $1.count }
        guard visible > 0 else { return [] }

        return bins
            .values
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .map { bin in
                let channel = { (total: Double) in
                    Int((total / Double(bin.count) * 255).rounded())
                }
                return ColourShare(
                    hex: String(format: "#%02X%02X%02X",
                                channel(bin.red), channel(bin.green), channel(bin.blue)),
                    share: Double(bin.count) / Double(visible)
                )
            }
    }

    /// The most prominent colours in the cut-out, as hex strings.
    ///
    /// The share is measured by `colourShares`; this drops it for callers that
    /// only list the values.
    static func dominantSwatches(in image: UIImage, limit: Int = 3) -> [String] {
        colourShares(in: image, limit: limit).map(\.hex)
    }

    private struct Bin {
        var red = 0.0, green = 0.0, blue = 0.0, count = 0
    }

    private struct Pixel {
        var red: Double, green: Double, blue: Double, alpha: Double
    }

    private static func renderSwatch(_ image: CIImage, side: Int) -> [Pixel]? {
        let scale = CGFloat(side) / max(image.extent.width, image.extent.height)
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))

        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        context.render(
            scaled,
            toBitmap: &bytes,
            rowBytes: side * 4,
            bounds: CGRect(x: 0, y: 0, width: side, height: side),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )

        return stride(from: 0, to: bytes.count, by: 4).map { i in
            Pixel(
                red: Double(bytes[i]) / 255,
                green: Double(bytes[i + 1]) / 255,
                blue: Double(bytes[i + 2]) / 255,
                alpha: Double(bytes[i + 3]) / 255
            )
        }
    }
}

private extension UIImage.Orientation {
    var cgOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
