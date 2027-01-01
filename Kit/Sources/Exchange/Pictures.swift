import Foundation
import ImageIO
import Model
import UniformTypeIdentifiers

/// How pictures are kept: whole, upright, not larger than needed, and with nothing in them that the camera wrote.
/// A photo is a JPEG. A cut-out, a picture that really has see-through parts, is a PNG, because a JPEG can't hold those.
public enum Pictures {
    /// Makes a stored picture, no longer than `side` on its long side. Without a side that is 2048,
    /// or twice that for a panorama, whose short side would be too small to look at otherwise.
    public static func prepare(_ data: Data, side: Int? = nil) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0,
              let size = size(source), let image = read(source, side ?? longest(size)) else { return nil }
        guard isCutOut(image) else { return write(image, .jpeg, 0.82) }
        guard let file = write(image, .png) else { return nil }
        // Fine detail makes a PNG very large. A little smaller is still sharp on every page.
        return file.count > 5_000_000 && side == nil ? read(source, 1400).flatMap { write($0, .png) } ?? file : file
    }

    /// A picture for a link: only what is in its frame, upright, and never more than the server takes.
    public static func small(_ data: Data, frame: Picture.Frame? = nil, most: Int = LinkClient.mostPicture) -> Data? {
        let shown = frame == nil ? data : cutFile(data, to: frame)
        guard let shown, let source = CGImageSourceCreateWithData(shown as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        for side in [2048, 1600, 1280, 1024, 800, 600, 400, 250] {
            guard let image = read(source, side) else { return nil }
            let isCutOut = isCutOut(image)
            for quality in isCutOut ? [1] : [0.8, 0.65] { if let file = write(image, isCutOut ? .png : .jpeg, quality), file.count <= most { return file } }
        }
        return nil
    }
    /// A picture from the internet, made anew. A small file can hold an enormous picture, so its size is looked at first.
    static func fromOutside(_ data: Data) -> Data? {
        guard data.starts(with: [0xFF, 0xD8, 0xFF]) || ending(data) == "png", let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1, let size = size(source), max(size.width, size.height) <= 2048 else { return nil }
        return prepare(data)
    }

    static func read(_ source: CGImageSource, _ side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
    }
    static func write(_ image: CGImage, _ type: UTType, _ quality: Double = 1) -> Data? {
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }
    private static func longest(_ s: (width: Int, height: Int)) -> Int { max(s.width, s.height) > 2 * min(s.width, s.height) ? 4096 : 2048 }
    /// Upright width and height.
    static func size(_ source: CGImageSource) -> (width: Int, height: Int)? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        return (p[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? (h, w) : (w, h)
    }

    /// What a stored picture is called in a file, by what it is and not by its name.
    public static func ending(_ data: Data) -> String { data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "png" : "jpg" }
    public static func mediaType(_ data: Data) -> String { ending(data) == "png" ? "image/png" : "image/jpeg" }

    /// A file that can be stored as it is: our own kind, upright, not too large, and without a place, a camera or words in it.
    static func isReady(_ data: Data) -> Bool {
        let isPNG = ending(data) == "png"
        guard isPNG || data.starts(with: [0xFF, 0xD8, 0xFF]), data.count < 8_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let size = size(source) else { return false }
        let told = [kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary].contains { p[$0] != nil } || CGImageSourceCopyMetadataAtIndex(source, 0, nil).map(hasWords) == true
        guard max(size.width, size.height) <= longest(size), p[kCGImagePropertyOrientation] as? Int ?? 1 == 1, !told else { return false }
        return !isPNG || read(source, max(size.width, size.height)).map(isCutOut) == true
    }
    /// Anything beyond size and color.
    private static func hasWords(_ m: CGImageMetadata) -> Bool {
        (CGImageMetadataCopyTags(m) as? [CGImageMetadataTag] ?? []).contains { t in
            let name = CGImageMetadataTagCopyName(t) as String? ?? "", space = CGImageMetadataTagCopyPrefix(t) as String? ?? ""
            return !(space == "exif" && ["PixelXDimension", "PixelYDimension", "ColorSpace"].contains(name))
        }
    }
}

// MARK: - See-through parts

extension Pictures {
    /// Every pixel's color, multiplied by how solid it is, and that itself.
    private static func pixels(_ image: CGImage, side: Int) -> (width: Int, height: Int, bytes: [UInt8])? {
        let k = min(Double(side) / Double(max(image.width, image.height)), 1), w = max(Int(Double(image.width) * k), 1), h = max(Int(Double(image.height) * k), 1)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let done = bytes.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        return done ? (w, h, bytes) : nil
    }
    private static func canHoldAlpha(_ image: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }

    /// True when pixels really are see-through, whatever kind of file it was. A few along an edge, from rounding, don't count.
    public static func isCutOut(_ image: CGImage) -> Bool {
        guard canHoldAlpha(image), let p = pixels(image, side: 512) else { return false }
        var n = 0
        for i in stride(from: 3, to: p.bytes.count, by: 4) where p.bytes[i] < 245 { n += 1 }
        return n > p.width * p.height / 1000
    }
    /// Where there is something to see, in the picture's own points. Nil when there is nothing.
    static func visible(_ image: CGImage) -> CGRect? {
        guard let p = pixels(image, side: 512) else { return nil }
        var x0 = p.width, x1 = -1, y0 = p.height, y1 = -1
        for y in 0..<p.height { for x in 0..<p.width where p.bytes[(y * p.width + x) * 4 + 3] > 20 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0 else { return nil }
        let kx = Double(image.width) / Double(p.width), ky = Double(image.height) / Double(p.height)
        return CGRect(x: Double(x0) * kx, y: Double(y0) * ky, width: Double(x1 - x0 + 1) * kx, height: Double(y1 - y0 + 1) * ky)
    }
    /// How light the solid part is, from 0 to 1, so that something dark isn't put on something dark.
    public static func light(_ image: CGImage) -> Double {
        guard let p = pixels(image, side: 128) else { return 0.5 }
        var sum = 0.0, all = 0.0
        for i in stride(from: 0, to: p.bytes.count, by: 4) { let a = Double(p.bytes[i + 3]); all += a; sum += 0.2126 * Double(p.bytes[i]) + 0.7152 * Double(p.bytes[i + 1]) + 0.0722 * Double(p.bytes[i + 2]) }
        return all > 0 ? sum / all : 0.5
    }
}

// MARK: - The frame

extension Pictures {
    public struct Shown: @unchecked Sendable {
        // An image never changes once it is made.
        public let image: CGImage
        /// How light a cut-out is. Nil for a photo, which has its own background.
        public let light: Double?
    }
    /// The frame a picture has without anyone choosing one: the middle, or all of a cut-out with a little space.
    public static func start(_ image: CGImage, isCutOut: Bool) -> Picture.Frame {
        let w = Double(image.width), h = Double(image.height)
        return isCutOut ? visible(image).map { .around($0, width: w, height: h) } ?? .middle(width: w, height: h) : .middle(width: w, height: h)
    }

    /// The part of a stored picture a place shows, turned and cut, and no larger than `pixels` on its long side.
    public static func cut(_ data: Data, to frame: Picture.Frame?, shape: Double = 1, pixels: Int) -> Shown? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let size = size(source) else { return nil }
        // Only a PNG of ours can be see-through, so a photo never has to be looked through for it.
        let small = ending(data) == "png" ? read(source, 512) : nil, isCutOut = small.map(isCutOut) ?? false
        let turns = frame?.quarter ?? 0, w = Double(turns % 2 == 0 ? size.width : size.height), h = Double(turns % 2 == 0 ? size.height : size.width)
        var from = frame ?? .middle(width: w, height: h)
        if frame == nil, isCutOut, let small { from = start(small, isCutOut: true) }
        let area = from.area(shape: shape, width: w, height: h, isCutOut: isCutOut)
        // Only as much is read as the place needs, so a list stays quick.
        let long = max(w, h), need = min(long * Double(pixels) / max(area.width, area.height, 1), long).rounded(.up)
        guard let read = read(source, max(Int(need), 1)), let image = turn(read, turns, isCutOut) else { return nil }
        let k = Double(image.width) / w, cw = max((area.width * k).rounded(), 1), ch = max((area.height * k).rounded(), 1)
        guard isCutOut else {
            return image.cropping(to: CGRect(x: (area.minX * k).rounded(), y: (area.minY * k).rounded(), width: cw, height: ch).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))).map { Shown(image: $0, light: nil) }
        }
        // Beyond the edge of a cut-out there is nothing, and it stays nothing.
        guard let c = canvas(Int(cw), Int(ch), image, true) else { return nil }
        c.draw(image, in: CGRect(x: -area.minX * k, y: ch - (h - area.minY) * k, width: Double(image.width), height: Double(image.height)))
        return c.makeImage().map { Shown(image: $0, light: light($0)) }
    }
    /// The same as a file, for someone who should only get what is in the frame.
    public static func cutFile(_ data: Data, to frame: Picture.Frame?) -> Data? {
        cut(data, to: frame, pixels: 2048).flatMap { s in s.light == nil ? write(s.image, .jpeg, 0.85) : write(s.image, .png) }
    }

    private static func canvas(_ w: Int, _ h: Int, _ like: CGImage, _ isCutOut: Bool) -> CGContext? {
        let space = like.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: (isCutOut ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)
        c?.interpolationQuality = .high; return c
    }
    private static func turn(_ image: CGImage, _ turns: Int, _ isCutOut: Bool) -> CGImage? {
        guard turns > 0 else { return image }
        let w = turns % 2 == 0 ? image.width : image.height, h = turns % 2 == 0 ? image.height : image.width
        guard let c = canvas(w, h, image, isCutOut) else { return nil }
        c.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2); c.rotate(by: -.pi / 2 * CGFloat(turns))
        c.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2, width: CGFloat(image.width), height: CGFloat(image.height)))
        return c.makeImage()
    }
}
