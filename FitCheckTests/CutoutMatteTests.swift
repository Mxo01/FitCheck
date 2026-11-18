import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Testing
@testable import FitCheck

// MARK: - Synthetic masks

/// The alpha values a synthetic mask is built from, plus the soft value an
/// eroded edge would carry, so the area rule can be read without a photo.
enum Alpha {
    static let clear: UInt8 = 0
    static let soft: UInt8 = 1
    static let opaque: UInt8 = 255
}

/// A block of a mask kept opaque, in rows and columns that exclude their own
/// maximum — the convention `contentBounds` speaks in.
struct MaskBlock: Sendable {
    let columns: Range<Int>
    let rows: Range<Int>

    /// The block quartered inside a square frame: the shape the refinement
    /// fixtures keep opaque.
    static func quartered(inSide side: Int) -> MaskBlock {
        let inset = side / 4
        return MaskBlock(columns: inset..<(side - inset), rows: inset..<(side - inset))
    }

    func covers(row: Int, column: Int) -> Bool {
        rows.contains(row) && columns.contains(column)
    }
}

/// The box a mask is expected to be framed by, in the same rows-and-columns
/// convention `contentBounds` returns.
struct MaskBounds: Sendable, Equatable, CustomStringConvertible {
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int

    init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// The same box as `contentBounds` returns it, named for a failure message.
    init(_ bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)) {
        self.init(
            minX: bounds.minX, minY: bounds.minY, maxX: bounds.maxX, maxY: bounds.maxY
        )
    }

    var description: String {
        "(\(minX), \(minY))–(\(maxX), \(maxY))"
    }
}

/// Builds a mask of the given size, opaque inside `blocks` and transparent
/// everywhere else. Rows run from the top, as Vision hands its buffer over.
private func makeMatte(
    width: Int,
    height: Int,
    keeping blocks: [MaskBlock] = [],
    origin: CGPoint = .zero
) -> CutoutMatte.Matte {
    var alpha = [UInt8](repeating: Alpha.clear, count: width * height)
    for block in blocks {
        for row in block.rows where (0..<height).contains(row) {
            for column in block.columns where (0..<width).contains(column) {
                alpha[row * width + column] = Alpha.opaque
            }
        }
    }
    return CutoutMatte.Matte(width: width, height: height, alpha: alpha, origin: origin)
}

/// Row-major index into a mask's alpha buffer.
private func index(row: Int, column: Int, width: Int) -> Int {
    row * width + column
}

// MARK: - Reading a rendered image

/// The pixels of a composited image, row-major from its top-left corner.
private struct Raster {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    func pixel(row: Int, column: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let base = (row * width + column) * 4
        return (bytes[base], bytes[base + 1], bytes[base + 2], bytes[base + 3])
    }

    var alphas: [UInt8] {
        stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }
}

/// A solid colour filling `rect`, the synthetic photo every composite test
/// draws through a mask.
private func solid(_ colour: CIColor, covering rect: CGRect) -> CIImage {
    CIImage(color: colour).cropped(to: rect)
}

/// Renders `image` inside `rect` so a test can read the pixels back.
private func render(_ image: CIImage, in rect: CGRect) -> Raster {
    let width = Int(rect.width)
    let height = Int(rect.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    CIContext().render(
        image,
        toBitmap: &bytes,
        rowBytes: width * 4,
        bounds: rect,
        format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    return Raster(width: width, height: height, bytes: bytes)
}

// MARK: - Synthetic pixel buffers

/// One of the pixel formats a mask arrives in, and how many bytes one pixel of
/// it occupies.
enum MaskFormat: Sendable {
    /// One component of a single byte: the value is the alpha.
    case grey
    /// One component of a 32-bit float, in 0...1.
    case intensity
    /// Interleaved 32-bit BGRA, with the alpha in the fourth byte.
    case bgra
    /// Interleaved 32-bit ARGB, with the alpha in the first byte.
    case argb

    var pixelFormat: OSType {
        switch self {
        case .grey: kCVPixelFormatType_OneComponent8
        case .intensity: kCVPixelFormatType_OneComponent32Float
        case .bgra: kCVPixelFormatType_32BGRA
        case .argb: kCVPixelFormatType_32ARGB
        }
    }

    /// What a row has to hold, per column.
    var components: Int {
        switch self {
        case .grey: 1
        case .intensity, .bgra, .argb: 4
        }
    }
}

/// One pixel as a buffer carries it, and the alpha the matte must read out of
/// it. The name says which sample the expectation belongs to, so a failure
/// names the value rather than a column.
struct MaskPixel: Sendable, CustomStringConvertible {
    let name: String
    let bytes: [UInt8]
    let alpha: UInt8

    var description: String { name }

    /// The byte a channel the matte has to ignore carries, distinct from every
    /// alpha in the tables so a wrong byte reads as a wrong value.
    private static let filler: UInt8 = 0x11

    /// A single-component 8-bit mask, whose value is its alpha.
    static func grey(_ value: UInt8, named name: String) -> MaskPixel {
        MaskPixel(name: name, bytes: [value], alpha: value)
    }

    /// A 32-bit float sample and the alpha it must become: 0...1 spans the
    /// matte, a sample outside it is clamped, and one that is not a number is
    /// read as clear rather than trapping the cast.
    static func intensity(_ sample: Float, alpha: UInt8, named name: String) -> MaskPixel {
        MaskPixel(
            name: name,
            bytes: withUnsafeBytes(of: sample.bitPattern) { Array($0) },
            alpha: alpha
        )
    }

    /// An interleaved pixel whose alpha is one of its bytes.
    static func channel(_ alpha: UInt8, at byte: Int, named name: String) -> MaskPixel {
        var bytes = [UInt8](repeating: filler, count: 4)
        bytes[byte] = alpha
        return MaskPixel(name: name, bytes: bytes, alpha: alpha)
    }
}

/// One mask format and the rows a synthetic buffer of it carries, with the
/// alpha each pixel must produce.
struct MaskBufferFixture: Sendable, CustomStringConvertible {
    let name: String
    let format: MaskFormat
    let rows: [[MaskPixel]]

    init(name: String, format: MaskFormat, rows: [[MaskPixel]]) {
        self.name = name
        self.format = format
        self.rows = rows
    }

    /// A buffer `columns` wide with one named sample per row, repeated across
    /// the row: what a padded stride has to keep apart.
    init(name: String, format: MaskFormat, columns: Int, samples: [MaskPixel]) {
        self.init(
            name: name,
            format: format,
            rows: samples.map { [MaskPixel](repeating: $0, count: columns) }
        )
    }

    var description: String { name }

    var width: Int { rows.first?.count ?? 0 }
    var height: Int { rows.count }
}

/// The byte a synthetic buffer's padding is filled with: one no fixture
/// expects to read, so a reader striding by the width instead of by
/// `bytesPerRow` lands on it and is caught.
private enum StridePadding {
    static let byte: UInt8 = 0
    static let alignment = 64
}

/// Why a synthetic buffer could not be built: a fixture that disagrees with
/// itself, or Core Video refusing the format.
private enum BufferBuildError: Error {
    case raggedRows
    case baseAddressUnavailable
    case creationFailed(CVReturn)
}

/// A buffer of any format, with its pixels as Core Video painted them — all
/// the tests that never read a sample need.
private func makeEmptyPixelBuffer(
    format: OSType,
    width: Int,
    height: Int,
    alignment: Int? = nil
) throws -> CVPixelBuffer {
    var attributes: [CFString: Any] = [:]
    if let alignment {
        attributes[kCVPixelBufferBytesPerRowAlignmentKey] = alignment
    }

    var buffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
        kCFAllocatorDefault,
        width,
        height,
        format,
        attributes as CFDictionary,
        &buffer
    )
    guard status == kCVReturnSuccess, let buffer else {
        throw BufferBuildError.creationFailed(status)
    }
    return buffer
}

/// A buffer of `format` with `rows` written into it, one row at a time through
/// the locked base address, and every byte of each row's padding set to
/// `padding`.
private func makePixelBuffer(
    format: MaskFormat,
    rows: [[MaskPixel]],
    padding: UInt8 = 0,
    alignment: Int? = nil
) throws -> CVPixelBuffer {
    guard let first = rows.first,
          rows.allSatisfy({ row in
              row.count == first.count
                  && row.allSatisfy { $0.bytes.count == format.components }
          }) else { throw BufferBuildError.raggedRows }

    let buffer = try makeEmptyPixelBuffer(
        format: format.pixelFormat,
        width: first.count,
        height: rows.count,
        alignment: alignment
    )

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
        throw BufferBuildError.baseAddressUnavailable
    }

    let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    for (index, row) in rows.enumerated() {
        let start = base.assumingMemoryBound(to: UInt8.self)
            .advanced(by: index * rowBytes)
        start.update(repeating: padding, count: rowBytes)

        var offset = 0
        for pixel in row {
            for byte in pixel.bytes {
                start[offset] = byte
                offset += 1
            }
        }
    }

    return buffer
}

// MARK: - Fixtures

/// One buffer and the size it claims, so acceptance is read as agreement
/// rather than as arithmetic repeated in the test.
struct WrapFixture: Sendable, CustomStringConvertible {
    let name: String
    let width: Int
    let height: Int
    let count: Int
    let isWellFormed: Bool

    var description: String { name }

    var alpha: [UInt8] { [UInt8](repeating: Alpha.opaque, count: count) }
}

/// One alpha buffer and the area it is expected to keep.
struct AreaFixture: Sendable, CustomStringConvertible {
    let name: String
    let width: Int
    let height: Int
    let alpha: [UInt8]
    let area: Int

    var description: String { name }
}

/// One list of instances in the order Vision returned them, and the index the
/// garment should be taken from.
struct LargestFixture: Sendable, CustomStringConvertible {
    let name: String
    let mattes: [CutoutMatte.Matte]
    let largest: Int?

    var description: String { name }
}

/// One mask and the box it should be framed by, or none when it keeps nothing.
struct BoundsFixture: Sendable, CustomStringConvertible {
    let name: String
    let matte: CutoutMatte.Matte
    let bounds: MaskBounds?

    var description: String { name }
}

/// One mask and the air its framed cut-out should leave around it.
struct MarginFixture: Sendable, CustomStringConvertible {
    let name: String
    let matte: CutoutMatte.Matte
    let margin: Int

    var description: String { name }
}

/// A square frame refined end to end: named by its side, because the side is
/// what decides whether the erode and feather radii come from the minimum or
/// from their share of the mask.
struct RefineFixture: Sendable, CustomStringConvertible {
    let side: Int

    var description: String { "a \(side) px mask" }

    var matte: CutoutMatte.Matte {
        makeMatte(width: side, height: side, keeping: [.quartered(inSide: side)])
    }
}

/// One mask as it arrives at `fittedToContent`, the margin asked for, and the
/// frame the crop should produce — with where the garment lands inside it.
struct FitFixture: Sendable, CustomStringConvertible {
    let name: String
    let matte: CutoutMatte.Matte
    let margin: Int?
    let width: Int
    let height: Int
    let origin: CGPoint
    let content: MaskBlock
    let keptPixels: Int

    var description: String { name }
}

/// The frame the compositing fixtures cut from, and the corner of it the mask
/// keeps opaque.
private enum CompositeFrame {
    static let side = 16
    static let origin = CGPoint(x: 12, y: 20)
    static let rect = CGRect(
        origin: origin, size: CGSize(width: CGFloat(side), height: CGFloat(side))
    )
    static let opaqueCorner = MaskBlock(columns: 0..<8, rows: 0..<8)
    static let bleed: CGFloat = 4
    /// Colour is preserved, not re-derived, so the kept pixel has to read as
    /// the red it was composited from rather than merely as non-zero.
    static let colourFloor: UInt8 = 240
    static let colourCeiling: UInt8 = 15
}

// MARK: - The suite

/// What the cut-out matte promises before a photo is involved: one buffer in,
/// one buffer out, with the garment's instance chosen by the area it keeps and
/// its edge moved inward, softened and framed before the original pixels are
/// drawn through it.
@Suite("Cutout matte")
struct CutoutMatteTests {

    // MARK: - Reading a mask

    private static let wrapFixtures: [WrapFixture] = [
        WrapFixture(
            name: "A buffer of one value per pixel is accepted",
            width: 4, height: 4, count: 16, isWellFormed: true
        ),
        WrapFixture(
            name: "A single-pixel mask is accepted",
            width: 1, height: 1, count: 1, isWellFormed: true
        ),
        WrapFixture(
            name: "A zero-width mask is refused",
            width: 0, height: 4, count: 0, isWellFormed: false
        ),
        WrapFixture(
            name: "A zero-height mask is refused",
            width: 4, height: 0, count: 0, isWellFormed: false
        ),
        WrapFixture(
            name: "A buffer one pixel short is refused",
            width: 4, height: 4, count: 15, isWellFormed: false
        ),
        WrapFixture(
            name: "A buffer one pixel long is refused",
            width: 4, height: 4, count: 17, isWellFormed: false
        ),
    ]

    @Test("A matte is accepted only when its buffer matches its size",
          arguments: wrapFixtures)
    func wrappingAgreesWithSize(fixture: WrapFixture) {
        let testSubject = CutoutMatte.self

        let wrapped = testSubject.matte(
            alpha: fixture.alpha, width: fixture.width, height: fixture.height
        )

        if fixture.isWellFormed {
            #expect(
                wrapped
                    == CutoutMatte.Matte(
                        width: fixture.width,
                        height: fixture.height,
                        alpha: fixture.alpha,
                        origin: .zero
                    ),
                "\(fixture)"
            )
        } else {
            #expect(wrapped == nil, "\(fixture)")
        }
    }

    /// A full-frame matte starts at zero, and its origin is what places it in
    /// Core Image's bottom-left space.
    @Test("A matte reports the frame it covers, offset by its origin")
    func rectFollowsOrigin() {
        let matte = makeMatte(
            width: CompositeFrame.side,
            height: CompositeFrame.side,
            origin: CompositeFrame.origin
        )

        #expect(matte.isWellFormed)
        #expect(matte.rect == CompositeFrame.rect)
    }

    private static let areaFixtures: [AreaFixture] = [
        AreaFixture(
            name: "An empty mask keeps nothing",
            width: 2, height: 2,
            alpha: [Alpha.clear, Alpha.clear, Alpha.clear, Alpha.clear],
            area: 0
        ),
        AreaFixture(
            name: "One opaque pixel keeps one",
            width: 2, height: 2,
            alpha: [Alpha.clear, Alpha.opaque, Alpha.clear, Alpha.clear],
            area: 1
        ),
        AreaFixture(
            name: "A partly transparent pixel is still kept",
            width: 2, height: 2,
            alpha: [Alpha.opaque, Alpha.soft, Alpha.clear, Alpha.clear],
            area: 2
        ),
        AreaFixture(
            name: "A hole is not counted",
            width: 3, height: 3,
            alpha: [
                Alpha.opaque, Alpha.opaque, Alpha.opaque,
                Alpha.opaque, Alpha.clear, Alpha.opaque,
                Alpha.opaque, Alpha.opaque, Alpha.opaque,
            ],
            area: 8
        ),
    ]

    @Test("A matte is measured by the pixels it keeps, not by their strength",
          arguments: areaFixtures)
    func areaCountsKeptPixels(fixture: AreaFixture) {
        let testSubject = CutoutMatte.self
        let matte = CutoutMatte.Matte(
            width: fixture.width,
            height: fixture.height,
            alpha: fixture.alpha,
            origin: .zero
        )

        #expect(testSubject.area(of: matte) == fixture.area, "\(fixture)")
    }

    /// One pixel, two pixels and four pixels kept, so the comparison has a
    /// strict winner, and two single-pixel instances so a tie has one too.
    private enum Instance {
        static let empty = makeMatte(width: 2, height: 2)
        static let single = makeMatte(
            width: 2, height: 2, keeping: [MaskBlock(columns: 0..<1, rows: 0..<1)]
        )
        static let mirroredSingle = makeMatte(
            width: 2, height: 2, keeping: [MaskBlock(columns: 1..<2, rows: 1..<2)]
        )
        static let pair = makeMatte(
            width: 2, height: 2, keeping: [MaskBlock(columns: 0..<2, rows: 0..<1)]
        )
        static let full = makeMatte(
            width: 2, height: 2, keeping: [MaskBlock(columns: 0..<2, rows: 0..<2)]
        )
    }

    private static let largestFixtures: [LargestFixture] = [
        LargestFixture(
            name: "No instances at all leaves no garment",
            mattes: [],
            largest: nil
        ),
        LargestFixture(
            name: "Instances that keep nothing leave no garment",
            mattes: [Instance.empty, Instance.empty],
            largest: nil
        ),
        LargestFixture(
            name: "A single instance is the garment",
            mattes: [Instance.pair],
            largest: 0
        ),
        LargestFixture(
            name: "The biggest instance wins wherever it sits",
            mattes: [Instance.single, Instance.full, Instance.pair],
            largest: 1
        ),
        LargestFixture(
            name: "A tie goes to the first instance",
            mattes: [Instance.single, Instance.mirroredSingle],
            largest: 0
        ),
        LargestFixture(
            name: "An empty instance does not displace a real one",
            mattes: [Instance.empty, Instance.single],
            largest: 1
        ),
    ]

    @Test("The garment is the largest instance, and a tie keeps the first",
          arguments: largestFixtures)
    func largestIndexPicksTheGarment(fixture: LargestFixture) {
        let testSubject = CutoutMatte.self

        let largest = testSubject.largestIndex(among: fixture.mattes)

        #expect(largest == fixture.largest, "\(fixture)")
    }

    // MARK: - Reading a pixel buffer

    private static let bufferFixtures: [MaskBufferFixture] = [
        MaskBufferFixture(
            name: "An 8-bit mask's bytes are its alpha",
            format: .grey,
            rows: [
                [
                    .grey(255, named: "opaque"),
                    .grey(0, named: "clear"),
                    .grey(128, named: "half"),
                ],
                [
                    .grey(1, named: "barely there"),
                    .grey(254, named: "nearly opaque"),
                    .grey(64, named: "a quarter"),
                ],
            ]
        ),
        MaskBufferFixture(
            name: "A float mask's samples span the matte and clamp beyond it",
            format: .intensity,
            rows: [
                [
                    .intensity(1, alpha: Alpha.opaque, named: "1.0 is opaque"),
                    .intensity(0.5, alpha: 128, named: "0.5 is halfway"),
                    .intensity(0.25, alpha: 64, named: "0.25 is a quarter"),
                    .intensity(0, alpha: Alpha.clear, named: "0.0 is clear"),
                ],
                [
                    .intensity(1.5, alpha: Alpha.opaque, named: "1.5 clamps to opaque"),
                    .intensity(-0.5, alpha: Alpha.clear, named: "-0.5 clamps to clear"),
                    .intensity(.nan, alpha: Alpha.clear, named: "NaN is clear"),
                    .intensity(.infinity, alpha: Alpha.clear, named: "+infinity is clear"),
                ],
                [
                    .intensity(-.infinity, alpha: Alpha.clear, named: "-infinity is clear"),
                    .intensity(1, alpha: Alpha.opaque, named: "1.0 is opaque"),
                    .intensity(0.75, alpha: 191, named: "0.75 is three quarters"),
                    .intensity(0.2, alpha: 51, named: "0.2 is a fifth"),
                ],
            ]
        ),
        MaskBufferFixture(
            name: "A BGRA mask's alpha is its fourth byte",
            format: .bgra,
            rows: [
                [
                    .channel(255, at: 3, named: "opaque"),
                    .channel(0, at: 3, named: "clear"),
                    .channel(128, at: 3, named: "half"),
                ],
                [
                    .channel(64, at: 3, named: "a quarter"),
                    .channel(1, at: 3, named: "barely there"),
                    .channel(200, at: 3, named: "mostly opaque"),
                ],
            ]
        ),
        MaskBufferFixture(
            name: "An ARGB mask's alpha is its first byte",
            format: .argb,
            rows: [
                [
                    .channel(255, at: 0, named: "opaque"),
                    .channel(0, at: 0, named: "clear"),
                    .channel(128, at: 0, named: "half"),
                ],
                [
                    .channel(64, at: 0, named: "a quarter"),
                    .channel(1, at: 0, named: "barely there"),
                    .channel(200, at: 0, named: "mostly opaque"),
                ],
            ]
        ),
    ]

    @Test("A mask's alpha lands in the matte for every format the app reads",
          arguments: bufferFixtures)
    func bufferAlphaLandsInTheMatte(fixture: MaskBufferFixture) throws {
        let testSubject = CutoutMatte.self
        let buffer = try makePixelBuffer(format: fixture.format, rows: fixture.rows)

        let matte = try #require(
            testSubject.matte(from: buffer),
            "\(fixture): a format the app reads was refused"
        )

        #expect(matte.width == fixture.width, "\(fixture): wrong width")
        #expect(matte.height == fixture.height, "\(fixture): wrong height")
        #expect(matte.origin == .zero, "\(fixture): a full-frame mask was moved")
        #expect(matte.isWellFormed, "\(fixture): the matte disagrees with its size")
        guard matte.width == fixture.width,
              matte.height == fixture.height,
              matte.isWellFormed else { return }

        for row in 0..<fixture.height {
            let read = Array(
                matte.alpha[(row * fixture.width)..<((row + 1) * fixture.width)]
            )
            #expect(read == fixture.rows[row].map(\.alpha), "\(fixture): row \(row)")
        }
    }

    private static let paddingFixtures: [MaskBufferFixture] = [
        MaskBufferFixture(
            name: "An 8-bit mask's padded rows are read whole",
            format: .grey,
            columns: 3,
            samples: [
                .grey(255, named: "an opaque row"),
                .grey(128, named: "a half row"),
                .grey(64, named: "a quarter row"),
            ]
        ),
        MaskBufferFixture(
            name: "A float mask's padded rows are read whole",
            format: .intensity,
            columns: 3,
            samples: [
                .intensity(1, alpha: Alpha.opaque, named: "an opaque row"),
                .intensity(0.5, alpha: 128, named: "a half row"),
                .intensity(0.25, alpha: 64, named: "a quarter row"),
            ]
        ),
        MaskBufferFixture(
            name: "A BGRA mask's padded rows are read whole",
            format: .bgra,
            columns: 3,
            samples: [
                .channel(255, at: 3, named: "an opaque row"),
                .channel(128, at: 3, named: "a half row"),
                .channel(64, at: 3, named: "a quarter row"),
            ]
        ),
        MaskBufferFixture(
            name: "An ARGB mask's padded rows are read whole",
            format: .argb,
            columns: 3,
            samples: [
                .channel(255, at: 0, named: "an opaque row"),
                .channel(128, at: 0, named: "a half row"),
                .channel(64, at: 0, named: "a quarter row"),
            ]
        ),
    ]

    @Test("A mask's rows are read at the buffer's own stride, padding and all",
          arguments: paddingFixtures)
    func paddedRowsFollowTheBufferStride(fixture: MaskBufferFixture) throws {
        let testSubject = CutoutMatte.self
        let buffer = try makePixelBuffer(
            format: fixture.format,
            rows: fixture.rows,
            padding: StridePadding.byte,
            alignment: StridePadding.alignment
        )

        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let needed = fixture.width * fixture.format.components
        // A platform that lays rows out tight leaves no padding to respect;
        // reading the pixels themselves is the values fixtures' business.
        guard rowBytes > needed else { return }

        let matte = try #require(
            testSubject.matte(from: buffer),
            "\(fixture): a padded buffer was refused"
        )

        #expect(matte.width == fixture.width, "\(fixture): wrong width")
        #expect(matte.height == fixture.height, "\(fixture): wrong height")
        guard matte.width == fixture.width, matte.height == fixture.height else { return }

        for row in 0..<fixture.height {
            let read = Array(
                matte.alpha[(row * fixture.width)..<((row + 1) * fixture.width)]
            )
            #expect(
                read == fixture.rows[row].map(\.alpha),
                "\(fixture): row \(row) read past its pixels"
            )
        }
    }

    /// The regression: Vision's mask is 32-bit float, and reading it one byte
    /// per pixel read the low byte of the sample's bit pattern instead — zero
    /// for a 1.0 sample — so a full garment came out empty. A 1.0 sample is
    /// opaque, not clear.
    @Test("A 1.0 float mask sample reads as opaque, not as the low byte of its float")
    func floatSampleReadsAsOpaque() throws {
        let testSubject = CutoutMatte.self
        let buffer = try makePixelBuffer(
            format: .intensity,
            rows: [[.intensity(1, alpha: Alpha.opaque, named: "the garment")]]
        )

        let matte = try #require(
            testSubject.matte(from: buffer),
            "a float mask was refused"
        )

        let alpha = matte.alpha.first ?? Alpha.clear
        #expect(
            alpha == Alpha.opaque,
            "a 1.0 sample read as \(alpha), not as \(Alpha.opaque)"
        )
        #expect(matte.alpha.count == 1, "a one-pixel mask became \(matte.alpha.count)")
    }

    @Test("A mask in a format the app cannot read is refused")
    func unsupportedFormatIsRefused() throws {
        let testSubject = CutoutMatte.self
        let buffer = try makeEmptyPixelBuffer(
            format: kCVPixelFormatType_24RGB,
            width: 3,
            height: 2
        )

        #expect(
            testSubject.matte(from: buffer) == nil,
            "a 24-bit RGB mask was read as though it carried an alpha channel"
        )
    }

    // MARK: - Refining

    private static let refineFixtures: [RefineFixture] = [
        RefineFixture(side: 64),
        RefineFixture(side: 300),
        RefineFixture(side: 600),
    ]

    /// The frame is kept, the core still fully opaque, and the outline the mask
    /// arrived with no longer reads as a hard edge — that band is what keeps a
    /// halo off the cut-out.
    @Test("Refining keeps the core opaque and softens the edge it erodes",
          arguments: refineFixtures)
    func refiningKeepsCoreSoftensEdge(fixture: RefineFixture) throws {
        let testSubject = CutoutMatte.self
        let source = fixture.matte

        let refined = try #require(testSubject.refined(source), "\(fixture)")

        #expect(refined.width == source.width, "\(fixture): the frame was resized")
        #expect(refined.height == source.height, "\(fixture): the frame was resized")
        #expect(refined.origin == source.origin, "\(fixture): the frame was moved")
        #expect(refined.isWellFormed, "\(fixture)")

        let side = fixture.side
        let centre = index(row: side / 2, column: side / 2, width: side)
        #expect(
            refined.alpha[centre] == Alpha.opaque,
            "\(fixture): the garment's core was eaten away"
        )
        #expect(
            refined.alpha[0] == Alpha.clear,
            "\(fixture): the background came back"
        )

        // The outline the block arrived with is no longer a hard edge, and the
        // eroded area is strictly smaller than the one it started from.
        let outset = side / 4
        let outline = index(row: outset, column: outset, width: side)
        #expect(
            refined.alpha[outline] < Alpha.opaque,
            "\(fixture): the edges were not moved inward"
        )
        let opaquePixels = refined.alpha.filter { $0 == Alpha.opaque }.count
        #expect(
            opaquePixels < source.alpha.filter { $0 == Alpha.opaque }.count,
            "\(fixture): the opaque area did not shrink"
        )

        // The feather's own promise: partial alpha between the kept core and
        // the transparent outside.
        #expect(
            refined.alpha.contains { $0 > Alpha.clear && $0 < Alpha.opaque },
            "\(fixture): the edge was not feathered"
        )
    }

    /// The radii floor at `minimumRadius`, so a mask only a few pixels wide is
    /// still refined rather than left as sharp as Vision returned it.
    @Test("A mask only a few pixels wide still gets its edge softened")
    func refiningATinyMask() throws {
        let testSubject = CutoutMatte.self
        let side = 8
        let source = makeMatte(
            width: side, height: side, keeping: [.quartered(inSide: side)]
        )

        let refined = try #require(testSubject.refined(source))

        #expect(
            (refined.alpha.max() ?? Alpha.clear) > Alpha.clear,
            "the garment vanished"
        )
        #expect(
            refined.alpha.allSatisfy { $0 < Alpha.opaque },
            "a tiny mask kept a hard edge"
        )
        #expect(refined.alpha[0] == Alpha.clear)
    }

    @Test("A mask keeping nothing refines to nothing opaque")
    func refiningAnEmptyMask() throws {
        let testSubject = CutoutMatte.self
        let side = 8

        let refined = try #require(
            testSubject.refined(makeMatte(width: side, height: side))
        )

        #expect(refined.width == side)
        #expect(refined.height == side)
        #expect(refined.alpha.allSatisfy { $0 == Alpha.clear })
    }

    @Test("A buffer that disagrees with its size cannot be refined")
    func refiningRefusesMalformedMasks() {
        let testSubject = CutoutMatte.self
        let zeroWidth = CutoutMatte.Matte(width: 0, height: 4, alpha: [], origin: .zero)
        let short = CutoutMatte.Matte(
            width: 4, height: 4, alpha: [Alpha.opaque], origin: .zero
        )

        #expect(testSubject.refined(zeroWidth) == nil, "a zero-width mask was refined")
        #expect(testSubject.refined(short) == nil, "a short buffer was refined")
    }

    // MARK: - Framing

    private static let boundsFixtures: [BoundsFixture] = [
        BoundsFixture(
            name: "A single pixel is its own box",
            matte: makeMatte(
                width: 6, height: 6, keeping: [MaskBlock(columns: 4..<5, rows: 5..<6)]
            ),
            bounds: MaskBounds(minX: 4, minY: 5, maxX: 5, maxY: 6)
        ),
        BoundsFixture(
            name: "Two distant pixels are boxed with the space between them",
            matte: makeMatte(
                width: 10,
                height: 12,
                keeping: [
                    MaskBlock(columns: 3..<4, rows: 2..<3),
                    MaskBlock(columns: 8..<9, rows: 7..<8),
                ]
            ),
            bounds: MaskBounds(minX: 3, minY: 2, maxX: 9, maxY: 8)
        ),
        BoundsFixture(
            name: "A shape touching the frame is bounded by the frame",
            matte: makeMatte(
                width: 4, height: 4, keeping: [MaskBlock(columns: 0..<4, rows: 0..<4)]
            ),
            bounds: MaskBounds(minX: 0, minY: 0, maxX: 4, maxY: 4)
        ),
        BoundsFixture(
            name: "A ring is bounded by its outer edge",
            matte: makeMatte(
                width: 6,
                height: 6,
                keeping: [
                    MaskBlock(columns: 0..<6, rows: 0..<1),
                    MaskBlock(columns: 0..<6, rows: 5..<6),
                    MaskBlock(columns: 0..<1, rows: 1..<5),
                    MaskBlock(columns: 5..<6, rows: 1..<5),
                ]
            ),
            bounds: MaskBounds(minX: 0, minY: 0, maxX: 6, maxY: 6)
        ),
        BoundsFixture(
            name: "A mask keeping nothing has no box",
            matte: makeMatte(width: 6, height: 6),
            bounds: nil
        ),
        BoundsFixture(
            name: "A buffer that disagrees with its size has no box",
            matte: CutoutMatte.Matte(width: 6, height: 6, alpha: [], origin: .zero),
            bounds: nil
        ),
    ]

    @Test("A matte keeps a box around exactly the pixels it holds",
          arguments: boundsFixtures)
    func contentBoundsIsTight(fixture: BoundsFixture) throws {
        let testSubject = CutoutMatte.self

        let found = testSubject.contentBounds(of: fixture.matte)

        guard let expected = fixture.bounds else {
            #expect(found == nil, "\(fixture): a mask keeping nothing was boxed")
            return
        }

        let actual = MaskBounds(
            try #require(found, "\(fixture): a mask keeping a garment had no box")
        )
        #expect(actual == expected, "\(fixture): got \(actual), expected \(expected)")
    }

    private static let marginFixtures: [MarginFixture] = [
        MarginFixture(
            name: "A small garment leaves one pixel of air",
            matte: makeMatte(
                width: 64, height: 64,
                keeping: [MaskBlock(columns: 16..<48, rows: 16..<48)]
            ),
            margin: 1
        ),
        MarginFixture(
            name: "The share is measured on a wide garment's width",
            matte: makeMatte(
                width: 200, height: 3,
                keeping: [MaskBlock(columns: 0..<200, rows: 0..<3)]
            ),
            margin: 6
        ),
        MarginFixture(
            name: "The share is measured on a tall garment's height",
            matte: makeMatte(
                width: 3, height: 200,
                keeping: [MaskBlock(columns: 0..<3, rows: 0..<200)]
            ),
            margin: 6
        ),
        MarginFixture(
            name: "A single pixel still gets air",
            matte: makeMatte(
                width: 6, height: 6, keeping: [MaskBlock(columns: 3..<4, rows: 3..<4)]
            ),
            margin: 1
        ),
        MarginFixture(
            name: "A mask keeping nothing asks for no air",
            matte: makeMatte(width: 6, height: 6),
            margin: 0
        ),
        MarginFixture(
            name: "A buffer that disagrees with its size asks for no air",
            matte: CutoutMatte.Matte(width: 6, height: 6, alpha: [], origin: .zero),
            margin: 0
        ),
    ]

    @Test("The air around the garment is a share of its longer side, never nothing",
          arguments: marginFixtures)
    func marginScalesWithTheGarment(fixture: MarginFixture) {
        let testSubject = CutoutMatte.self

        let margin = testSubject.margin(for: fixture.matte)

        #expect(margin == fixture.margin, "\(fixture)")
    }

    private static let fitFixtures: [FitFixture] = [
        FitFixture(
            name: "A framed garment is cropped with air on every side",
            matte: makeMatte(
                width: 64, height: 64,
                keeping: [MaskBlock(columns: 24..<48, rows: 16..<32)]
            ),
            margin: nil,
            width: 26, height: 18,
            origin: CGPoint(x: 23, y: 31),
            content: MaskBlock(columns: 1..<25, rows: 1..<17),
            keptPixels: 24 * 16
        ),
        FitFixture(
            name: "An explicit margin replaces the share",
            matte: makeMatte(
                width: 64, height: 64,
                keeping: [MaskBlock(columns: 24..<48, rows: 16..<32)]
            ),
            margin: 4,
            width: 32, height: 24,
            origin: CGPoint(x: 20, y: 28),
            content: MaskBlock(columns: 4..<28, rows: 4..<20),
            keptPixels: 24 * 16
        ),
        FitFixture(
            name: "A garment touching the frame is not padded past it",
            matte: makeMatte(
                width: 8, height: 8,
                keeping: [MaskBlock(columns: 4..<5, rows: 0..<8)]
            ),
            margin: nil,
            width: 3, height: 8,
            origin: CGPoint(x: 3, y: 0),
            content: MaskBlock(columns: 1..<2, rows: 0..<8),
            keptPixels: 8
        ),
        FitFixture(
            name: "A margin larger than the frame is clamped to it",
            matte: makeMatte(
                width: 8, height: 8,
                keeping: [MaskBlock(columns: 4..<5, rows: 4..<5)]
            ),
            margin: 100,
            width: 8, height: 8,
            origin: .zero,
            content: MaskBlock(columns: 4..<5, rows: 4..<5),
            keptPixels: 1
        ),
    ]

    @Test("Fitting crops to the garment and pads it with transparent air",
          arguments: fitFixtures)
    func fittingCropsAndPads(fixture: FitFixture) {
        let testSubject = CutoutMatte.self

        let fitted = testSubject.fittedToContent(fixture.matte, margin: fixture.margin)

        #expect(fitted.width == fixture.width, "\(fixture): wrong width")
        #expect(fitted.height == fixture.height, "\(fixture): wrong height")
        #expect(fitted.origin == fixture.origin, "\(fixture): wrong origin")
        #expect(fitted.isWellFormed, "\(fixture): the crop is ragged")

        var keptPixels = 0
        for row in 0..<fitted.height {
            for column in 0..<fitted.width {
                let value = fitted.alpha[index(row: row, column: column, width: fitted.width)]
                if fixture.content.covers(row: row, column: column) {
                    #expect(
                        value == Alpha.opaque,
                        "\(fixture): the garment lost the pixel at \(row), \(column)"
                    )
                    if value == Alpha.opaque { keptPixels += 1 }
                } else {
                    #expect(
                        value == Alpha.clear,
                        "\(fixture): the air at \(row), \(column) was not transparent"
                    )
                }
            }
        }
        #expect(keptPixels == fixture.keptPixels, "\(fixture): the garment was resized")
    }

    @Test("A mask with nothing to frame is handed back unchanged")
    func fittingKeepsWhatItCannotFrame() {
        let testSubject = CutoutMatte.self
        let empty = makeMatte(width: 8, height: 8)
        let malformed = CutoutMatte.Matte(width: 8, height: 8, alpha: [], origin: .zero)

        #expect(testSubject.fittedToContent(empty) == empty)
        #expect(testSubject.fittedToContent(malformed) == malformed)
    }

    // MARK: - Compositing

    @Test("Compositing keeps the pixels the matte holds and drops the rest")
    func compositeDrawsTheOriginalThroughTheMatte() throws {
        let testSubject = CutoutMatte.self
        let matte = makeMatte(
            width: CompositeFrame.side,
            height: CompositeFrame.side,
            keeping: [CompositeFrame.opaqueCorner],
            origin: CompositeFrame.origin
        )
        let photo = solid(
            .red,
            covering: CompositeFrame.rect.insetBy(
                dx: -CompositeFrame.bleed, dy: -CompositeFrame.bleed
            )
        )

        let composited = try #require(testSubject.composite(photo, through: matte))

        #expect(composited.extent == CompositeFrame.rect, "the composite left its frame")
        let raster = render(composited, in: CompositeFrame.rect)

        // A pixel the matte keeps whole comes out opaque and in the photo's
        // own colour, so the row order and the mask's placement both hold.
        let kept = raster.pixel(row: 0, column: 0)
        #expect(kept.alpha == Alpha.opaque, "a pixel the matte keeps was see-through")
        #expect(kept.red > CompositeFrame.colourFloor, "the kept pixel lost its colour")
        #expect(kept.green < CompositeFrame.colourCeiling, "the kept pixel picked up a tint")
        #expect(kept.blue < CompositeFrame.colourCeiling, "the kept pixel picked up a tint")

        // Nothing the matte does not hold survives at all.
        #expect(
            raster.pixel(row: CompositeFrame.side - 1, column: CompositeFrame.side - 1)
                .alpha == Alpha.clear,
            "the background survived the mask"
        )
        #expect(
            raster.pixel(row: CompositeFrame.side / 2, column: CompositeFrame.side / 2)
                .alpha == Alpha.clear,
            "a pixel outside the mask survived"
        )
    }

    @Test("A matte that keeps nothing composites a clear image")
    func compositeOfAnEmptyMatteIsClear() throws {
        let testSubject = CutoutMatte.self
        let matte = makeMatte(
            width: CompositeFrame.side,
            height: CompositeFrame.side,
            origin: CompositeFrame.origin
        )
        let photo = solid(
            .red,
            covering: CompositeFrame.rect.insetBy(
                dx: -CompositeFrame.bleed, dy: -CompositeFrame.bleed
            )
        )

        let composited = try #require(testSubject.composite(photo, through: matte))

        let alphas = render(composited, in: CompositeFrame.rect).alphas
        #expect(
            alphas.allSatisfy { $0 == Alpha.clear },
            "an empty matte kept some of the photo"
        )
    }

    @Test("A photo that does not cover the matte composites nothing")
    func compositeRefusesAShortPhoto() {
        let testSubject = CutoutMatte.self
        let matte = makeMatte(
            width: CompositeFrame.side,
            height: CompositeFrame.side,
            keeping: [CompositeFrame.opaqueCorner],
            origin: CompositeFrame.origin
        )
        let short = solid(
            .red,
            covering: CGRect(
                origin: CompositeFrame.origin,
                size: CGSize(
                    width: CGFloat(CompositeFrame.side / 2),
                    height: CGFloat(CompositeFrame.side / 2)
                )
            )
        )

        #expect(testSubject.composite(short, through: matte) == nil)
    }

    @Test("A buffer that disagrees with its size composites nothing")
    func compositeRefusesAMalformedMatte() {
        let testSubject = CutoutMatte.self
        let malformed = CutoutMatte.Matte(
            width: CompositeFrame.side,
            height: CompositeFrame.side,
            alpha: [],
            origin: CompositeFrame.origin
        )
        let photo = solid(.red, covering: CompositeFrame.rect)

        #expect(testSubject.composite(photo, through: malformed) == nil)
    }
}
