import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation

/// The soft alpha matte behind a cut-out: which pixels of the photo the
/// garment keeps, how the edge is smoothed, and how the original pixels are
/// drawn through it.
///
/// Nothing here touches Vision or SwiftData. A matte arrives as bytes — one
/// alpha value per pixel — and leaves as bytes, so the refinement can be
/// checked on a synthetic mask instead of on a photograph. Vision's own part
/// is `GarmentSegmenter`'s: it asks for the per-instance masks and then hands
/// them over one at a time.
enum CutoutMatte {
    /// One alpha value per pixel, row-major from the top-left corner, plus the
    /// corner it occupies in the image it was cut from.
    struct Matte: Equatable {
        var width: Int
        var height: Int
        var alpha: [UInt8]
        /// The matte's bottom-left corner in Core Image's coordinate space
        /// (origin bottom-left, y up), which is the space the composite runs
        /// in. A full-frame matte starts at zero.
        var origin: CGPoint

        /// Whether `alpha` describes exactly `width` × `height` pixels. Every
        /// entry point checks it, because a buffer that disagrees with its
        /// size renders as garbage rather than failing.
        var isWellFormed: Bool {
            width > 0 && height > 0 && alpha.count == width * height
        }

        var rect: CGRect {
            CGRect(origin: origin, size: CGSize(width: width, height: height))
        }
    }

    /// How far the mask is pulled in from its outline, as a share of its
    /// longer side: the same visible distance on a 400 pt cut-out and a
    /// 4,000 px photo, instead of a radius that vanishes on one and blurs the
    /// whole garment on the other.
    static let erosionFraction = 0.004

    /// How far the eroded edge is then blurred. Deliberately half the erosion:
    /// the blur's partial-alpha band has to land inside the garment Vision
    /// outlined, otherwise the band is made of background pixels and the edge
    /// wears it as a halo.
    static let featherFraction = 0.002

    /// No refinement below this radius, so a mask only a few pixels wide still
    /// has its edge moved and softened.
    static let minimumRadius = 1.0

    /// The air left around the garment, as a share of its longer side.
    static let marginFraction = 0.03

    private static let context = CIContext()

    private static let colourSpace = CGColorSpaceCreateDeviceRGB()

    // MARK: - Reading a mask

    /// Wraps a full-frame alpha buffer of the kind Vision returns.
    static func matte(alpha: [UInt8], width: Int, height: Int) -> Matte? {
        let matte = Matte(width: width, height: height, alpha: alpha, origin: .zero)
        return matte.isWellFormed ? matte : nil
    }

    /// The alpha channel of a mask pulled out of its pixel buffer.
    ///
    /// The format is a property of the buffer, not of the request: Vision
    /// hands back a single-component 32-bit float mask today, and reading that
    /// as one byte per pixel turns 1.0 into its low byte — zero — so the matte
    /// empties without anything failing. The format decides how the pixels are
    /// read instead, and one this doesn't know is refused rather than guessed
    /// at. Rows are read at the buffer's own stride, because a row is padded
    /// to whatever Core Video chose, not to the image's width.
    static func matte(from buffer: CVPixelBuffer) -> Matte? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)

        guard let source = AlphaSource(pixelFormat: CVPixelBufferGetPixelFormatType(buffer)),
              width > 0, height > 0, rowBytes >= width * source.components,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        var alpha = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            source.read(
                base.advanced(by: row * rowBytes),
                count: width,
                into: &alpha,
                at: row * width
            )
        }

        return matte(alpha: alpha, width: width, height: height)
    }

    /// Where in a pixel the alpha value sits, for each mask format the app
    /// accepts.
    private enum AlphaSource {
        /// One component, one byte: the value is the alpha.
        case grey
        /// One component, a 32-bit float in 0...1.
        case intensity
        /// An interleaved 32-bit pixel whose alpha is one of its bytes.
        case channel(byte: Int)

        init?(pixelFormat: OSType) {
            switch pixelFormat {
            case kCVPixelFormatType_OneComponent8: self = .grey
            case kCVPixelFormatType_OneComponent32Float: self = .intensity
            case kCVPixelFormatType_32BGRA: self = .channel(byte: 3)
            case kCVPixelFormatType_32ARGB: self = .channel(byte: 0)
            default: return nil
            }
        }

        /// How many bytes one pixel occupies in the buffer, which is what the
        /// row stride has to hold.
        var components: Int {
            switch self {
            case .grey: 1
            case .intensity, .channel: 4
            }
        }

        /// Writes the alpha of `count` pixels from the row starting at `start`
        /// into `alpha`, beginning at `offset`. The float sample is read
        /// unaligned, so a stride that doesn't land on the pixel's own
        /// alignment still reads correctly.
        func read(
            _ start: UnsafeRawPointer,
            count: Int,
            into alpha: inout [UInt8],
            at offset: Int
        ) {
            switch self {
            case .grey:
                for column in 0..<count {
                    alpha[offset + column] = start.load(
                        fromByteOffset: column,
                        as: UInt8.self
                    )
                }
            case .intensity:
                for column in 0..<count {
                    let sample = start.loadUnaligned(
                        fromByteOffset: column * 4,
                        as: Float.self
                    )
                    // A NaN or infinite sample is a corrupt buffer, not a pixel:
                    // it reads as transparent instead of trapping the cast.
                    let value = sample.isFinite ? min(max(sample, 0), 1) : 0
                    alpha[offset + column] = UInt8((value * 255).rounded())
                }
            case .channel(let byte):
                for column in 0..<count {
                    alpha[offset + column] = start.load(
                        fromByteOffset: column * 4 + byte,
                        as: UInt8.self
                    )
                }
            }
        }
    }

    /// How much of the frame the matte keeps. Vision reports one instance per
    /// subject; this is the number that decides which one is the garment, and
    /// a matte with a hole punched in it is measured by what it keeps.
    static func area(of matte: Matte) -> Int {
        matte.alpha.reduce(into: 0) { count, value in
            if value > 0 { count += 1 }
        }
    }

    /// The index of the largest instance, in the order Vision returned them.
    /// A tie goes to the first, so the same photo always yields the same
    /// garment. Nil when every instance is empty.
    static func largestIndex(among mattes: [Matte]) -> Int? {
        var largest: (index: Int, area: Int)?
        for (index, matte) in mattes.enumerated() {
            let area = area(of: matte)
            guard area > 0 else { continue }
            if area > (largest?.area ?? 0) {
                largest = (index, area)
            }
        }
        return largest?.index
    }

    // MARK: - Refining

    /// Pulls the matte in off its outline and then feathers what is left, so
    /// the cut-out's edge fades out from inside the garment rather than
    /// carrying a rim of the surface it lay on.
    static func refined(_ matte: Matte) -> Matte? {
        guard matte.isWellFormed, let source = bitmap(for: matte) else { return nil }

        let side = Double(max(matte.width, matte.height))
        // The mask's frame is extended rather than left ragged, so the blur
        // fades towards the photo's edge instead of eating it.
        let clamped = source.clampedToExtent()

        let erosion = CIFilter.morphologyMinimum()
        erosion.inputImage = clamped
        erosion.radius = Float(max(minimumRadius, side * erosionFraction))
        guard let eroded = erosion.outputImage else { return nil }

        let feather = CIFilter.gaussianBlur()
        feather.inputImage = eroded
        feather.radius = Float(max(minimumRadius, side * featherFraction))
        guard let blurred = feather.outputImage else { return nil }

        return read(blurred, width: matte.width, height: matte.height, origin: matte.origin)
    }

    /// Crops the matte to the garment and pads it with transparent pixels, so
    /// every cut-out carries the same small air around it instead of touching
    /// its own edge wherever Vision's mask happened to stop.
    ///
    /// `margin` is in pixels; nil asks for the share `marginFraction` gives.
    static func fittedToContent(_ matte: Matte, margin: Int? = nil) -> Matte {
        guard matte.isWellFormed,
              let content = contentBounds(of: matte) else { return matte }

        let air = margin ?? self.margin(for: matte)
        let minX = max(0, content.minX - air)
        let minY = max(0, content.minY - air)
        let maxX = min(matte.width, content.maxX + air)
        let maxY = min(matte.height, content.maxY + air)

        let width = maxX - minX
        let height = maxY - minY
        guard width > 0, height > 0 else { return matte }

        var alpha = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            let from = (minY + row) * matte.width + minX
            let to = row * width
            alpha.replaceSubrange(to..<(to + width), with: matte.alpha[from..<(from + width)])
        }

        return Matte(
            width: width,
            height: height,
            alpha: alpha,
            // Rows arrive top first; Core Image measures from the bottom.
            origin: CGPoint(x: minX, y: matte.height - maxY)
        )
    }

    /// The tightest box holding every pixel the matte keeps, in rows and
    /// columns with the maximums exclusive. Nil when it keeps nothing.
    static func contentBounds(
        of matte: Matte
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        guard matte.isWellFormed else { return nil }

        var minX = matte.width
        var minY = matte.height
        var maxX = 0
        var maxY = 0

        for row in 0..<matte.height {
            for column in 0..<matte.width where matte.alpha[row * matte.width + column] > 0 {
                if column < minX { minX = column }
                if column >= maxX { maxX = column + 1 }
                if row < minY { minY = row }
                if row >= maxY { maxY = row + 1 }
            }
        }

        guard maxX > minX, maxY > minY else { return nil }
        return (minX, minY, maxX, maxY)
    }

    /// The air the framed cut-out leaves around the garment: a share of its
    /// longer side, never less than one pixel so the margin cannot vanish.
    static func margin(for matte: Matte) -> Int {
        guard let content = contentBounds(of: matte) else { return 0 }
        let side = max(content.maxX - content.minX, content.maxY - content.minY)
        return max(1, Int((Double(side) * marginFraction).rounded()))
    }

    // MARK: - Compositing

    /// Draws the original pixels through the matte. A pixel the matte keeps
    /// whole comes out opaque and untouched; the eroded-and-feathered band
    /// fades out, and nothing outside the matte survives at all.
    static func composite(_ image: CIImage, through matte: Matte) -> CIImage? {
        guard matte.isWellFormed,
              let mask = maskImage(for: matte),
              image.extent.contains(matte.rect) else { return nil }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = image.cropped(to: matte.rect)
        blend.backgroundImage = CIImage(color: .clear).cropped(to: matte.rect)
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: matte.rect)
    }

    // MARK: - Bytes and pixels

    /// An opaque grey image whose channels all carry the matte, which is what
    /// Core Image's morphology and blur filters read.
    private static func bitmap(for matte: Matte) -> CIImage? {
        guard matte.isWellFormed else { return nil }

        var bytes = [UInt8](repeating: 255, count: matte.width * matte.height * 4)
        for index in 0..<matte.alpha.count {
            let value = matte.alpha[index]
            let pixel = index * 4
            bytes[pixel] = value
            bytes[pixel + 1] = value
            bytes[pixel + 2] = value
        }

        return CIImage(
            bitmapData: Data(bytes),
            bytesPerRow: matte.width * 4,
            size: CGSize(width: matte.width, height: matte.height),
            format: .RGBA8,
            colorSpace: colourSpace
        )
    }

    /// The matte as an alpha mask positioned where the composite expects it.
    private static func maskImage(for matte: Matte) -> CIImage? {
        guard let grey = bitmap(for: matte) else { return nil }

        let maskToAlpha = CIFilter.maskToAlpha()
        maskToAlpha.inputImage = grey
        guard let mask = maskToAlpha.outputImage else { return nil }

        return mask.transformed(
            by: CGAffineTransform(translationX: matte.origin.x, y: matte.origin.y)
        )
    }

    /// Reads the grey channel of a rendered image back into a matte.
    private static func read(
        _ image: CIImage,
        width: Int,
        height: Int,
        origin: CGPoint
    ) -> Matte? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        context.render(
            image,
            toBitmap: &bytes,
            rowBytes: width * 4,
            bounds: CGRect(x: 0, y: 0, width: width, height: height),
            format: .RGBA8,
            colorSpace: colourSpace
        )

        var alpha = [UInt8](repeating: 0, count: width * height)
        for index in 0..<alpha.count {
            alpha[index] = bytes[index * 4]
        }

        return Matte(width: width, height: height, alpha: alpha, origin: origin)
    }
}
