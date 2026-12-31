import Foundation
import Model
import Testing
@testable import Brewing

@Suite struct FollowingTests {
    /// Three seconds of nothing, then pressure, and coffee from ten seconds on.
    static func shot(first: Double = 3, pressure: Bool = true) -> (Brew, Recording) {
        var b = Brew(), r = Recording(); b.method = .espresso; b.duration = 30
        for i in 0...300 {
            let t = Double(i) / 10
            r.weight.append(Recording.Weight(t: t, grams: max(t - 10, 0) * 2))
            if pressure { r.pressure.append(Recording.Pressure(t: t, bar: t < first ? 0 : min((t - first) * 2, 6))) }
        }
        return (b, r)
    }

    @Test func `both shots begin with their first pressure`() throws {
        let (b, r) = Self.shot(), f = try #require(Followed(b, r))
        #expect(try abs(#require(f.firstPressure) - 3) < 0.25)
        // Before there is any pressure the line waits, and it never goes back before its own beginning.
        #expect(f.later(first: nil, now: 1) == 0)
        #expect(abs(f.later(first: nil, now: 8) - 5) < 0.25)
        #expect(abs(f.later(first: 9, now: 12) - 6) < 0.25)
        #expect(f.later(first: 1, now: 12) < -1.7)
        #expect(f.later(first: nil, now: nil) == 0)
    }

    @Test func `without pressure on either side the lines stand at the start`() throws {
        let (b, r) = Self.shot(pressure: false), f = try #require(Followed(b, r))
        #expect(f.pressure.isEmpty && !f.weight.isEmpty && f.later(first: 4, now: 9) == 0)
        #expect(Followed(b, Recording()) == nil)
    }

    @Test func `a moved beginning and end count, and there are never too many points`() throws {
        var (b, r) = Self.shot(); b.move(begin: 3, end: 25, in: r)
        let f = try #require(Followed(b, r, points: 50))
        #expect(f.length == 22 && f.weight.first!.t >= 0 && f.weight.last!.t <= 22 && f.pressure.last!.t <= 22 && f.weight.count <= 100)
        #expect(try abs(#require(f.firstPressure)) < 0.25)
    }

    @Test func `where nothing counted the line has a hole`() throws {
        var (b, r) = Self.shot(); b.excluded = [Exclusion(from: 15, to: 19, reason: .lifted)]
        r.weight = r.weight.map { $0.t > 15 && $0.t < 19 ? Recording.Weight(t: $0.t, grams: -90) : $0 }
        let f = try #require(Followed(b, r))
        #expect(!f.weight.contains { $0.t > 15.2 && $0.t < 18.8 } && Set(f.weight.map(\.piece)).count > 1 && f.weight.allSatisfy { $0.value >= 0 })
    }
}
