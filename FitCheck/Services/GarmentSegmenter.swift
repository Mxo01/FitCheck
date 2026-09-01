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
/// mask, then samples the cut-out for its dominant colours.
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

    /// Names the two most prominent colours in the cut-out, e.g. "Indigo,
    /// Stone". Used to prefill the review screen's colour palette.
    static func dominantColours(in image: UIImage, limit: Int = 2) -> String {
        guard let cgImage = image.cgImage else { return "" }
        let ciImage = CIImage(cgImage: cgImage)

        // Downsample hard: we only need broad colour mass, not detail.
        let side = 32
        guard let buffer = renderSwatch(ciImage, side: side) else { return "" }

        var counts: [String: Int] = [:]
        for pixel in buffer where pixel.alpha > 0.5 {
            counts[ColourNamer.name(for: pixel), default: 0] += 1
        }

        return counts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map(\.key)
            .joined(separator: ", ")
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

    /// Maps an RGB sample onto the vocabulary the prototype uses for
    /// palettes ("Indigo", "Sand", "Charcoal", …).
    private enum ColourNamer {
        private static let palette: [(name: String, rgb: (Double, Double, Double))] = [
            ("White", (0.95, 0.95, 0.95)), ("Ecru", (0.90, 0.87, 0.79)),
            ("Sand", (0.83, 0.74, 0.60)), ("Khaki", (0.70, 0.64, 0.45)),
            ("Camel", (0.76, 0.60, 0.38)), ("Tan", (0.63, 0.46, 0.28)),
            ("Rust", (0.62, 0.32, 0.16)), ("Oxblood", (0.40, 0.13, 0.16)),
            ("Red", (0.80, 0.20, 0.18)), ("Pink", (0.92, 0.62, 0.72)),
            ("Olive", (0.44, 0.46, 0.26)), ("Green", (0.24, 0.52, 0.32)),
            ("Sky", (0.60, 0.78, 0.90)), ("Indigo", (0.22, 0.28, 0.48)),
            ("Navy", (0.12, 0.17, 0.32)), ("Ash", (0.60, 0.60, 0.62)),
            ("Stone", (0.72, 0.71, 0.68)), ("Charcoal", (0.24, 0.24, 0.26)),
            ("Black", (0.08, 0.08, 0.09)),
        ]

        static func name(for pixel: Pixel) -> String {
            palette.min { lhs, rhs in
                distance(pixel, lhs.rgb) < distance(pixel, rhs.rgb)
            }?.name ?? "Neutral"
        }

        private static func distance(_ pixel: Pixel, _ rgb: (Double, Double, Double)) -> Double {
            let dr = pixel.red - rgb.0
            let dg = pixel.green - rgb.1
            let db = pixel.blue - rgb.2
            return dr * dr + dg * dg + db * db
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
