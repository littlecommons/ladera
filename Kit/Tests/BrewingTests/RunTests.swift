import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

let threePours = Seeds.recipes[0]

func soup() -> Recipe {
    var r = Recipe(name: "soup", method: .soup, dose: 18); r.yield = 45; r.temperature = 92; r.time = Span(30, 50)
    var a = Step(.stage, name: "fill", duration: 6); a.pressure = Curve([.init(0, 0.5), .init(6, 2)]); a.lever = "slowly down"
    var b = Step(.stage, name: "soak"); b.pressure = .constant(2); b.advance = .firstDrip
    var c = Step(.stage, name: "press", duration: 6); c.pressure = Curve([.init(0, 2), .init(6, 6)])
    var d = Step(.stage, name: "ease off", target: 45); d.pressure = Curve(along: .yield, [.init(10, 6), .init(45, 3)]); d.advance = .weight
    r.steps = [a, b, c, d]; return r
}

struct WholeBrewTests {
    @Test func `a whole pour-over is followed without touching anything`() throws {
        let r = Rehearsal.perform(threePours)
        #expect(r.run.phase == .finished)
        #expect(r.run.events.filter { $0.kind == .step }.compactMap(\.step) == Array(0..<8))
        let final = try #require(r.run.tracker.total)
        #expect(abs(final - 240) < 4, "ended at \(final)")
        #expect((140...175).contains(r.run.duration), "took \(r.run.duration)")
        let kinds = r.cues.map(\.cue)
        #expect(kinds.filter { if case .pour = $0 { true } else { false } }.count == 3)
        #expect(kinds.filter { $0 == .stopPouring }.count == 3)
        #expect(kinds.contains(.handsOn(.swirl, .moderate)) && kinds.contains(.handsOn(.swirl, .gentle)))
        #expect(kinds.contains(.tooFast) && kinds.contains(.tooSlow) && kinds.last == .finished)
        #expect(!kinds.contains(.lifted))
    }

    @Test func `the brew begins with the first water, not when the phone notices`() throws {
        let r = Rehearsal.perform(threePours)
        let first = try #require(r.run.recording.weight.first)
        #expect(first.t >= 0 && first.t < 0.2 && abs(first.grams - 412.6) < 1.5)
        #expect(abs(r.run.recording.offset(at: 0) - 412.6) < 0.3)
    }

    @Test func `a swirl leaves no spike in the total or the flow`() {
        let r = Rehearsal.perform(threePours)
        #expect(r.run.excluded.filter { $0.reason == .handsOn }.count == 2 && r.run.excluded.filter { $0.reason == .settling }.count == 2)
        for g in r.guides where g.clock > 0 { #expect((g.total ?? 0) > -1 && (g.total ?? 0) < 245 && abs(g.flow ?? 0) < 12, "at \(g.clock)") }
        // The raw readings are all still there, pulled down by the hand.
        #expect(r.run.recording.weight.contains { $0.t > 10 && $0.t < 16 && $0.grams < 380 })
    }

    @Test func `lifting the dripper by surprise does not ruin the brew`() {
        var habits = Barista.Habits(); habits.liftsAt = 25
        let r = Rehearsal.perform(threePours, habits: habits)
        #expect(r.run.events.contains { $0.kind == .lifted } && r.run.events.contains { $0.kind == .returned })
        #expect(r.run.excluded.contains { $0.reason == .lifted && abs($0.from - 25) < 0.6 && $0.to < 29 })
        #expect(abs((r.run.tracker.total ?? 0) - 240) < 4)
        #expect((140...175).contains(r.run.duration))
    }

    @Test(arguments: [24.0, 47.0, 75.0]) func `hands on by choice ends when the weight is back`(when: Double) {
        var pressed = false
        let r = Rehearsal.perform(threePours) { run, t, g in
            if !pressed, run.phase == .running, run.clock > when { pressed = true; run.beginHandsOn(.stir, at: t) }
            return g
        }
        #expect(r.run.events.filter { $0.kind == .handsOnStart }.count == 1 && r.run.events.filter { $0.kind == .handsOnEnd }.count == 1)
        let end = r.run.events.first { $0.kind == .handsOnEnd }?.at ?? 0
        #expect(end > when + 2.5 && end < when + 7, "ended at \(end)")
        #expect(abs((r.run.tracker.total ?? 0) - 240) < 12)
    }

    @Test func `a knock on the scale is not water`() {
        let r = Rehearsal.perform(threePours) { run, _, g in run.clock > 28 && run.clock < 28.6 ? g + 60 : g }
        #expect(r.run.excluded.contains { $0.reason == .bump })
        #expect(r.guides.filter { $0.moment != .ready }.allSatisfy { ($0.total ?? 0) < 245 && ($0.flow ?? 0) < 12 })
    }

    @Test func `losing the scale never invents weight, and the clock goes on`() {
        let r = Rehearsal.perform(threePours) { run, _, g in run.clock > 20 && run.clock < 34 ? nil : g }
        let blind = r.guides.filter { $0.clock > 22.5 && $0.clock < 33 }
        #expect(!blind.isEmpty && blind.allSatisfy { !$0.scaleIsFresh && $0.flow == nil })
        #expect(!r.run.recording.weight.contains { $0.t > 20.2 && $0.t < 33.9 })
        #expect(r.run.events.contains { $0.kind == .scaleLost } && r.run.events.contains { $0.kind == .scaleBack })
        #expect(abs((r.run.tracker.total ?? 0) - 240) < 4)
    }

    @Test func `without a scale the clock leads, and nothing is made up`() {
        let r = Rehearsal.perform(threePours, scale: false, limit: 120)
        #expect(r.guides.allSatisfy { $0.total == nil && $0.flow == nil && $0.pace == nil })
        let starts = r.run.events.filter { $0.kind == .step }.map(\.at)
        #expect(zip(starts, [0, 10, 15, 40, 60, 70, 88, 93]).allSatisfy { abs($0 - $1) < 0.3 } && starts.count == 8, "\(starts)")
        #expect(r.run.result(into: Brew()).finalWeight == nil)
    }

    @Test func `a shot follows time, first drip and beverage weight`() throws {
        let r = Rehearsal.perform(soup())
        #expect(r.run.phase == .finished)
        #expect(r.run.events.filter { $0.kind == .step }.count == 4)
        #expect(r.run.events.contains { $0.kind == .firstDrip } && r.cues.contains { $0.cue == .yieldReached })
        #expect(abs((r.run.tracker.total ?? 0) - 45) < 5, "\(r.run.tracker.total ?? 0)")
        #expect(r.run.recording.pressure.count > 200)
        let easing = try #require(r.guides.last { $0.index == 3 && $0.moment == .stage })
        #expect(easing.pressureTarget! < 4 && easing.pressureTarget! >= 3)
    }

    @Test func `the target ahead goes through later stages`() {
        let run = BrewRun(recipe: soup(), usesScale: true, usesPressure: true)
        #expect(run.pressureTarget(ahead: 0) == 0.5 && run.pressureTarget(ahead: 3) == 1.25)
        // The soak ends at the first drip, and nobody knows when that is: the picture ahead stays flat.
        #expect(run.pressureTarget(ahead: 9) == 2)
        var timed = soup(); timed.steps[1].duration = 4; timed.steps[1].advance = .time
        #expect(BrewRun(recipe: timed, usesScale: true, usesPressure: true).pressureTarget(ahead: 13) == 4)
    }

    @Test func `brewing without a recipe still records`() {
        var habits = Barista.Habits(); habits.drifts = false
        let r = Rehearsal.perform(nil, method: .pourOver, habits: habits, limit: 20)
        #expect(r.run.phase == .running && r.guides.last?.moment == .free && r.run.recording.weight.count > 100)
    }

    @Test func `steps can be skipped, and an early end taken back`() {
        var run = BrewRun(recipe: threePours, usesScale: false, usesPressure: false)
        run.start(at: 100); run.next(at: 102); run.next(at: 103)
        #expect(run.guide.index == 2 && run.events.filter { $0.kind == .skipped }.count == 2)
        run.finish(at: 110); #expect(run.phase == .finished && run.duration == 10)
        run.keepGoing(); #expect(run.phase == .running && !run.events.contains { $0.kind == .finished })
    }

    @Test func `putting things on the scale before the brew doesn't start it`() {
        var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false)
        run.weight(0, at: 0); run.getReady(at: 0)
        for i in 1..<60 { let t = Double(i) / 10; run.weight(t < 2 ? 0 : t < 4 ? 250 : 412, at: t) }
        #expect(run.phase == .ready)
        for i in 60..<90 { let t = Double(i) / 10; run.weight(412 + max(0, t - 7) * 5, at: t) }
        #expect(run.phase == .running && abs(run.tracker.offset - 412) < 0.5, "\(run.tracker.offset)")
    }

    @Test func `duplicated, late and broken readings are left out`() {
        var t = WeightTracker(); t.begin(offset: 0, at: 0)
        let taken = [t.receive(10, deviceTime: 1, at: 1), t.receive(10, deviceTime: 1, at: 1.005), t.receive(11, at: 0.9), t.receive(.nan, at: 2), t.receive(10, deviceTime: 1, at: 1.1)]
        #expect(taken == [true, false, false, false, true])
        #expect(t.duplicates == 2)
    }

    @Test func `flow is the slope of the last second`() {
        var m = FlowMeter(), f: Double?
        for i in 0..<30 { f = m.add(Double(i) * 0.5, at: Double(i) / 10) }
        #expect(abs(f! - 5) < 0.0001)
        let afterGap = m.add(100, at: 9)
        #expect(afterGap == nil)
    }

    @Test(arguments: 1...12) func `many different hands all get through`(seed: Int) {
        var habits = Barista.Habits(); habits.hand = 0.6 + Double(seed) * 0.08; habits.wobble = 0.8; habits.delay = Double(seed) * 0.12
        let r = Rehearsal.perform(Seeds.recipes[seed % 2], habits: habits, seed: UInt64(seed) * 977)
        #expect(r.run.phase == .finished && abs((r.run.tracker.total ?? 0) - 240) < 6, "\(r.run.tracker.total ?? 0) in \(r.run.duration)")
        #expect(r.run.excluded.allSatisfy { $0.to > $0.from && $0.to - $0.from < 12 })
    }

    @Test func `the lines written during a brew rebuild it`() {
        let r = Rehearsal.perform(threePours)
        var rec = Recording(), events: [BrewEvent] = [], excluded: [Exclusion] = []
        for l in r.lines { switch l { case .weight(let w): rec.weight.append(w); case .pressure(let p): rec.pressure.append(p); case .offset(let o): rec.offsets.append(o); case .event(let e): events.append(e); case .exclusion(let x): excluded.append(x); case .start: break } }
        #expect(rec == r.run.recording && events == r.run.events && excluded == r.run.excluded)
    }
}
