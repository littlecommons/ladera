import Exchange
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
    @Test(arguments: [(0.0, 0.0, 1.0), (0.2, 0.1, 0.5), (5, 5, 1), (-1, -1, 0.3)]) func `a crop is always a square inside the picture`(_ x: Double, _ y: Double, _ side: Double) throws {
        let cut = try #require(Pictures.square(picture(900), x: x, y: y, side: side)), source = try #require(CGImageSourceCreateWithData(cut as CFData, nil))
        let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]), w = info[kCGImagePropertyPixelWidth] as? Int, h = info[kCGImagePropertyPixelHeight] as? Int
        #expect(w == h && (w ?? 0) <= 1024 && (w ?? 0) > 0 && info[kCGImagePropertyGPSDictionary] == nil)
    }
}
