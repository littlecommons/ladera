import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

private func made(_ recipe: Recipe) -> (Brew, Recording) {
    let r = Rehearsal.perform(recipe); var b = Brew(); b.recipe = recipe; b.dose = recipe.dose
    return (r.run.result(into: b), r.run.recording)
}

struct AnalysisTests {
    @Test func `three pours are found where they happened`() throws {
        let (brew, rec) = made(threePours), a = Analysis(brew: brew, recording: rec)
        #expect(a.pours.count == 3)
        #expect(zip(a.pours.map(\.total), [50, 150, 240]).allSatisfy { abs($0 - $1) < 4 }, "\(a.pours.map(\.total))")
        #expect(zip(a.pours.map(\.from), [0, 40, 70]).allSatisfy { abs($0 - $1) < 2 }, "\(a.pours.map(\.from))")
        #expect(a.pours.allSatisfy { $0.averageFlow > 3 && $0.averageFlow < 7 && $0.plannedTotal != nil })
        #expect(abs(a["bloomTime"]!.value - 40) < 2 && a["water"]!.nature == .measured && a["bloomWeight"]!.nature == .interpreted)
        #expect(a["drawdown"] != nil && a["yield"] == nil)
        #expect(abs(a.pours.reduce(0) { $0 + $1.added } - brew.finalWeight!) < 1.5)
    }

    @Test func `a swirl is a gap in the curve, not a dip`() {
        let (brew, rec) = made(threePours), curve = Analysis(brew: brew, recording: rec).curve
        #expect(curve.contains { $0.grams == nil && $0.t > 9 && $0.t < 18 })
        let odd = curve.filter { ($0.grams ?? 0) < -1 || abs($0.flow ?? 0) > 12 }
        #expect(odd.isEmpty, "\(odd.map { ($0.t, $0.grams ?? 0, $0.flow ?? 0) }) end \(brew.duration) \(brew.excluded.map { ($0.from, $0.to) })")
        // The same recording without the exclusions shows the false spike that is being left out.
        #expect(Analysis.curve(rec, excluded: [], shot: false).contains { ($0.grams ?? 0) < -50 })
    }

    @Test func `flow of a perfect pour is exact`() {
        var rec = Recording(); rec.weight = (0..<100).map { .init(t: Double($0) / 10, grams: 300 + Double($0) * 0.5) }; rec.offsets = [.init(0, 300)]
        var b = Brew(); b.duration = 10
        let a = Analysis(brew: b, recording: rec)
        #expect(a.curve.allSatisfy { abs($0.flow! - 5) < 0.0001 } && a.pours.count == 1 && a.pours[0].flowVariation! < 0.0001)
    }

    @Test func `corrected pours replace detected ones`() {
        var (brew, rec) = made(threePours); brew.pours = [Pour(from: 0, to: 60), Pour(from: 69, to: 90)]
        let a = Analysis(brew: brew, recording: rec)
        #expect(a.pours.count == 2 && a.pours[0].plannedTotal == nil && abs(a.pours[0].total - 150) < 4)
        rec.weight = []; #expect(Analysis(brew: brew, recording: rec).curve.isEmpty)
    }

    @Test func `a shot is about beverage and pressure`() {
        let (brew, rec) = made(soup()), a = Analysis(brew: brew, recording: rec)
        #expect(a.pours.isEmpty && a["water"] == nil && a["yield"] != nil && a["averageFlow"]!.name.contains("beverage"))
        #expect((5.5...7.5).contains(a["peakPressure"]!.value) && a["firstDrip"]!.value > 5 && a["pressureError"]!.value < 0.8)
    }

    @Test func `only real changes are listed`() {
        var new = threePours.nextVersion(); #expect(Comparison.changes(from: threePours, to: new).isEmpty)
        new.setup.grind = "56"; new.water = 255
        #expect(Comparison.changes(from: threePours, to: new).map(\.name) == ["water", "grind", "ratio"])
        new.steps[3].height = Span(2, 3); #expect(Comparison.changes(from: threePours, to: new).contains { $0.name == "pour height" })
    }

    @Test func `brews can be lined up on a shared moment, when they have it`() {
        let (brew, rec) = made(threePours), a = Analysis(brew: brew, recording: rec)
        #expect(Comparison.shift(brew, a, to: .start) == 0 && Comparison.shift(brew, a, to: .firstDrip) == nil && abs(Comparison.shift(brew, a, to: .secondPour)! - 40) < 2)
    }
}

struct AdjustingTests {
    @Test func `another amount of water keeps the shape and the waiting times`() {
        let r = threePours.scaled(to: 270)
        #expect(r.water == 270 && r.problems().isEmpty, "\(r.problems())")
        #expect(r.steps.filter { $0.kind == .pour }.compactMap(\.target) == [56.3, 168.8, 270])
        // The second and third pour still begin at 0:40 and 1:10, and the flow asked for is the same.
        #expect(r.plan().filter { $0.step.kind == .pour }.map(\.start) == [0, 40, 70])
        #expect(r.steps.compactMap(\.flow?.target) == threePours.steps.compactMap(\.flow?.target))
        #expect(threePours.scaled(to: 240) == threePours && threePours.scaled(to: 0) == threePours && threePours.scaled(to: .nan) == threePours)
        let back = r.scaled(to: 240); #expect(zip(back.steps.compactMap(\.target), threePours.steps.compactMap(\.target)).allSatisfy { abs($0 - $1) < 0.2 })
    }

    @Test func `a bigger shot keeps its pressure and moves the weights`() {
        let shot = soup(), r = shot.scaled(to: shot.yield! * 2)
        #expect(r.yield == shot.yield! * 2 && r.steps.last?.target == shot.steps.last?.target.map { $0 * 2 })
        #expect(r.steps.compactMap { $0.pressure?.points.map(\.value) } == shot.steps.compactMap { $0.pressure?.points.map(\.value) })
    }

    @Test func `a scaled recipe can be followed to its end`() {
        let r = threePours.scaled(to: 300), done = Rehearsal.perform(r)
        #expect(done.run.phase == .finished && abs(done.run.result(into: Brew()).finalWeight! - 300) < 6)
    }

    @Test func `the next version takes what the brew really used`() {
        var b = Brew(); b.recipe = threePours; b.dose = 15.2; b.temperature = 94; b.setup.grind = "56"
        var g = Grinder(name: "ZP6"); g.burrs = "conical"; b.grinder = g
        let new = threePours.nextVersion(using: b)
        #expect(new.version == threePours.version + 1 && new.parent?.id == threePours.id && new.dose == 15.2 && new.temperature == 94)
        #expect(new.setup.grind == "56" && new.setup.grinder?.id == g.id && new.setup.burrs == "conical" && new.setup.water == threePours.setup.water)
        #expect(new.steps.count == threePours.steps.count && !new.validated)
        // Without a grinder of its own, the burrs of another one aren't borrowed.
        var other = Setup(); other.grinder = Link(name: "another"); #expect(Setup(filling: other, from: threePours.setup).burrs == nil)
    }

    @Test func `each stage of a shot is measured on its own`() {
        let (brew, rec) = made(soup()), a = Analysis(brew: brew, recording: rec)
        #expect(a.stages.count == soup().steps.count && a.stages.allSatisfy { $0.duration > 0 && $0.averagePressure != nil })
        #expect(abs(a.stages.compactMap(\.gained).reduce(0, +) - brew.finalWeight!) < 4, "\(a.stages)")
        #expect(Comparison.parts([a, a]).allSatisfy { !$0.differs } && made(threePours).0.recipe != nil)
    }

    @Test func `a stage led by flow is guided by flow`() {
        var r = Recipe(name: "flow", method: .espresso, dose: 18); r.yield = 40
        var s = Step(.stage, name: "even flow", target: 40); s.flowCurve = Curve([.init(0, 2)], tolerance: 0.4); s.advance = .weight; r.steps = [s]
        var run = BrewRun(recipe: r, usesScale: true, usesPressure: false)
        run.getReady(at: 0); for i in 0..<10 { run.weight(100, at: Double(i) / 10) }
        run.start(at: 1)
        for i in 0..<60 { run.weight(100 + Double(i) * 0.4, at: 1 + Double(i) / 10) }
        #expect(run.guide.flowTarget?.accepted == Span(1.6, 2.4) && run.guide.pace == .fast && run.guide.pressurePace == nil)
        #expect(abs((run.guide.remaining ?? 0) - 16.4) < 0.5, "\(run.guide.remaining ?? -1)")
    }

    @Test func `pauses and distance from the flow are known`() {
        let (brew, rec) = made(threePours), a = Analysis(brew: brew, recording: rec)
        #expect(a.pours[0].pause == nil && a.pours[1].pause! > 20 && a.pours[1].plannedFlow == 5 && a["flowError"]!.value < 1.5)
        var marked = brew; marked.events.append(BrewEvent(.firstDrip, at: 22))
        #expect(Analysis(brew: marked, recording: rec)["firstDrip"]?.value == 22)
    }
}

struct LiveGraphTests {
    @Test func `a swirl that is still going on is already left out of the graph`() {
        var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false), t = 0.0
        run.getReady(at: 0); while t < 1 { run.weight(100, at: t); t += 0.1 }
        run.start(at: 1); while t < 5 { run.weight(100 + (t - 1) * 5, at: t); t += 0.1 }
        run.beginHandsOn(at: t); let began = run.clock
        while t < 7 { run.weight(-300, at: t); t += 0.1 }
        #expect(run.excluded.isEmpty && run.excludedSoFar.last?.reason == .handsOn)
        let curve = Analysis.curve(run.recording, excluded: run.excludedSoFar, shot: false)
        #expect(!curve.contains { ($0.grams ?? 0) < -1 } && curve.contains { ($0.grams ?? 0) > 10 && $0.t < began })
    }
}
