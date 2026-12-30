@testable import Exchange
import Foundation
import ImageIO
import Model
import Storage
import Testing

/// Photos of equipment: kept with the thing, and never in the way of an older library.
@Suite struct PhotoTests {
    private func store() throws -> Store { try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")) }

    @Test func `equipment from before photos is read as it was`() throws {
        var old = Seeds.brewers[0]; old.notes = "mine"
        old.created = Date(timeIntervalSince1970: 1_790_000_000); old.updated = old.created
        let json = String(decoding: try JSON.encoder().encode(old), as: UTF8.self)
        // Nothing new is written for a thing without a photo, so this is the text an older version stored.
        #expect(!json.contains("pictures"))
        #expect(try JSON.decoder().decode(Brewer.self, from: Data(json.utf8)) == old)
    }
    @Test func `a brew's copy never carries the photo`() throws {
        var grinder = Seeds.grinders[0], brewer = Seeds.brewers[0]; grinder.pictures = [Picture()]; brewer.pictures = [Picture()]
        var brew = Brew(); brew.grinder = grinder; brew.brewer = brewer
        #expect(brew.grinder?.pictures == nil && brew.brewer?.pictures == nil && brew.grinder?.name == grinder.name)
        #expect(brew.shownPictures.isEmpty && grinder.shownPictures.count == 1)
    }
    @Test func `deleting a thing takes its photo along, and undo brings it back`() async throws {
        var p = Parcel(), thing = Accessory(name: "kettle", use: .kettle); let photo = Picture(); thing.pictures = [photo]; p.accessories = [thing]
        let store = try store(), jpeg = try #require(Pictures.prepare(picture()))
        try await store.apply([try .save(thing), .putPicture(photo.id, jpeg)])
        #expect(Removal.effects(of: thing, in: p).contains("your photo of it goes too"))
        let undo = try await store.apply(Removal.changes(deleting: [thing], in: p))
        #expect(try await store.pictureIDs().isEmpty)
        try await store.apply(undo)
        #expect(try await store.picture(photo.id) == jpeg)
        #expect(try await store.item(Accessory.self, thing.id)?.pictures == [photo])
    }
    @Test func `a zip brings photos of every kind of thing back`() throws {
        var p = Parcel(), v = Vessel(name: "server", grams: 200), g = Seeds.grinders[0]; v.pictures = [Picture()]; g.pictures = [Picture()]; p.vessels = [v]; p.grinders = [g]
        for id in p.pictureIDs { p.pictures[id] = Pictures.prepare(picture()) }
        let plan = Importer.plan(try Exporter.zip(p), into: Parcel())
        #expect(plan.problems.isEmpty && plan.pictures.count == 2)
        #expect((plan.entries.compactMap { $0.item as? Vessel }.first)?.pictures?.first?.id == v.pictures?.first?.id)
        // The text file leaves them out and says so, and the thing is drawn again.
        let text = String(decoding: try Exporter.json(p), as: UTF8.self)
        #expect(text.contains(/"picturesLeftOut"\s*:\s*2/))
        #expect(Importer.plan(Data(text.utf8), into: Parcel()).entries.compactMap { $0.item as? Vessel }.first?.pictures?.isEmpty != false)
    }
    // MARK: The frame

    /// Every shape someone might choose: tall, wide, square, a panorama, tiny.
    static let sizes: [(Double, Double)] = [(1200, 2000), (2000, 1200), (900, 900), (4096, 400), (300, 4096), (40, 60)]

    @Test(arguments: sizes) func `what is shown is always on the picture and has the right shape`(_ w: Double, _ h: Double) {
        for f in [Picture.Frame(x: 0, y: 0, side: 1), .init(x: 0.3, y: 0.2, side: 0.4), .init(x: 99, y: 99, side: 1), .init(x: -5, y: -5, side: 0.2), .init(x: 0, y: 0, side: 0), .init(x: 1, y: 1, side: 50), .middle(width: w, height: h)] {
            for shape in [1, 1.25, 0.5, 3] {
                let a = f.area(shape: shape, width: w, height: h)
                #expect(a.minX >= -0.001 && a.minY >= -0.001 && a.maxX <= w + 0.001 && a.maxY <= h + 0.001 && a.width > 0)
                #expect(abs(a.width / a.height - shape) < 0.001)
            }
        }
    }
    @Test func `a wide place shows the whole frame when there is picture beside it`() {
        let a = Picture.Frame(x: 0.5, y: 0.25, side: 0.5).area(shape: 1.25, width: 2000, height: 1000)
        #expect(a == CGRect(x: 437.5, y: 250, width: 625, height: 500))
    }
    @Test(arguments: sizes) func `four quarter turns end where they began`(_ w: Double, _ h: Double) {
        let start = Picture.Frame(x: 0.1, y: 0.2, side: 0.5).inside(width: w, height: h); var f = start, size = (w, h)
        for _ in 0..<4 { f = f.turned(width: size.0, height: size.1); size = (size.1, size.0) }
        #expect(abs(f.x - start.x) < 1e-9 && abs(f.y - start.y) < 1e-9 && f.side == start.side && f.turns == 0)
    }
    /// Four colors, one in each corner, so it shows whether the right part comes out the right way round.
    @Test func `the right part is cut, turned the right way`() throws {
        let data = try #require(Pictures.prepare(corners(800)))
        func seen(_ f: Picture.Frame?) throws -> String { try color(#require(Pictures.cut(data, to: f, pixels: 200)).image) }
        #expect(try seen(.init(x: 0, y: 0, side: 0.4)) == "red")
        #expect(try seen(.init(x: 0.6, y: 0, side: 0.4)) == "green")
        #expect(try seen(.init(x: 0, y: 0.6, side: 0.4)) == "blue")
        // After a turn to the right the lower left corner is at the upper left.
        #expect(try seen(.init(x: 0, y: 0, side: 0.4, turns: 1)) == "blue")
        #expect(try seen(.init(x: 0, y: 0, side: 0.4, turns: 2)) == "white")
        #expect(try seen(.init(x: 0, y: 0, side: 0.4, turns: 3)) == "green")
        // The same spot keeps showing while the picture is turned around it.
        var f = Picture.Frame(x: 0.6, y: 0, side: 0.4)
        for _ in 0..<4 { f = f.turned(width: 800, height: 800); #expect(try seen(f) == "green") }
    }
    @Test func `a small place gets a small picture, and a file is cut without a place in it`() throws {
        let data = try #require(Pictures.prepare(picture(1600)))
        let small = try #require(Pictures.cut(data, to: .init(x: 0.2, y: 0.2, side: 0.5), pixels: 120)).image
        #expect(small.width == small.height && (110...121).contains(small.width))
        let file = try #require(Pictures.cutFile(data, to: .init(x: 0, y: 0, side: 0.5))), source = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        #expect((CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] == nil)
    }
    @Test func `a frame goes along in a zip and comes back, with the whole picture`() throws {
        var p = Parcel(), v = Vessel(name: "server", grams: 200), c = Coffee(name: "one"); let f = Picture.Frame(x: 0.1, y: 0.4, side: 0.5, turns: 1)
        v.pictures = [Picture(frame: f)]; c.pictures = [Picture(frame: f), Picture()]; p.vessels = [v]; p.coffees = [c]
        for id in p.pictureIDs { p.pictures[id] = Pictures.prepare(picture()) }
        let plan = Importer.plan(try Exporter.zip(p), into: Parcel())
        #expect(plan.problems.isEmpty && plan.pictures == p.pictures)
        #expect(plan.entries.compactMap { $0.item as? Vessel }.first?.pictures == v.pictures)
        #expect(plan.entries.compactMap { $0.item as? Coffee }.first?.pictures == c.pictures)
    }
    @Test func `pictures from before frames are read as they were`() throws {
        let id = UUID(), old = Data(#"{"id":"\#(id)","caption":"bag"}"#.utf8), p = try JSON.decoder().decode(Picture.self, from: old)
        #expect(p == Picture(id: id, caption: "bag"))
        #expect(!String(decoding: try JSON.encoder().encode(p), as: UTF8.self).contains("frame"))
    }

    // MARK: Cut-outs

    @Test func `see-through parts are kept, and only they make a png`() throws {
        let cut = try #require(Pictures.prepare(blob(600, 400, gap: true))), solid = try #require(Pictures.prepare(blob(600, 400, gap: false)))
        #expect(Pictures.ending(cut) == "png" && Pictures.mediaType(cut) == "image/png")
        // A png whose pixels are all solid is an ordinary photo.
        #expect(Pictures.ending(solid) == "jpg")
        #expect(Pictures.isReady(cut) && Pictures.isReady(solid))
    }
    @Test func `a cut-out is shown whole, in the middle, with space around it`() throws {
        let data = try #require(Pictures.prepare(blob(600, 400, gap: true)))
        for shape in [1, 1.25] {
            let shown = try #require(Pictures.cut(data, to: nil, shape: shape, pixels: 300)), seen = try #require(Pictures.visible(shown.image)), w = Double(shown.image.width), h = Double(shown.image.height)
            #expect(abs(w / h - shape) < 0.02 && shown.light != nil)
            #expect(abs(seen.midX - w / 2) < 4 && abs(seen.midY - h / 2) < 4 && seen.width < w * 0.95 && seen.height < h * 0.95 && max(seen.width / h, seen.height / h) > 0.8)
        }
        #expect(try #require(Pictures.cut(Pictures.prepare(picture())!, to: nil, pixels: 100)).light == nil)
    }
    @Test func `turned and shared, a cut-out is still one`() throws {
        let data = try #require(Pictures.prepare(blob(600, 400, gap: true))), f = Picture.Frame(x: -0.2, y: -0.2, side: 1.8, turns: 1)
        let file = try #require(Pictures.cutFile(data, to: f)), source = try #require(CGImageSourceCreateWithData(file as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(Pictures.ending(file) == "png" && Pictures.isCutOut(image))
        // The blob is wider than high, so after one turn it is higher than wide.
        let seen = try #require(Pictures.visible(image)); #expect(seen.height > seen.width * 1.3)
    }
    /// Half see-through red must not turn pale or dark at its edge.
    @Test func `soft edges keep their color`() throws {
        let data = try #require(Pictures.prepare(blob(600, 400, gap: true))), image = try #require(Pictures.cut(data, to: nil, pixels: 200)).image
        let c = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); let p = try #require(c.data).assumingMemoryBound(to: UInt8.self); var soft = 0
        for i in stride(from: 0, to: image.width * image.height * 4, by: 4) where (60...200).contains(p[i + 3]) { soft += 1; #expect(p[i + 1] < 45 && p[i + 2] < 45 && Int(p[i]) > Int(p[i + 3]) * 6 / 10) }
        #expect(soft > 20)
    }
    @Test func `a cut-out comes back from a zip, byte for byte, under its own ending`() throws {
        var p = Parcel(), v = Vessel(name: "server", grams: 200); let pic = Picture(frame: .init(x: -0.3, y: -0.1, side: 1.6)); v.pictures = [pic]; p.vessels = [v]; p.pictures[pic.id] = Pictures.prepare(try blob(600, 400, gap: true))
        let file = try Exporter.zip(p); #expect(try Zip.read(file).keys.contains { $0.hasSuffix(".png") })
        let plan = Importer.plan(file, into: Parcel())
        #expect(plan.problems.isEmpty && plan.pictures == p.pictures && plan.entries.compactMap { $0.item as? Vessel }.first?.pictures == [pic])
    }
    @Test func `words and places in a png don't come along`() throws {
        let out = NSMutableData(), source = try #require(CGImageSourceCreateWithData(blob(600, 400, gap: true) as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)), to = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLatitudeRef: "N"], kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGAuthor: "somebody", kCGImagePropertyPNGDescription: "at home"], kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "a camera"]] as CFDictionary); CGImageDestinationFinalize(to)
        #expect(!Pictures.isReady(out as Data))
        let clean = try #require(Pictures.prepare(out as Data)), text = String(decoding: clean, as: UTF8.self)
        #expect(Pictures.ending(clean) == "png" && !text.contains("somebody") && !text.contains("at home") && !text.contains("a camera"))
        #expect((CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(clean as CFData, nil)!, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] == nil && Pictures.isReady(clean))
    }
    @Test(arguments: sizes) func `four turns of a loose frame end where they began`(_ w: Double, _ h: Double) {
        let start = Picture.Frame(x: -0.2, y: -0.3, side: 1.4).inside(width: w, height: h, isCutOut: true); var f = start, size = (w, h)
        for _ in 0..<4 { f = f.turned(width: size.0, height: size.1, isCutOut: true); size = (size.1, size.0) }
        #expect(abs(f.x - start.x) < 1e-9 && abs(f.y - start.y) < 1e-9 && abs(f.side - start.side) < 1e-9)
    }
    /// The worst case for a PNG: a lot of pixels, and no two alike.
    @Test func `a very large cut-out is made smaller and stays one`() throws {
        let w = 4000, h = 3000; var bytes = [UInt8](repeating: 0, count: w * h * 4), x: UInt32 = 7
        for i in stride(from: w * 400 * 4, to: bytes.count, by: 4) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; bytes[i] = UInt8(x & 255); bytes[i + 1] = UInt8(x >> 8 & 255); bytes[i + 2] = UInt8(x >> 16 & 255); bytes[i + 3] = 255 }
        let c = try #require(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)), out = NSMutableData()
        let to = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)); CGImageDestinationAddImage(to, try #require(c.makeImage()), nil); CGImageDestinationFinalize(to)
        let file = try #require(Pictures.prepare(out as Data))
        #expect(Pictures.ending(file) == "png" && file.count < 8_000_000 && Pictures.isReady(file))
    }
    /// A red blob with a soft edge, off the middle, on nothing or on white.
    private func blob(_ w: Int, _ h: Int, gap: Bool) throws -> Data {
        let c = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if !gap { c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        for i in stride(from: 12, through: 0, by: -1) { c.setBlendMode(gap ? .copy : .normal); c.setFillColor(CGColor(red: 0.9, green: 0, blue: 0, alpha: 1 - Double(i) / 13)); c.fillEllipse(in: CGRect(x: 60 - i, y: 90 - i, width: 320 + 2 * i, height: 160 + 2 * i)) }
        let out = NSMutableData(), to = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, try #require(c.makeImage()), nil); CGImageDestinationFinalize(to); return out as Data
    }

    private func corners(_ n: Int) throws -> Data {
        let c = try #require(CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)), h = n / 2
        for (r, g, b, x, y) in [(1.0, 0.0, 0.0, 0, h), (0, 1, 0, h, h), (0, 0, 1, 0, 0), (1, 1, 1, h, 0)] { c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)); c.fill(CGRect(x: x, y: y, width: h, height: h)) }
        let out = NSMutableData(), to = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, try #require(c.makeImage()), nil); CGImageDestinationFinalize(to); return out as Data
    }
    /// The color in the middle.
    private func color(_ image: CGImage) throws -> String {
        let c = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let p = try #require(c.data).assumingMemoryBound(to: UInt8.self), on = (p[0] > 128, p[1] > 128, p[2] > 128)
        return switch on { case (true, true, true): "white"; case (true, false, false): "red"; case (false, true, false): "green"; case (false, false, true): "blue"; default: "\(p[0]) \(p[1]) \(p[2])" }
    }
}
