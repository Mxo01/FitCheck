import UIKit
import ImageIO
import SwiftData

/// Decoded, downsampled garment images, kept between redraws.
///
/// Every thumbnail used to run `UIImage(data:)` on the stored bytes inside
/// `body`: a full-resolution decode of a 12-megapixel capture or cut-out, on
/// the main thread, for a tile a few hundred pixels wide — and again on every
/// redraw, for every visible cell. This decodes once, straight to tile size,
/// and hands back the same image after that.
@MainActor
enum GarmentImageCache {

    /// Large enough for the biggest tile (the detail sheet, 150pt at 3×), so
    /// one decode serves every place a garment is drawn.
    private static let maxPixelSize = 480

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 400
        return cache
    }()

    static func image(for item: ClothingItem) -> UIImage? {
        // Garment images never change after capture, so the model's identity
        // is a sufficient key.
        let key = String(describing: item.persistentModelID) as NSString
        if let cached = cache.object(forKey: key) { return cached }

        guard let data = item.displayImageData,
              let image = downsample(data) ?? UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func downsample(_ data: Data) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }

        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary

        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: thumbnail)
    }
}
