import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Pictures {
    /// Makes a stored picture: a JPEG no longer than `side` on its long side, turned upright, with nothing
    /// from the camera left in it, so a shared file never says where it was taken.
    public static func prepare(_ data: Data, side: Int = 2048) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
        else { return nil }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }
}

extension Pictures {
    /// A square cut out of a picture, for a thing's photo. `x`, `y` and `side` are parts of the upright picture's short side, from its top left corner.
    public static func square(_ data: Data, x: Double, y: Double, side: Double, pixels: Int = 1024) -> Data? {
        guard side > 0, let upright = prepare(data, side: 4096), let source = CGImageSourceCreateWithData(upright as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let short = Double(min(image.width, image.height)), length = min(side, 1) * short
        let left = min(max(x * short, 0), Double(image.width) - length), top = min(max(y * short, 0), Double(image.height) - length)
        guard let cut = image.cropping(to: CGRect(x: left, y: top, width: length, height: length).integral) else { return nil }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, cut, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(to) ? prepare(out as Data, side: pixels) : nil
    }
}

extension Pictures {
    /// A JPEG that can be stored as it is: readable, not too large, and without a place in it.
    static func isReady(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return false }
        return max(w, h) <= 2048 && p[kCGImagePropertyGPSDictionary] == nil
    }
}
