import Foundation
@testable import Glance
import Model
import Testing

struct GlanceTests {
    private func file() -> URL { URL.temporaryDirectory.appending(path: "glance-\(UUID()).json") }

    @Test func `the small copy comes back as it was, and is only written when it changed`() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url) }
        var g = GlanceFile()
        g.next = .init(name: "three clear pours", dose: 15, output: 240, temperature: 98, line: .init([(0, 0), (10, 50), (150, 240)]))
        g.coffees = [.init(id: UUID(), name: "Example Lot", left: 120, full: 250, roasted: Day("2026-12-01"))]
        #expect(try g.write(to: url) && GlanceFile.read(url) == g)
        #expect(try !g.write(to: url))
        g.coffees[0].left = 105
        #expect(try g.write(to: url))
    }

    @Test func `no file, a broken one and a newer one show nothing and stop nothing`() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url) }
        #expect(GlanceFile.read(nil) == nil && GlanceFile.read(url) == nil)
        try Data("{".utf8).write(to: url); #expect(GlanceFile.read(url) == nil)
        try Data(#"{"version":2,"coffees":[]}"#.utf8).write(to: url); #expect(GlanceFile.read(url) == nil)
        // A field this version doesn't know is no reason to show nothing.
        try Data(#"{"version":1,"coffees":[],"moon":"full"}"#.utf8).write(to: url); #expect(GlanceFile.read(url) == GlanceFile())
        #expect(try !GlanceFile().write(to: nil))
    }

    @Test func `days are counted on the day it is shown, without the freezer`() throws {
        var stay = Freeze(from: try #require(Day("2026-12-10"))); stay.to = Day("2026-12-20")
        let b = GlanceFile.Bean(id: UUID(), name: "x", roasted: Day("2026-12-01"), frozen: [stay])
        #expect(try b.age(on: #require(Day("2026-12-05")))?.outside == 4)
        #expect(try b.age(on: #require(Day("2026-12-30")))?.outside == 19)
        #expect(b.part == nil && GlanceFile.Bean(id: UUID(), name: "x", left: 60, full: 240).part == 0.25)
    }

    @Test func `a long line keeps its ends`() {
        let l = GlanceFile.Line((0...2000).map { (Double($0), Double($0)) })
        #expect(l.x.count <= 50 && l.points.first?.x == 0 && l.points.last?.y == 1)
        #expect(GlanceFile.Line([(0, 0), (1, 0)]).isEmpty)
    }

    @Test func `a tap finds its place, and nothing else does`() {
        let id = UUID()
        for l in [GlanceLink.next, .now, .coffees, .coffee(id), .brew(id), .taste(id)] { #expect(GlanceLink(l.url) == l) }
        for bad in ["glance://brew/12", "glance://next/\(id)", "glance://delete/\(id)", "https://next", "file:///next"] { #expect(GlanceLink(URL(string: bad)!) == nil, "\(bad)") }
    }
}

struct PaceTests {
    private let began = Date(timeIntervalSince1970: 1_800_000_000)
    private func now(_ t: Double, _ g: Double?, step: String = "bloom", until: Double? = nil) -> BrewNow {
        var b = BrewNow(began: began.addingTimeInterval(0.01 * sin(t * 50))); b.clock = t; b.grams = g; b.step = step; b.until = until.map { began.addingTimeInterval($0) }
        return b
    }

    @Test(arguments: [(true, 60...70), (false, 14...18)]) func `readings come about once a second away, and seldom in front`(_ isAway: Bool, _ many: ClosedRange<Int>) {
        var p = BrewPace(), sent = 0
        for i in 0..<600 { let t = Double(i) / 10; if p.send(now(t, t * 3), at: t, isAway: isAway) != nil { sent += 1 } }
        #expect(many.contains(sent) || isAway && (55...61).contains(sent), "\(sent)")
    }

    @Test func `a new step is said at once`() {
        var p = BrewPace()
        #expect(p.send(now(0, 10), at: 0, isAway: false) != nil)
        #expect(p.send(now(0.3, 11), at: 0.3, isAway: false) == nil)
        #expect(p.send(now(0.4, 11, step: "wait"), at: 0.4, isAway: false)?.step == "wait")
        var lost = now(0.8, nil, step: "wait"); lost.missing = "the scale is gone"
        #expect(p.send(lost, at: 0.8, isAway: false)?.missing != nil)
    }

    @Test func `a still weight keeps saying that it is there, well before it counts as old`() {
        for isAway in [true, false] {
            var p = BrewPace(), last = 0.0, gap = 0.0
            for i in 0..<600 { let t = Double(i) / 10; if p.send(now(t, 42.0), at: t, isAway: isAway) != nil { gap = max(gap, t - last); last = t } }
            #expect(gap < BrewPace.patience(isAway: isAway) / 1.9, "\(gap)")
        }
    }

    @Test func `the end of a step doesn't wobble`() {
        var p = BrewPace(), ends: Set<Date> = []
        for i in 0..<100 { let t = Double(i) / 10; if let s = p.send(now(t, t, until: 30 + 0.2 * sin(t * 7)), at: t, isAway: true), let u = s.until { ends.insert(u) } }
        #expect(ends.count == 1)
    }

    @Test func `it fits into what the system takes`() throws {
        var b = now(123.4, 1234.5, step: String(repeating: "a long name ", count: 6), until: 40)
        b.word = "press more"; b.next = String(repeating: "x", count: 80); b.ask = .next(12); b.result = .init(dose: 15, output: 240, seconds: 180)
        #expect(try JSONEncoder().encode(b).count < 1500)
    }

    @Test func `moving the moment a reading is good until is no news by itself, and going to sleep is`() {
        var p = BrewPace(), a = now(0, 50); a.good = began.addingTimeInterval(8)
        #expect(p.send(a, at: 0, isAway: true) != nil)
        a.good = began.addingTimeInterval(8.3)
        #expect(p.send(a, at: 0.3, isAway: true) == nil)
        var asleep = now(0.4, nil); asleep.isAsleep = true
        #expect(p.send(asleep, at: 0.4, isAway: true)?.isAsleep == true)
    }

    @Test func `every message moves the moment on before the one before runs out`() {
        for isAway in [true, false] {
            var p = BrewPace(), good = 0.0, holes = 0
            for i in 0..<1200 {
                let t = Double(i) / 10, patience = BrewPace.patience(isAway: isAway)
                var b = now(t, 42.0); b.good = began.addingTimeInterval(t + patience)
                if p.send(b, at: t, isAway: isAway) != nil { good = t + patience }
                if t > good - 3 { holes += 1 }
            }
            #expect(holes == 0)
        }
    }
}
