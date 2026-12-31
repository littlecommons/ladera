@testable import Exchange
import Brewing
import Foundation
import Model
import Storage
import Testing

/// The copy that is made by itself, and getting everything back from it.
@Suite struct Copies {
    static func made(_ name: String, items: Int = 20, size: Int = 1000, at: Date = .now) -> Backup.Made { .init(name: name, at: at, size: size, items: items) }
    static let day = Day(year: 2026, month: 12, day: 30)

    private func filled() async throws -> Store {
        let store = try FromBeanconquerorsFolder.fresh()
        for n in 0..<4 {
            var c = Coffee(name: "made up \(n)"); c.pictures = [Picture(frame: .init(x: 0.1, y: 0.2, side: 0.5))]
            var b = Brew(); b.duration = 30; b.finalWeight = 36.5; b.coffee = BrewCoffee(c, bag: nil, container: nil, on: Self.day)
            var r = Recording(); for i in 0..<50 { r.weight.append(.init(t: Double(i) / 10, grams: Double(i) / 3)) }; r.pressure = [.init(t: 1, bar: 8.75)]; r.offsets = [.init(0, 1.5)]
            try await store.apply([.save(c), .putPicture(c.pictures[0].id, Pictures.prepare(picture(300 + n))!), .save(b)] + (n == 0 ? [] : [.save(r, for: b.id)]))
        }
        return store
    }
    private func copy(_ store: Store) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).zip"); defer { try? FileManager.default.removeItem(at: url) }
        try await Backup.write(try await FromBeanconquerorsFolder.library(store), to: url, recording: { try await store.recordingData($0) }, picture: { try await store.picture($0) })
        return try Data(contentsOf: url)
    }

    /// Read whole or a picture at a time, the same comes back.
    @Test(arguments: [Int.max, 0]) func everythingComesBack(_ small: Int) async throws {
        let store = try await filled(), file = try await copy(store), new = try FromBeanconquerorsFolder.fresh()
        let plan = Importer.plan(file, into: Parcel(), small: small)
        #expect(plan.problems.isEmpty); #expect(plan.issues.isEmpty); #expect(plan.entries.count == 8); #expect(plan.chosenPhotos.count == (small == 0 ? 4 : 0))
        try await FromBeanconquerorsFolder.bring(plan, to: new)
        let a = try await FromBeanconquerorsFolder.library(store), b = try await FromBeanconquerorsFolder.library(new)
        #expect(a.coffees.sorted { $0.name < $1.name } == b.coffees.sorted { $0.name < $1.name }); #expect(Set(a.brews) == Set(b.brews))
        for brew in a.brews { #expect(try await store.recording(for: brew.id) == new.recording(for: brew.id)) }
        for id in try await store.pictureIDs() { #expect(try await new.picture(id) == store.picture(id)) }
        #expect(try await new.recordingIDs().count == 3)
        // Nothing to do when it is all here.
        #expect(!Importer.plan(file, into: b, small: small).canImport)
    }

    @Test func aMissingPictureIsCounted() async throws {
        let store = try await filled(); try await store.apply([.deletePicture(try #require(await store.pictureIDs().first))])
        let plan = Importer.plan(try await copy(store), into: Parcel())
        #expect(plan.issues.map(\.text) == ["1 picture was left out when it was made"]); #expect(plan.entries.count == 8)
    }

    @Test func anEmptyLibraryIsStillAFile() async throws {
        #expect(!Importer.plan(try await copy(try FromBeanconquerorsFolder.fresh()), into: Parcel()).canImport)
    }

    @Test func onlyWhenSomethingChanged() {
        let now = Date.now, last = Self.made("a", at: now - 600)
        #expect(Backup.isDue(changed: nil, last: nil)); #expect(!Backup.isDue(changed: nil, last: last)); #expect(!Backup.isDue(changed: now - 900, last: last)); #expect(Backup.isDue(changed: now - 5, last: last))
        let large = Self.made("a", size: 200_000_000, at: now - 600)
        #expect(!Backup.isDue(changed: now - 5, last: large)); #expect(Backup.isDue(changed: now - 5, last: Self.made("a", size: 200_000_000, at: now - 90_000)))
    }

    @Test func oneADayAndTheLastThree() {
        func next(_ made: [String], _ there: [String], items: Int = 20) -> (name: String, old: [String]) { Backup.next("ladera", on: "iPhone", day: Self.day, items: items, made: made.map { Self.made($0) }, there: Set(there)) }
        let today = "ladera iPhone 2026-12-30.zip"
        #expect(next([], []) == (today, []))
        #expect(next(["1", "2", today], ["1", "2", today]) == (today, []))
        #expect(next(["1", "2", "3"], ["1", "2", "3"]) == (today, ["1"]))
        #expect(next(["1", "2", "3", "4"], []).old == ["1", "2"])
        // Someone else's file of the same name stays, for example from another phone.
        #expect(next(["1"], [today]) == ("ladera iPhone 2026-12-30 2.zip", []))
        // Suddenly nearly empty: the good copies stay.
        #expect(next(["1", "2", today], ["1", "2", today], items: 3) == ("ladera iPhone 2026-12-30 2.zip", []))
        #expect(next(["1", "2", "3"], [], items: 3).old == [])
        // And the one after that goes over the nearly empty one, not over the good one.
        #expect(next(["1", today, "ladera iPhone 2026-12-30 2.zip"], ["1", today, "ladera iPhone 2026-12-30 2.zip"]).name == "ladera iPhone 2026-12-30 2.zip")
    }
}
