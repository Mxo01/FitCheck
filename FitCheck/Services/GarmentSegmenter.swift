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

/// Lifts a garment off its background using Vision's foreground instance
/// mask, then samples the cut-out for its dominant colours as raw values.
///
/// Everything here runs on-device; the photo is never uploaded.
struct GarmentSegmenter {
    private static let context = CIContext()

    /// Returns the garment isolated on transparency.
    static func segment(_ image: UIImage) async throws -> UIImage {
        guard let cgImage = image.cgImage else { throw SegmentationError.invalidImage }

        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(
            cgImage: cgImage,
            orientation: image.imageOrientation.cgOrientation
        )

        do {
            try handler.perform([request])
        } catch {
            throw SegmentationError.processingFailed(error.localizedDescription)
        }

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty else {
            throw SegmentationError.subjectNotFound
        }

        let masked = try observation.generateMaskedImage(
            ofInstances: observation.allInstances,
            from: handler,
            croppedToInstancesExtent: true
        )

        let ciImage = CIImage(cvPixelBuffer: masked)
        guard let output = context.createCGImage(ciImage, from: ciImage.extent) else {
            throw SegmentationError.processingFailed("Couldn't render the cut-out.")
        }

        return UIImage(cgImage: output)
    }

    /// The most prominent colours in the cut-out, as hex strings.
    ///
    /// This measures the image and stops there: turning `#3A4A78` into
    /// "Indigo" is a judgement, and judgements belong to the model. An earlier
    /// version matched each pixel against a fixed list of nineteen colour
    /// names here, which meant the app decided what a colour was called before
    /// anything had looked at the garment.
    static func dominantSwatches(in image: UIImage, limit: Int = 3) -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let ciImage = CIImage(cgImage: cgImage)

        // Downsample hard: we only need broad colour mass, not detail.
        let side = 32
        guard let buffer = renderSwatch(ciImage, side: side) else { return [] }

        // Bucket into a coarse 6×6×6 cube so near-identical pixels group, then
        // report each bucket's true average rather than the bucket's centre.
        struct Bin { var red = 0.0, green = 0.0, blue = 0.0, count = 0 }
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

        return bins
            .values
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .map { bin in
                let channel = { (total: Double) in
                    Int((total / Double(bin.count) * 255).rounded())
                }
                return String(format: "#%02X%02X%02X",
                              channel(bin.red), channel(bin.green), channel(bin.blue))
            }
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
