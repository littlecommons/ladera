import Foundation
import ImageIO
import Model
import UniformTypeIdentifiers

public enum Pictures {
    /// Makes a stored picture: a JPEG no longer than `side` on its long side, turned upright, with nothing
    /// from the camera left in it, so a shared file never says where it was taken. Without a side it is 2048,
    /// or twice that for a panorama, whose short side would be too small to look at otherwise.
    public static func prepare(_ data: Data, side: Int? = nil) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0,
              let size = size(source), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side ?? longest(size)] as CFDictionary)
        else { return nil }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }
    private static func longest(_ s: (width: Int, height: Int)) -> Int { max(s.width, s.height) > 2 * min(s.width, s.height) ? 4096 : 2048 }
}

extension Pictures {
    /// The part of a stored picture a place shows, turned and cut, and no larger than `pixels` on its long side.
    public static func cut(_ data: Data, to frame: Picture.Frame?, shape: Double = 1, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let size = size(source) else { return nil }
        let turns = frame?.quarter ?? 0, w = Double(turns % 2 == 0 ? size.width : size.height), h = Double(turns % 2 == 0 ? size.height : size.width)
        let area = (frame ?? .middle(width: w, height: h)).area(shape: shape, width: w, height: h)
        // Only as much is read as the place needs, so a list stays quick.
        let long = max(w, h), need = min(long * Double(pixels) / max(area.width, area.height, 1), long).rounded(.up)
        guard let read = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(need)] as CFDictionary),
              let image = turn(read, turns) else { return nil }
        let k = Double(image.width) / w, all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        return image.cropping(to: CGRect(x: (area.minX * k).rounded(), y: (area.minY * k).rounded(), width: max((area.width * k).rounded(), 1), height: max((area.height * k).rounded(), 1)).intersection(all))
    }
    /// The same as a JPEG, for someone who should only get what is in the frame.
    public static func cutFile(_ data: Data, to frame: Picture.Frame?) -> Data? {
        guard let image = cut(data, to: frame, pixels: 2048) else { return nil }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }

    /// Upright width and height.
    static func size(_ source: CGImageSource) -> (width: Int, height: Int)? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        return (p[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? (h, w) : (w, h)
    }
    private static func turn(_ image: CGImage, _ turns: Int) -> CGImage? {
        guard turns > 0 else { return image }
        let w = turns % 2 == 0 ? image.width : image.height, h = turns % 2 == 0 ? image.height : image.width
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2); c.rotate(by: -.pi / 2 * CGFloat(turns))
        c.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2, width: CGFloat(image.width), height: CGFloat(image.height)))
        return c.makeImage()
    }
}

extension Pictures {
    /// A JPEG that can be stored as it is: readable, not too large, and without a place in it.
    static func isReady(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let size = size(source) else { return false }
        return max(size.width, size.height) <= longest(size) && p[kCGImagePropertyOrientation] as? Int ?? 1 == 1 && p[kCGImagePropertyGPSDictionary] == nil
    }
}
