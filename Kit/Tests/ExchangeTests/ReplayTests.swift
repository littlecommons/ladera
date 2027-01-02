import Brewing
import Foundation
import Model
import Storage
import Testing
@testable import Exchange

/// Playing a brew back leaves the library as it was, and what the old replay left behind can be taken away again.
@Suite struct ReplayTests {
    let url = FileManager.default.temporaryDirectory.appending(path: "replay-\(UUID().uuidString)").appending(path: "library.sqlite")

    /// A bag with one brew from it, and everything that hangs on that.
    private func fill() async throws -> (Store, Coffee, Brew, Recording) {
        var c = Coffee(name: "Test Lot"), b = Brew(), r = Recording()
        c.bags = [Bag(roasted: Day(.now), grams: 250)]
        b.method = .espresso; b.dose = 18; b.duration = 30; b.coffee = BrewCoffee(c, bag: c.bags[0]); b.started = .now.addingTimeInterval(-3600)
        for i in 0...300 { let t = Double(i) / 10; r.weight.append(.init(t: t, grams: max(t - 9, 0) * 2)); r.pressure.append(.init(t: t, bar: min(t / 3, 2.2))) }
        c.recordBrew(b.id, grams: 18, bag: c.bags[0].id, container: nil)
        let s = try Store(url: url)
        try await s.apply([.save(c), .save(b), .save(r, for: b.id), .putFact("note", Data("x".utf8))])
        return (s, c, b, r)
    }
    /// Every row of every table, as it lies on the disk.
    private func rows(_ s: Store) async throws -> [Data] {
        let coffees = try await s.all(Coffee.self).items, brews = try await s.all(Brew.self).items
        var out = try coffees.map { try JSON.encoder().encode($0) } + brews.map { try JSON.encoder().encode($0) }
        for kind in ItemKind.allCases { out.append(Data("\(kind) \(try await count(s, kind))".utf8)) }
        for id in try await s.recordingIDs().sorted(by: { $0.uuidString < $1.uuidString }) { out.append(Data(id.uuidString.utf8)); if let d = try await s.recordingData(id) { out.append(d) } }
        out += try await s.pictureIDs().map { Data($0.uuidString.utf8) }.sorted { $0.lexicographicallyPrecedes($1) }
        out += try await s.facts("").sorted { $0.key < $1.key }.flatMap { [Data($0.key.utf8), $0.value] }
        return out
    }
    private func count(_ s: Store, _ kind: ItemKind) async throws -> Int {
        switch kind {
        case .recipe: try await s.all(Recipe.self).items.count
        case .brew: try await s.all(Brew.self).items.count
        case .coffee: try await s.all(Coffee.self).items.count
        case .accessory: try await s.all(Accessory.self).items.count
        default: 0
        }
    }

    @Test func `playing a brew from its beginning to its end changes nothing in the library`() async throws {
        let (s, _, b, _) = try await fill(), before = try await rows(s)
        let mine = try #require(try await s.item(Brew.self, b.id)), readings = try #require(try await s.recording(for: b.id))
        let p = try #require(Playback(mine, readings))
        var last: Playback.Moment?
        for t in stride(from: 0, through: p.length, by: 0.1) { last = p.moment(at: t) }
        // Dragged back and forth as well.
        for t in [3.0, 25, 0, 30] { _ = p.moment(at: t) }
        #expect(last?.grams != nil && last?.bar != nil)
        #expect(try await rows(s) == before)
        #expect(try await s.all(Coffee.self).items[0].bags[0].uses.count == 1)
    }

    @Test(arguments: [false, true]) func `a brew left behind by a replay goes, and the coffee is as it was`(usedCoffee: Bool) async throws {
        let (s, c, b, r) = try await fill(), before = try await rows(s), left = c.bags[0].loose
        var false_ = b; false_.id = UUID(); false_.simulated = true; false_.devices = [BrewDevice(name: "simulated scale", model: "simulated")]; false_.started = .now
        var coffee = c
        // The app never took coffee for one. If anything did, it has to come back all the same.
        if usedCoffee { coffee.recordBrew(false_.id, grams: 18, bag: c.bags[0].id, container: nil) }
        try await s.apply([.save(false_), .save(r, for: false_.id), .save(coffee)])
        let library = Parcel.of(coffees: [coffee], brews: [false_, b])
        let pair = try #require(Replays.likely(in: library.brews).first)
        #expect(pair.replay.id == false_.id && pair.original.id == b.id && Replays.isSame(r, as: r))
        #expect(Removal.returnable([false_], in: library) == (usedCoffee ? 18 : 0))
        try await s.apply(Removal.changes(deleting: [false_], givingBack: true, in: library))
        #expect(try await rows(s) == before)
        #expect(try await s.item(Coffee.self, c.id)?.bags[0].loose == left)
    }

    @Test func `deleting a real brew gives its coffee back when asked, and only its own`() async throws {
        let (_, c, b, _) = try await fill()
        var coffee = c; let other = UUID(); coffee.recordBrew(other, grams: 15, bag: c.bags[0].id, container: nil)
        let library = Parcel.of(coffees: [coffee], brews: [b])
        #expect(Removal.returnable([b], in: library) == 18)
        let back = Removal.changes(deleting: [b], givingBack: true, in: library).compactMap { if case .put(.coffee, _, let d) = $0 { try? JSON.decoder().decode(Coffee.self, from: d) } else { nil } }
        #expect(back.count == 1 && back[0].bags[0].uses.map(\.brew) == [other])
        #expect(!Removal.changes(deleting: [b], givingBack: false, in: library).contains { if case .put = $0 { true } else { false } })
    }
}
private extension Parcel { static func of(coffees: [Coffee], brews: [Brew]) -> Parcel { var p = Parcel(); p.coffees = coffees; p.brews = brews; return p } }
