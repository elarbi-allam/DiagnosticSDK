import ImageIO
import UIKit

actor ScreenshotThumbnailLoader {
    static let shared = ScreenshotThumbnailLoader()

    private static let memoryCostLimit = 32 * 1024 * 1024

    private let cachedThumbnails: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = memoryCostLimit
        return cache
    }()

    func thumbnail(for screenshot: CapturedScreenshot, maximumPixelSize: Int) -> UIImage? {
        let cacheKey = "\(screenshot.id)|\(screenshot.contentModifiedAt.timeIntervalSinceReferenceDate)|\(maximumPixelSize)" as NSString
        if let cachedThumbnail = cachedThumbnails.object(forKey: cacheKey) {
            return cachedThumbnail
        }
        guard !Task.isCancelled,
              let decodedThumbnail = Self.decodeThumbnail(at: screenshot.fileURL, maximumPixelSize: maximumPixelSize) else { return nil }
        let thumbnail = UIImage(cgImage: decodedThumbnail)
        cachedThumbnails.setObject(thumbnail, forKey: cacheKey, cost: decodedThumbnail.bytesPerRow * decodedThumbnail.height)
        return thumbnail
    }

    private static func decodeThumbnail(at fileURL: URL, maximumPixelSize: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let imageSource = CGImageSourceCreateWithURL(fileURL as CFURL, sourceOptions) else { return nil }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(imageSource, 0, thumbnailOptions)
    }
}
