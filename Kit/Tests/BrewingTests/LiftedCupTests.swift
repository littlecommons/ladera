import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

/// A shot started by hand eight seconds early, at low pressure, whose cup was lifted and came back much heavier.
/// Every number here is made up, the recipe too.
struct LiftedCupTests {
    static let base = 500_000.0
    static func recipe() -> Recipe {
        var r = Recipe(name: "short and low", method: .turbo, dose: 17); r.yield = 41; r.time = Span(21, 27)
        var a = Step(.stage, name: "soak", duration: 10); a.pressure = Curve([.init(0, 0), .init(10, 1.8)], tolerance: 0.5); a.advance = .time
        var b = Step(.stage, name: "push", duration: 8); b.pressure = Curve([.init(0, 1.8), .init(8, 5)], tolerance: 0.5); b.advance = .pressure; b.advancePressure = 5
        var c = Step(.stage, name: "ease off", target: 41); c.pressure = Curve(along: .yield, [.init(28, 5), .init(41, 1.8)]); c.advance = .weight
        r.steps = [a, b, c]; return r
    }
    static func between(_ points: [(Double, Double)], _ t: Double) -> Double {
        guard let i = points.firstIndex(where: { $0.0 > t }) else { return points.last!.1 }
        guard i > 0 else { return points[0].1 }
        let (a, x) = points[i - 1], (b, y) = points[i]; return x + (y - x) * (t - a) / (b - a)
    }
    static func cup(_ t: Double) -> Double { between([(0, 0), (13, 0), (17, 3.4), (20, 8), (22, 14), (25, 26), (27, 33), (30, 40), (32.4, 43.4), (33.6, 43.9), (60, 43.7)], t) }
    static func bar(_ t: Double) -> Double { between([(8, 0.15), (10, 0.6), (13, 1), (17, 1.3), (21, 2.9), (25, 4.1), (27, 2.8), (30, 1.6), (31.6, 1.1), (32, 0), (60, 0)], t) }
    /// `heavier` is what the cup gained while it was away, nil when it never came back.
    static func pull(_ recipe: Recipe? = recipe(), lift: Double = 41.5, back: Double = 43.9, heavier: Double? = 140, auto: Automatic = .none, sensor: Bool = true, until end: Double = 47, touch: (inout BrewRun, Double) -> Void = { _, _ in }) -> BrewRun {
        var run = BrewRun(recipe: recipe, method: .turbo, usesScale: true, usesPressure: sensor, auto: auto)
        run.getReady(at: base)
        for i in 1...10 { run.weight(0, at: base + Double(i) * 0.1) }
        run.start(at: base + 1)
        for i in 1...Int(end * 10) {
            let t = Double(i) / 10, there = base + 1 + t
            let g = t < lift ? cup(t) : t < lift + 0.3 ? 11 : t < back ? -88.4 : heavier.map { cup(lift) + $0 } ?? -88.4
            run.weight(g, at: there)
            if sensor, t >= 8 { run.pressure(bar(t), at: there + 0.03) }
            touch(&run, t)
            if run.phase == .finished { break }
        }
        return run
    }
    static func brew(_ run: BrewRun, _ recipe: Recipe? = recipe()) -> Brew { var b = Brew(); b.recipe = recipe; b.dose = 17; return run.result(into: b) }

    @Test(arguments: [140.0, 0, 3, -40, nil]) func `whatever comes back after the cup was lifted is not coffee`(_ heavier: Double?) throws {
        // Touched at the end long after the cup was back, as it happened.
        let run = Self.pull(heavier: heavier) { run, t in if t > 46 { run.finish(at: Self.base + 1 + t) } }
        let b = Self.brew(run), a = Analysis(brew: b, recording: run.recording)
        #expect(run.phase == .finished)
        let weight = try #require(b.finalWeight)
        #expect((43.6...44.1).contains(weight), "\(weight)")
        #expect((32...34).contains(b.duration), "\(b.duration)")
        #expect(try abs(#require(a["ratio"]).value - weight / 17) < 0.01 && a["yield"]?.value == weight)
        #expect(a.stages.allSatisfy { ($0.total ?? 0) < 44.2 && ($0.averageFlow ?? 0) < 5 })
        #expect(try abs(#require(a.stages.last?.total) - weight) < 0.6)
        #expect(a["peakFlow"]!.value < 6)
        // The readings are all still there.
        #expect(run.recording.weight.last!.t > 45.5 && (heavier != 140 || run.recording.weight.last!.grams > 180))
    }

    @Test func `the cup lifted and back in the middle of a shot loses nothing and adds nothing`() {
        // Away for two seconds at 20 s. The coffee of those seconds went elsewhere.
        var run = BrewRun(recipe: nil, method: .espresso, usesScale: true, usesPressure: false, auto: .none); run.getReady(at: 0); run.start(at: 1)
        for i in 1...400 { let t = Double(i) / 10; run.weight(t < 20 ? t * 1.5 : t < 22 ? -90 : 30 + 60 + (t - 22) * 1.5, at: 1 + t) }
        #expect(abs((run.tracker.total ?? 0) - 57) < 1.5, "\(run.tracker.total ?? 0)")
    }

    @Test func `the steps of a low shot go on without a touch`() throws {
        let run = Self.pull()
        let steps = run.events.filter { $0.kind == .step }
        #expect(steps.compactMap(\.step) == [0, 1, 2])
        // The first one counts from the first pressure, not from the button. The second never sees 5 bar and goes on all the same.
        #expect(abs(steps[0].at - 8) < 0.3 && abs(steps[1].at - 18) < 0.4 && steps[2].at > 25 && steps[2].at < 26.5, "\(steps.map(\.at))")
        #expect(!run.events.contains { $0.kind == .skipped })
        #expect(try abs(#require(run.guide.ended) - 32.8) < 1 && run.guide.total! < 44.2)
    }

    @Test func `the shot time goes from the first pressure to the end of the flow`() throws {
        let run = Self.pull { run, t in if t > 41 { run.finish(at: Self.base + 1 + t) } }
        let b = Self.brew(run), a = Analysis(brew: b, recording: run.recording)
        #expect(try (24...25.8).contains(#require(b.shotTime)) && a["shotTime"]?.planned == 24 && a["time"]?.name == "whole time" && a["time"]?.planned == nil)
        #expect(try abs(#require(b.marks?.firstPressure) - 8) < 0.2)
    }

    /// What version 4 wrote down: the lift is marked, but its weight was counted.
    static func saved() -> (Brew, Recording) {
        let run = pull { run, t in if t > 46 { run.finish(at: base + 1 + t) } }
        var b = brew(run), rec = run.recording
        b.marks = nil; b.duration = 44.1; b.finalWeight = 183.8; rec.offsets = [rec.offsets[0]]
        b.excluded = [Exclusion(from: 41.5, to: 44, reason: .lifted)]
        b.events = [BrewEvent(.step, at: 0, step: 0), BrewEvent(.step, at: 18, step: 1), BrewEvent(.lifted, at: 41.5), BrewEvent(.returned, at: 44), BrewEvent(.finished, at: 44.1)]
        return (b, rec)
    }

    @Test func `a brew saved with the wrong weight can be put right`() throws {
        let (old, rec) = Self.saved()
        #expect(try abs(#require(old.weightBeforeLifting(in: rec)) - 43.8) < 0.4)
        let before = Analysis(brew: old, recording: rec)
        #expect(before.stages.allSatisfy { ($0.total ?? 0) < 44.2 } && before.marks?.flowEnd != nil && before["shotTime"] != nil)
        var b = old
        b.move(begin: before.marks?.firstPressure, end: before.marks?.flowEnd, in: rec)
        #expect((24...25.8).contains(b.duration) && abs(b.finalWeight! - 43.7) < 0.6 && b.weightBeforeLifting(in: rec) == nil)
        let a = Analysis(brew: b, recording: rec)
        #expect(a.curve.first!.t >= 7.9 && a.curve.last!.t < 34 && abs(a["time"]!.value - b.duration) < 0.01 && a["shotTime"] == nil)
        #expect(abs(a.stages[0].duration - 10) < 0.4 && abs(a.stages[1].total! - b.finalWeight!) < 0.01)
        #expect(abs(a["ratio"]!.value - b.finalWeight! / 17) < 0.01)
        // And back to what was measured, with every reading where it was.
        b.move(begin: nil, end: nil, in: rec)
        #expect(b.duration == old.duration && b.finalWeight == old.finalWeight && b.marks?.isMoved == false && b.marks?.measured == nil)
    }

    @Test func `the marks are in the file, and an older brew without them is fine`() throws {
        var (b, rec) = Self.saved(); b.move(begin: 8, end: 33, in: rec)
        let again = try JSON.decoder().decode(Brew.self, from: JSON.encoder().encode(b))
        #expect(again.marks == b.marks && again.from == 8 && again.to == 33)
        #expect(Brew().marks == nil && Brew().from == 0)
    }

    @Test func `a good shot has nothing to put right`() {
        let r = Rehearsal.perform(soup()); var b = Brew(); b.recipe = soup(); b = r.run.result(into: b)
        #expect(b.weightBeforeLifting(in: r.run.recording) == nil)
    }
}

/// Every step finds a way on by itself, and nobody is rushed.
struct GoingOnTests {
    static let base = 500_000.0
    @Test func `without the sensor the time of the recipe leads`() {
        // It goes silent at 19 s, in the middle of a stage that waits for a pressure.
        var run = BrewRun(recipe: LiftedCupTests.recipe(), usesScale: true, usesPressure: true, auto: .none); run.getReady(at: 0); run.start(at: 1)
        for i in 1...300 { let t = Double(i) / 10; run.weight(LiftedCupTests.cup(t), at: 1 + t); if t >= 8, t < 19 { run.pressure(LiftedCupTests.bar(t), at: 1.03 + t) } }
        #expect(run.guide.index == 2 && run.events.contains { $0.kind == .pressureLost })
    }

    @Test func `without a device and without a time it goes on after the usual one, and only the last stage asks`() {
        var r = LiftedCupTests.recipe(); r.steps[1].duration = nil; r.steps[2].pressure = nil
        var run = BrewRun(recipe: r, usesScale: false, usesPressure: false, auto: .none); run.start(at: 1)
        for i in 1...240 { run.tick(at: 1 + Double(i) / 10) }
        #expect(run.guide.index == 1 && !run.guide.isDue)
        for i in 241...300 { run.tick(at: 1 + Double(i) / 10) }
        #expect(run.guide.index == 2 && run.guide.isDue && run.takeCues().contains(.due(.stage)))
        #expect(!run.events.contains { $0.kind == .skipped })
    }

    @Test func `a pressure nobody named a time for has a usual limit`() {
        var r = LiftedCupTests.recipe(); r.steps[1].duration = nil; r.steps[2].pressure = nil
        #expect(r.steps[1].limit == 15)
        r.steps[1].longest = 6; #expect(r.steps[1].limit == 6)
        let run = LiftedCupTests.pull(r)
        #expect(run.events.filter { $0.kind == .step }.map { $0.at.rounded() }.last.map { (24...25).contains($0) } == true)
    }

    @Test func `the weight of a stage is a way on too`() {
        var r = LiftedCupTests.recipe(); r.steps[1].duration = 60; r.steps[1].target = 18
        let at = LiftedCupTests.pull(r).events.last { $0.kind == .step }!.at
        #expect(LiftedCupTests.cup(at) > 17.5 && LiftedCupTests.cup(at) < 20)
    }

    @Test func `a slow pour is never left out, and what comes later moves along`() throws {
        var habits = Barista.Habits(); habits.hand = 0.35; habits.drifts = false
        let r = Rehearsal.perform(threePours, habits: habits, limit: 600)
        #expect(r.run.phase == .finished && r.run.events.filter { $0.kind == .step }.compactMap(\.step) == Array(0..<8))
        #expect(!r.run.events.contains { $0.kind == .skipped } && abs((r.run.tracker.total ?? 0) - 240) < 4)
        let plan = threePours.plan(), last = try #require(r.guides.first { $0.index == 5 })
        #expect(last.clock > plan[5].start + 5)
        // It says how much is missing for as long as it takes, and the pour isn't shorter than planned.
        #expect(try #require(last.left) > plan[5].end - plan[5].start - 0.5)
    }

    @Test func `somebody who stops halfway is waited for`() {
        var held = false
        let r = Rehearsal.perform(threePours, limit: 70) { run, _, g in
            // The kettle is empty at 30 g of 50, and nothing comes for a while.
            if run.phase == .running, (run.tracker.total ?? 0) > 30 { held = true }
            return held ? 412.6 + 30 : g
        }
        #expect(r.guides.contains { $0.index == 0 && $0.clock > 18 && abs(($0.remaining ?? 0) - 20) < 2 })
    }

    @Test func `going back starts a step again and keeps the water`() {
        var went = false
        let r = Rehearsal.perform(threePours, limit: 40, auto: Automatic(starts: true)) { run, t, g in
            if !went, run.guide.index == 1 { went = true; run.back(at: t); #expect(run.guide.index == 0) }
            return g
        }
        // Its weight is there already, so it doesn't run off again. It waits for a touch.
        #expect(went && r.run.guide.index == 0 && r.run.guide.isDue && (r.run.guide.total ?? 0) > 45)
        var run = r.run; run.next(at: Self.base + 41)
        #expect(run.guide.index == 1 && !run.events.contains { $0.kind == .skipped })
    }

    @Test func `a stage done twice is one stage afterwards`() {
        var b = Brew(); b.method = .turbo; b.recipe = LiftedCupTests.recipe(); b.duration = 30
        b.events = [(0, 0), (9, 1), (12, 0), (20, 1), (25, 2)].map { BrewEvent(.step, at: $0.0, step: $0.1) }
        #expect(b.stepsTaken.map(\.at) == [0, 20, 25])
    }
}
