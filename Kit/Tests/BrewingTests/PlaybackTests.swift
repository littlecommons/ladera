import Foundation
import Model
import Simulation
import Testing
@testable import Brewing

@Suite struct PlaybackTests {
    /// A made-up shot of the sort that looked flat: up to 2.2 bar, and much flow.
    static func soft() -> (Brew, Recording) {
        var b = Brew(), r = Recording(); b.method = .turbo; b.duration = 30; b.dose = 15
        b.devices = [BrewDevice(name: "TIMEMORE_Dot", model: "Timemore Black Mirror DOT", firmware: "v1.0.4"), BrewDevice(name: "BOOKOO_EM 123456", model: "BOOKOO Espresso Monitor")]
        b.events = [BrewEvent(.step, at: 0, step: 0), BrewEvent(.step, at: 12, step: 1)]
        for i in 0...300 { let t = Double(i) / 10; r.weight.append(.init(t: t + 0.03, grams: max(t - 10, 0) * 3 + Double(i % 7) / 100)); r.pressure.append(.init(t: t, bar: min(t / 8, 2.2))) }
        return (b, r)
    }
    /// What "replay" left behind until build 11.
    static func replay(of b: Brew, _ r: Recording) -> (Brew, Recording) {
        var c = b, s = r; c.id = UUID(); c.simulated = true; c.started = b.started + 600
        c.devices = [BrewDevice(name: "simulated scale", model: "simulated")]
        s.pressure.removeLast(); s.offsets = [.init(0.1, 0.02)]
        return (c, s)
    }

    @Test func `it says what was measured at a moment`() throws {
        let (b, r) = Self.soft(), p = try #require(Playback(b, r)), m = p.moment(at: 20)
        #expect(p.length == 30)
        #expect(try abs(#require(m.grams) - 30) < 0.5 && abs(#require(m.flow) - 3) < 0.2 && abs(#require(m.bar) - 2.2) < 0.01)
        #expect(m.step == 1 && p.moment(at: 5).step == 0 && p.moment(at: 5).grams! < 0.2)
        // Before and after there is only the first and the last moment.
        #expect(p.moment(at: -3) == p.moment(at: 0) && p.moment(at: 99) == p.moment(at: 30))
        #expect(Playback(b, Recording()) == nil)
    }

    @Test func `a hole stays a hole, and a hand on the brewer is said`() throws {
        var (b, r) = Self.soft(); b.excluded = [Exclusion(from: 14, to: 18, reason: .handsOn)]
        r.pressure.removeAll { $0.t > 14 && $0.t < 18 }
        let p = try #require(Playback(b, r)), m = p.moment(at: 16)
        #expect(m.grams == nil && m.flow == nil && m.bar == nil && m.isHandsOn)
        #expect(p.moment(at: 20).grams != nil && !p.moment(at: 20).isHandsOn)
    }

    @Test func `it counts from a moved beginning`() throws {
        var (b, r) = Self.soft(); b.move(begin: 4, end: 24, in: r)
        let p = try #require(Playback(b, r))
        #expect(p.length == 20 && abs(p.moment(at: 1).bar! - 5.0 / 8) < 0.02)
    }

    @Test func `a brew that a replay left behind is recognised, and nothing else`() throws {
        let (b, r) = Self.soft(), (c, s) = Self.replay(of: b, r)
        #expect(Replays.likely(in: [c, b]).map { $0.replay.id } == [c.id] && Replays.isSame(s, as: r))
        // A real brew is never one, however alike.
        var real = c; real.simulated = false
        #expect(Replays.likely(in: [real, b]).isEmpty)
        // A simulated brew of its own has other readings.
        var other = s; other.weight[100].grams += 0.01
        #expect(!Replays.isSame(other, as: r))
        other = s; other.weight = Array(s.weight.prefix(40)); #expect(!Replays.isSame(other, as: r))
        #expect(!Replays.isSame(Recording(), as: r) && !Replays.isSame(s, as: Recording()))
        // Nothing but zeros can be the same by chance.
        var still = Recording(); still.weight = (0..<100).map { .init(t: Double($0) / 10, grams: 0) }
        #expect(!Replays.isSame(still, as: still))
    }

    @Test func `two simulated brews of one recipe aren't taken for a replay`() {
        let recipe = Recipe.starter(.espresso)
        let a = Rehearsal.perform(recipe, seed: 3).run.recording, b = Rehearsal.perform(recipe, seed: 4).run.recording
        #expect(Replays.isSame(a, as: a) && !Replays.isSame(b, as: a))
    }

    @Test func `made with says it like a person, without what says nothing`() {
        var (b, _) = Self.soft(); var c = BrewCoffee(name: "Test Lot"); c.daysSinceRoast = 41; c.daysFrozen = 0; b.coffee = c
        b.grinder = Grinder(name: "Test Mill, 83mm flat burrs"); b.grinder?.burrs = "83mm Flat"; b.setup.grind = "14"; b.setup.slowFeeding = SlowFeeding(setting: "1.0")
        let g = MadeWith.groups(b), all = g.flatMap(\.facts)
        #expect(g.map(\.name) == ["beans", "grind", "measured by"])
        #expect(all.map(\.name) == ["coffee", "roasted", "dose", "grinder", "grind", "slow feeding", "devices"])
        #expect(all.map(\.value) == ["Test Lot", "41 days before", "15 g", "Test Mill, 83mm flat burrs", "14", "at 1.0", "Timemore Black Mirror DOT and BOOKOO Espresso Monitor"])
        b.devices = [BrewDevice(name: "my kitchen scale", model: "BOOKOO Themis Ultra")]; b.coffee?.daysFrozen = 1; b.grinder?.burrs = "SSP"
        #expect(MadeWith.groups(b).flatMap(\.facts).filter { ["burrs", "devices", "in the freezer"].contains($0.name) }.map(\.value) == ["one day", "SSP", "my kitchen scale"])
    }

    @Test func `days in the freezer are compared only when there were any`() {
        var (a, _) = Self.soft(), c = BrewCoffee(name: "x"); c.daysFrozen = 0; a.coffee = c
        var b = a; #expect(!Comparison.rows([a, b]).contains { $0.name == "days in the freezer" })
        b.coffee?.daysFrozen = 9; #expect(Comparison.rows([a, b]).first { $0.name == "days in the freezer" }?.values == ["0", "9"])
    }
}
