import Foundation
import Testing
@testable import Storage
import Model

struct StoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "store-\(UUID().uuidString)")
    var url: URL { folder.appending(path: "lab.sqlite") }

    @Test func `items survive closing and opening, at full precision`() async throws {
        var rec = Recording(); rec.weight = [.init(t: 0.1234567891, grams: 101.30000000001, flow: 4.87, deviceTime: 1.5)]; rec.offsets = [.init(0, 412.7)]
        let brew = Brew(), coffee = Seeds.coffees[0]
        do { let s = try Store(url: url); try await s.apply([.save(coffee), .save(brew), .save(rec, for: brew.id)]) }
        let s = try Store(url: url)
        #expect(try await s.item(Coffee.self, coffee.id)?.roasterNotes == coffee.roasterNotes)
        #expect(try await s.recording(for: brew.id) == rec)
    }

    @Test func `every change can be undone`() async throws {
        let s = try Store(url: url)
        var coffee = Seeds.coffees[0]; let picture = UUID()
        try await s.apply([.save(coffee), .putPicture(picture, Data([1, 2]))])
        let before = try await s.item(Coffee.self, coffee.id)
        coffee.name = "other"
        let undo = try await s.apply([.save(coffee), .remove(coffee), .deletePicture(picture), .save(Seeds.recipes[0])])
        #expect(try await s.item(Coffee.self, coffee.id) == nil)
        try await s.apply(undo)
        #expect(try await s.item(Coffee.self, coffee.id) == before)
        #expect(try await s.picture(picture) == Data([1, 2]))
        #expect(try await s.all(Recipe.self).items.isEmpty)
    }

    @Test func `accessories written in words become things of their own, and nothing else changes`() async throws {
        var g = Seeds.grinders[0], m = Seeds.brewers[1]; g.slowFeeder = "CremaLoop"; m.accessories = ["puck screen"]; m.abilities = nil
        var brew = Brew(); brew.grinder = g; let recipe = Seeds.recipes[0]
        do { let old = try Store(url: url, migrations: Array(Store.migrations.prefix(3))); try await old.apply([.save(g), .save(m), .save(brew), .save(recipe), .save(Seeds.grinders[2])]) }
        let s = try Store(url: url), made = try await s.all(Accessory.self).items
        #expect(Set(made.map(\.name)) == ["CremaLoop", "puck screen"] && made.allSatisfy { $0.goesWith.count == 1 })
        #expect(try await s.item(Grinder.self, g.id)?.slowFeeder == nil)
        #expect(try await s.item(Brew.self, brew.id)?.grinder?.slowFeeder == "CremaLoop")
        #expect(try await s.item(Recipe.self, recipe.id)?.steps == recipe.steps)
        #expect(try await s.all(Grinder.self).items.count == 2)
    }

    /// Real files from phones, when they are there. They are copied first and never written to.
    @Test func `copies of real libraries open with everything in them`() async throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../build").standardizedFileURL
        let files = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("phone-") }.map { $0.appending(path: "library.sqlite") }.filter { FileManager.default.fileExists(atPath: $0.path) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for f in files {
            let copy = folder.appending(path: "\(UUID()).sqlite"); try FileManager.default.copyItem(at: f, to: copy)
            func rows() throws -> [String: Data] { let db = try Database(path: copy.path); return Dictionary(uniqueKeysWithValues: try db.run("SELECT kind || id, json FROM items") { (Database.text($0, 0), Database.blob($0, 1)) }) }
            let before = try rows()
            let s = try Store(url: copy)
            #expect(try await s.all(Recipe.self).unreadable + s.all(Brew.self).unreadable + s.all(Coffee.self).unreadable + s.all(Brewer.self).unreadable + s.all(Grinder.self).unreadable == 0)
            let after = try rows()
            for (key, json) in before where !key.hasPrefix("grinder") && !key.hasPrefix("brewer") { #expect(after[key] == json) }
            #expect(before.keys.allSatisfy { after[$0] != nil })
            // Reading and writing again loses nothing.
            for r in try await s.all(Recipe.self).items { #expect(try JSON.encoder().encode(r) == before["recipe" + r.id.uuidString]) }
        }
    }

    @Test func `a store from the first version is upgraded, with a copy kept`() async throws {
        let coffee = Seeds.coffees[1]
        do { let old = try Store(url: url, migrations: Array(Store.migrations.prefix(1))); try await old.apply([.save(coffee)]) }
        let s = try Store(url: url)
        #expect(try await s.item(Coffee.self, coffee.id)?.name == coffee.name)
        try await s.apply([.putPicture(UUID(), Data([9]))])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("before-") })
    }

    @Test func `a failed upgrade changes nothing`() async throws {
        do { _ = try Store(url: url, migrations: Array(Store.migrations.prefix(2))) }
        #expect(throws: StorageError.self) { try Store(url: url, migrations: Store.migrations.prefix(2) + [{ db in try db.run("DROP TABLE items"); try db.run("nonsense") }]) }
        let s = try Store(url: url)
        #expect(try await s.all(Coffee.self).items.isEmpty)
    }

    @Test func `a store from a newer app is left alone`() throws {
        do { _ = try Store(url: url, migrations: Store.migrations + [{ _ in }]) }
        #expect(throws: StorageError.madeByNewerVersion) { try Store(url: url) }
    }

    @Test func `documents from an older app, without newer fields, still open`() async throws {
        let s = try Store(url: url), id = UUID()
        try await s.apply([.put(.coffee, id, Data(#"{"id":"\#(id)","name":"old","created":"2026-01-01T10:00:00Z","updated":"2026-01-01T10:00:00.250Z","somethingRemoved":3}"#.utf8)), .put(.coffee, UUID(), Data("{}".utf8))])
        let all = try await s.all(Coffee.self)
        #expect(all.items.map(\.name) == ["old"] && all.unreadable == 1)
    }

    @Test func `a crash in the middle of a brew loses at most the last line`() async throws {
        let journal = Journal(url: folder.appending(path: "brew.jsonl"))
        var brew = Brew(); brew.dose = 15; brew.recipe = Seeds.recipes[0]
        let writer = try JournalWriter(journal, brew: brew)
        await writer.append([.offset(.init(0, 400)), .weight(.init(t: 1, grams: 405)), .pressure(.init(t: 1.1, bar: 2)), .event(.init(.step, at: 1.2, step: 1)), .exclusion(.init(from: 1, to: 2, reason: .handsOn)), .weight(.init(t: 2, grams: 410))])
        await writer.flush()
        let handle = try FileHandle(forWritingTo: journal.url); try handle.seekToEnd(); try handle.write(contentsOf: Data(#"{"weight":{"_0":{"t":3,"gr"#.utf8))
        let draft = try #require(journal.recover())
        #expect(draft.recording.weight.count == 2 && draft.recording.pressure.count == 1 && draft.brew.events.count == 1 && draft.brew.excluded.count == 1)
        #expect(draft.brew.duration == 2 && draft.brew.recipe?.steps.count == 8 && draft.recording.offsets.first?.value == 400)
        journal.discard(); #expect(journal.recover() == nil)
    }
}
