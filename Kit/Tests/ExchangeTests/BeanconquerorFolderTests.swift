@testable import Exchange
import Brewing
import CoreGraphics
import Foundation
import ImageIO
import Model
import Storage
import Testing
import UniformTypeIdentifiers

/// The compressed folder of another app, with graphs and photos. Everything in it is made up.
@Suite struct FromBeanconquerorsFolder {
    typealias Export = FromBeanconqueror

    /// Made-up readings ten times a second. The timer beside them counts whole seconds and, after the dot, readings.
    static func graph(from start: Double = 9 * 3600 + 12 * 60 + 33.48, seconds: Double = 30, offset: Double = 0.07, pressure: Bool = true, more: String = "") -> String {
        func clock(_ s: Double) -> String { let s = s.truncatingRemainder(dividingBy: 86400); return String(format: "%02d:%02d:%06.3f", Int(s) / 3600, Int(s) / 60 % 60, s.truncatingRemainder(dividingBy: 60)) }
        let times = stride(from: offset, to: seconds, by: 0.1)
        let weight = times.map { t in "{\"timestamp\": \"\(clock(start + t))\", \"brew_time\": \"\(Int(t)).\(Int(t * 10) % 10 + 3)\", \"actual_weight\": \(max(t - 8, 0) * 1.8), \"old_weight\": 0, \"actual_smoothed_weight\": 99, \"calculated_real_flow\": 77}" }
        let bar = !pressure ? [] : times.map { t in "{\"timestamp\": \"\(clock(start + t + 0.02))\", \"brew_time\": \"\(Int(t)).4\", \"actual_pressure\": \(min(t, 9)), \"old_pressure\": 0}" }
        return "{\"weight\": [\(weight.joined(separator: ","))], \"pressureFlow\": [\(bar.joined(separator: ","))], \"waterFlow\": [], \"temperatureFlow\": []\(more)}"
    }
    static func image(_ width: Int = 60, _ height: Int = 40) -> Data {
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData(), to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(to, c.makeImage()!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5]] as CFDictionary); CGImageDestinationFinalize(to)
        return out as Data
    }
    static let shot = Export.brew(200, day: 7, "\"bean\": \"\(Export.id(1))\", \"method_of_preparation\": \"\(Export.id(31))\", \"grind_weight\": 18, \"brew_time\": 30, \"brew_beverage_quantity\": 39.6, \"flow_profile\": \"brews/\(Export.id(200))_flow_profile.json\", \"attachments\": [\"/photo_a.jpg\", \"photo_gone.jpg\"]")
    static let broken = Export.brew(201, day: 8, "\"grind_weight\": 18, \"brew_time\": 30, \"flow_profile\": \"brews/\(Export.id(201))_flow_profile.json\", \"attachments\": [\"photo_bad.jpg\"]")

    static func list(_ brews: [String]) throws -> Data { try Zip.make([("Beanconqueror.json", text(Export.file(brews)))]) }
    static func folder(_ prefix: String = "Beanconqueror/", _ brews: [String] = [shot, broken], graph: String = graph()) throws -> Data {
        try Zip.make([
            ("\(prefix)Beanconqueror.json", text(Export.file([]))), ("\(prefix)Beanconqueror.zip", try list(brews)), ("__MACOSX/\(prefix)Beanconqueror.zip", text("nothing")),
            ("\(prefix)brews/\(Export.id(200))_flow_profile.json", text(graph)), ("\(prefix)brews/\(Export.id(201))_flow_profile.json", text("{\"weight\": [{")),
            ("\(prefix)photo.jpg", image()), ("\(prefix)photo_a.jpg", image()), ("\(prefix)photo_bad.jpg", text("no picture")),
        ])
    }

    /// Stores what a plan brings, the way the app does.
    static func bring(_ plan: ImportPlan, to store: Store) async throws {
        var lost: Set<UUID> = []
        for id in plan.chosenPhotos { if let data = plan.photo(id) { try await store.apply([.putPicture(id, data)]) } else { lost.insert(id) } }
        try await store.apply(try plan.changes(without: lost))
    }
    static func library(_ store: Store) async throws -> Parcel {
        var p = Parcel()
        p.coffees = try await store.all(Coffee.self).items; p.brews = try await store.all(Brew.self).items; p.grinders = try await store.all(Grinder.self).items
        p.brewers = try await store.all(Brewer.self).items; p.waters = try await store.all(Water.self).items; p.accessories = try await store.all(Accessory.self).items
        return p
    }
    static func fresh() throws -> Store { try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).db")) }
    static func uuid(_ n: Int) -> UUID { UUID(uuidString: Export.id(n))! }

    @Test(arguments: ["", "Beanconqueror/", "a/b/"]) func graphsAndPhotosComeAlong(_ prefix: String) async throws {
        let plan = Importer.plan(try Self.folder(prefix), into: Parcel()), store = try Self.fresh()
        #expect(plan.problems.isEmpty); #expect(plan.origin == "Beanconqueror"); #expect(!plan.isPartial)
        let e = try #require(plan.entries.first { $0.item?.id == Self.uuid(200) })
        #expect(e.hasRecording); #expect(e.pictures.count == 1)
        #expect(plan.entries.first { $0.item?.id == Self.uuid(201) }?.hasRecording == false)
        #expect(plan.issues.contains { $0.text.hasPrefix("one graph couldn't be read") }); #expect(plan.issues.contains { $0.text == "one picture isn't in this file" })
        try await Self.bring(plan, to: store)
        let r = try #require(await store.recording(for: Self.uuid(200))), b = try #require(await store.item(Brew.self, Self.uuid(200)))
        #expect(r.weight.count == 300); #expect(r.pressure.count == 300); #expect(r.weight.allSatisfy { $0.flow == nil })
        // The start is found to within one reading, and the readings are as far apart as they were.
        #expect(abs(r.weight[0].t - 0.07) < 0.08); #expect(abs(r.weight[299].t - r.weight[0].t - 29.9) < 0.002); #expect(abs(r.pressure[0].t - r.weight[0].t - 0.02) < 0.002)
        #expect(abs(r.weight[299].grams - (29.97 - 8) * 1.8) < 0.001)
        #expect(b.pictures.count == 1); #expect(b.recordedIn == "Beanconqueror"); #expect(b.finalWeight == 39.6)
        let photo = try #require(await store.picture(b.pictures[0].id))
        #expect(Pictures.isReady(photo)); #expect(try await store.pictureIDs().count == 2)
        #expect(try #require(await store.item(Coffee.self, Self.uuid(1))).pictures.count == 1)
        // The one that can't be read leaves nothing behind.
        #expect(try #require(await store.item(Brew.self, Self.uuid(201))).pictures.isEmpty)
        let a = Analysis(brew: b, recording: r)
        #expect(a.metrics.first { $0.id == "peakPressure" }?.value == 9); #expect(a.metrics.first { $0.id == "peakPressure" }?.nature == .measured)
    }

    @Test func aLaterFolderOnlyAddsWhatWasMissing() async throws {
        let store = try Self.fresh(), first = Importer.plan(try Self.list([Self.shot, Self.broken]), into: Parcel())
        #expect(first.isPartial); #expect(first.chosenPhotos.isEmpty)
        try await Self.bring(first, to: store)
        var mine = try #require(await store.item(Brew.self, Self.uuid(200)))
        #expect(mine.pictures.isEmpty)
        mine.notes = "changed here"; mine.dose = 17.5; try await store.apply([.save(mine)])

        let second = Importer.plan(try Self.folder(), into: try await Self.library(store))
        #expect(Set(second.entries.filter { $0.status == .grows }.compactMap { $0.item?.id }) == [Self.uuid(200), Self.uuid(201), Self.uuid(1)])
        #expect(second.entries.filter { $0.status != .grows }.allSatisfy { $0.choice == .skip })
        try await Self.bring(second, to: store)
        let now = try #require(await store.item(Brew.self, Self.uuid(200)))
        #expect(now.notes == "changed here"); #expect(now.dose == 17.5); #expect(now.pictures.count == 1); #expect(now.updated > mine.updated)
        #expect(try await store.recording(for: Self.uuid(200))?.weight.count == 300)

        // With all of it here, neither the folder nor the list alone has anything new.
        let measured = try await store.recordingIDs(), library = try await Self.library(store)
        #expect(measured == [Self.uuid(200)])
        let third = Importer.plan(try Self.list([Self.shot]), into: library, measured: measured)
        #expect(!third.canImport)
        #expect(!Importer.plan(try Self.folder("", [Self.shot]), into: library, measured: measured).canImport)
        // The bad photo stays wanted, because the brew still has none.
        #expect(Importer.plan(try Self.folder(), into: library, measured: measured).entries.filter { $0.choice != .skip }.compactMap { $0.item?.id } == [Self.uuid(201)])
    }

    @Test func aBrewOverMidnight() throws {
        let r = try #require(BeanconquerorFolder.recording(text(Self.graph(from: 86400 - 10)))).recording
        #expect(r.weight.count == 300); #expect(r.pressure.count == 300); #expect(abs(try #require(r.weight.last).t - 29.97) < 0.08)
        // Weight before midnight and pressure from just after it.
        let split = "{\"weight\": [{\"timestamp\": \"23:59:59.950\", \"brew_time\": \"0.1\", \"actual_weight\": 0}, {\"timestamp\": \"00:00:01.000\", \"brew_time\": \"1.1\", \"actual_weight\": 1}], \"pressureFlow\": [{\"timestamp\": \"00:00:00.050\", \"brew_time\": \"0.2\", \"actual_pressure\": 1}]}"
        let s = try #require(BeanconquerorFolder.recording(text(split))).recording
        #expect(s.weight.map(\.t) == [0, 1.05]); #expect(s.pressure.map(\.t) == [0.1])
    }

    @Test func withoutTheTimeOfDayTheTimerCounts() throws {
        let r = try #require(BeanconquerorFolder.recording(text("{\"weight\": [{\"brew_time\": \"0.5\", \"actual_weight\": 0}, {\"brew_time\": 1.5, \"actual_weight\": \"2.5\"}, {\"brew_time\": \"1.2\", \"actual_weight\": 9}, {\"brew_time\": \"2\", \"actual_weight\": null}]}"))).recording
        #expect(r.weight.map(\.t) == [0.5, 1.5]); #expect(r.weight.map(\.grams) == [0, 2.5])
    }

    @Test(arguments: ["", "[]", "{}", "{\"weight\": 3}", "{\"weight\": [1, null, {}]}", "{\"weight\": [{\"timestamp\": \"09:00:00.000\", \"brew_time\": \"0\", \"actual_weight\": 1}]}", "{\"weight\": [{\"timestamp\": \"x\", \"actual_weight\": 1}, {\"timestamp\": \"25:00:00\", \"actual_weight\": 1}]}"])
    func nothingIsMadeUpFromABadGraph(_ s: String) { #expect(BeanconquerorFolder.recording(text(s)) == nil) }

    @Test func otherReadingsAreCounted() throws {
        #expect(try #require(BeanconquerorFolder.recording(text(Self.graph(more: ", \"customMetrics\": {\"x\": []}")))).hasMore)
        #expect(try !#require(BeanconquerorFolder.recording(text(Self.graph()))).hasMore)
    }

    @Test func aDamagedListIsSaid() throws {
        #expect(!Importer.plan(try Zip.make([("Beanconqueror.zip", text("PK\u{3}\u{4}nothing"))]), into: Parcel()).canImport)
        // The older list beside it still counts.
        #expect(Importer.plan(try Zip.make([("Beanconqueror.zip", text("PK\u{3}\u{4}nothing")), ("Beanconqueror.json", text(Export.file([Self.shot])))]), into: Parcel()).canImport)
    }

    /// Several hundred graphs, as someone with a long history has.
    @Test func manyGraphsAreReadQuickly() throws {
        let graph = text(Self.graph(seconds: 35)), n = 300
        let brews = (1000..<1000 + n).map { Export.brew($0, "\"grind_weight\": 18, \"brew_time\": 35, \"flow_profile\": \"brews/\(Export.id($0))_flow_profile.json\"") }
        let zip = try Zip.make([("Beanconqueror.zip", try Self.list(brews))] + (1000..<1000 + n).map { ("brews/\(Export.id($0))_flow_profile.json", graph) })
        let start = Date.now, plan = Importer.plan(zip, into: Parcel())
        #expect(plan.entries.count { $0.hasRecording } == n)
        print("\(n) graphs of \(graph.count / 1000) KB:", Date.now.timeIntervalSince(start), "s")
        #expect(Date.now.timeIntervalSince(start) < 40)
    }
}
