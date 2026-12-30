import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

/// Accidents stay in the recording and change nothing else. Real changes, however fast, are never taken for one.
struct TouchTests {
    struct Accident: Sendable, CustomTestStringConvertible {
        var at, long, grams: Double
        var testDescription: String { "\(grams) g for \(long) s at \(at)" }
    }
    static let accidents = [Accident(at: 18, long: 0.5, grams: 185), .init(at: 3, long: 0.5, grams: 185), .init(at: 18, long: 0.1, grams: 185), .init(at: 18, long: 0.5, grams: -100), .init(at: 24, long: 0.5, grams: 8), .init(at: 18, long: 0.5, grams: 5), .init(at: 27, long: 1.1, grams: 30)]

    static func brew(_ kind: Int, _ accident: Accident?) -> (run: BrewRun, brew: Brew, analysis: Analysis, guides: [BrewRun.Guide]) {
        let recipe: Recipe? = [threePours, soup(), nil][kind]
        let r = Rehearsal.perform(recipe, method: recipe?.method ?? .espresso, limit: recipe == nil ? 40 : 400) { run, _, g in
            guard let a = accident, run.phase == .running, run.clock >= a.at, run.clock < a.at + a.long else { return g }
            return g + a.grams
        }
        var run = r.run; if run.phase == .running { run.finish(at: 0) }
        var b = Brew(); b.recipe = recipe; b.dose = 18; b = run.result(into: b)
        return (run, b, Analysis(brew: b, recording: run.recording), r.guides)
    }

    @Test(arguments: 0...2, accidents) func `a touched cup changes nothing but the recording`(kind: Int, accident: Accident) {
        let clean = Self.brew(kind, nil), hit = Self.brew(kind, accident)
        #expect(abs(hit.brew.duration - clean.brew.duration) < 0.3 && abs(hit.brew.finalWeight! - clean.brew.finalWeight!) < 0.5)
        #expect(hit.brew.events.filter { $0.kind == .step }.map { $0.at.rounded() } == clean.brew.events.filter { $0.kind == .step }.map { $0.at.rounded() })
        #expect(hit.brew.events.first { $0.kind == .firstDrip }?.at.rounded() == clean.brew.events.first { $0.kind == .firstDrip }?.at.rounded())
        for m in clean.analysis.metrics { let now = hit.analysis[m.id]?.value; #expect(now != nil && abs(now! - m.value) < max(0.3, m.value * 0.04), "\(m.id): \(m.value), then \(now ?? -1)") }
        #expect(hit.analysis.curve.compactMap(\.grams).max()! < clean.analysis.curve.compactMap(\.grams).max()! + 0.5)
        #expect(hit.analysis.curve.compactMap(\.flow).max()! < clean.analysis.curve.compactMap(\.flow).max()! + 0.4)
        // It is all still there, and there is a mark for it.
        #expect(hit.run.recording.weight.count == clean.run.recording.weight.count || kind == 2)
        let marks = hit.run.recording.weightTouches(excluded: hit.brew.excluded, shot: kind > 0, until: hit.brew.duration)
        #expect(marks.count == 1 && marks.allSatisfy { abs($0.from - accident.at) < 0.6 }, "\(marks)")
    }

    @Test func `a clean brew has no marks`() {
        for kind in 0...2 { let b = Self.brew(kind, nil); #expect(b.run.recording.weightTouches(excluded: b.brew.excluded, shot: kind > 0, until: b.brew.duration).isEmpty && b.run.recording.pressureTouches.isEmpty) }
    }

    @Test func `old recordings are cleaned too, without anything written down about them`() {
        var rec = Recording(); rec.weight = (0..<300).map { i in let t = Double(i) / 10; return .init(t: t, grams: t * 1.5 + (t >= 12 && t < 12.5 ? 185 : 0)) }
        let curve = Analysis.curve(rec, excluded: [], shot: true)
        #expect(curve.compactMap(\.grams).max()! < 46 && curve.compactMap(\.flow).max()! < 1.7)
        #expect(rec.weightTouches(excluded: [], shot: true).first.map { $0.value > 200 } == true)
    }

    @Test func `leaning on it for a while doesn't end the brew`() {
        for kind in 0...2 {
            let clean = Self.brew(kind, nil), recipe: Recipe? = [threePours, soup(), nil][kind], at = kind == 0 ? 110.0 : 20
            let r = Rehearsal.perform(recipe, method: recipe?.method ?? .espresso, limit: recipe == nil ? 40 : 400) { run, _, g in let x = run.clock - at; return run.phase == .running && x > 0 && x < 3 ? g + x * 7 : g }
            #expect(r.run.tracker.total.map { abs($0 - clean.brew.finalWeight!) < 1 } == true)
            #expect(recipe == nil ? r.run.phase == .running : abs(r.run.duration - clean.brew.duration) < 1.5)
        }
    }

    // MARK: What must stay

    @Test(arguments: [6.0, 10, 14]) func `a quick pour is a pour`(flow: Double) {
        var run = BrewRun(recipe: nil, method: .pourOver, usesScale: true, usesPressure: false), top = 0.0
        run.weight(400, at: 0); run.getReady(at: 0)
        for i in 1..<230 { let t = Double(i) / 10; run.weight(400 + min(max(t - 3, 0) * 3, 30) + min(max(t - 15, 0) * flow, 40), at: t); top = max(top, run.guide.flow ?? 0) }
        run.finish(at: 23); let b = run.result(into: Brew()), a = Analysis(brew: b, recording: run.recording)
        #expect(abs(b.finalWeight! - 70) < 0.5 && b.excluded.isEmpty && top > flow * 0.9)
        #expect(a.pours.count == 2 && a.pours.last!.peakFlow > flow * 0.9)
        #expect(run.recording.weightTouches(excluded: b.excluded, shot: false).isEmpty)
    }

    @Test func `a quick shot is followed at once`() {
        var run = BrewRun(recipe: nil, method: .turbo, usesScale: true, usesPressure: false)
        run.weight(200, at: 0); run.getReady(at: 0); for i in 1..<10 { run.weight(200, at: Double(i) / 10) }
        run.start(at: 1)
        for i in 10..<130 { let t = Double(i) / 10; run.weight(200 + max(t - 5, 0) * 6, at: t) }
        #expect(run.excluded.isEmpty && abs(run.tracker.total! - 47.4) < 0.5)
        #expect(run.events.first { $0.kind == .firstDrip }.map { $0.at < 5.2 } == true)
    }

    @Test func `taking the cup away ends the shot and leaves no mark`() {
        let r = Rehearsal.perform(nil, method: .espresso, limit: 60) { run, _, g in run.phase == .running && run.clock > 30 ? 0 : g }
        #expect(r.run.phase == .finished && abs(r.run.duration - 30) < 0.5 && r.run.tracker.total! > 20)
        let b = r.run.result(into: Brew()); #expect(r.run.recording.weightTouches(excluded: b.excluded, shot: true, until: b.duration).isEmpty)
    }

    @Test func `a scale that skips readings invents no touch`() {
        var n = 0
        let r = Rehearsal.perform(threePours) { _, _, g in n += 1; return n % 7 < 4 ? nil : g }
        let b = r.run.result(into: Brew())
        #expect(r.run.recording.weightTouches(excluded: b.excluded, shot: false, until: b.duration).isEmpty && abs(b.finalWeight! - 240) < 6 && !b.excluded.contains { $0.reason == .bump })
    }

    // MARK: Pressure

    static func pressed(_ bar: (Double) -> Double) -> (BrewRun, Analysis, [Double]) {
        var run = BrewRun(recipe: nil, method: .espresso, usesScale: false, usesPressure: true), seen: [Double] = []
        run.getReady(at: 0)
        for i in 0..<300 { let t = Double(i) / 10; run.pressure(bar(t), at: t); run.tick(at: t); seen.append(run.guide.pressure ?? 0) }
        run.finish(at: 30); return (run, Analysis(brew: run.result(into: Brew()), recording: run.recording), seen)
    }
    @Test func `a broken pressure reading is kept but not believed`() {
        for wrong in [40.0, 14, -30] {
            let (run, a, seen) = Self.pressed { t in t < 1 ? 0 : t >= 15 && t < 15.2 ? wrong : min((t - 1) * 3, 6) }
            #expect(seen.max()! < 6.1 && a["peakPressure"]!.value < 6.1 && run.recording.pressure.contains { $0.bar == wrong } && run.recording.pressureTouches.count >= 1)
        }
        // On its own it starts nothing.
        var run = BrewRun(recipe: nil, method: .espresso, usesScale: false, usesPressure: true); run.getReady(at: 0)
        for i in 0..<20 { run.pressure(i == 10 ? 25 : 0, at: Double(i) / 10) }
        #expect(run.phase == .ready)
    }
    @Test func `a lever slammed down is real`() {
        let (run, a, seen) = Self.pressed { t in t < 1 ? 0 : t < 10 ? 2 : t < 20 ? 9 : 1 }
        #expect(seen[104] == 9 && a["peakPressure"]!.value == 9 && run.recording.pressureTouches.isEmpty && seen[205] == 1)
    }
}

struct TareTests {
    static func ready() -> BrewRun { var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false); for i in 0..<10 { run.weight(5, at: Double(i) / 10) }; run.getReady(at: 1); return run }

    @Test func `before the start the screen says what is really there`() {
        var run = Self.ready(); #expect(run.guide.total == 5)
        for i in 11..<60 { run.weight(255, at: Double(i) / 10) }
        #expect(run.phase == .ready && run.guide.total == 255)
        run.tare(at: 6); #expect(run.guide.total == 0 && run.phase == .ready)
        // The cup is lifted: less than nothing, and it says so.
        for i in 61..<90 { run.weight(5, at: Double(i) / 10) }
        #expect(run.guide.total == -250 && run.phase == .ready)
    }

    @Test(arguments: [0.0, 0.4, 3]) func `setting it to zero never starts a brew, and pouring after it does`(wait: Double) {
        var run = Self.ready()
        for i in 11..<40 { run.weight(400, at: Double(i) / 10) }
        run.tare(at: 4); var t = 4.0
        while t < 4 + wait { t += 0.1; run.weight(400, at: t) }
        #expect(run.phase == .ready && !run.takeCues().contains { if case .pour = $0 { true } else { false } })
        let from = t; while t < from + 3 { t += 0.1; run.weight(400 + (t - from) * 5, at: t) }
        #expect(run.phase == .running && abs(run.tracker.total! - 15) < 1.2, "\(run.tracker.total!)")
    }

    @Test func `the scale's own zero is followed too`() {
        var run = Self.ready()
        for i in 11..<40 { run.weight(412, at: Double(i) / 10) }
        for i in 40..<60 { run.weight(0, at: Double(i) / 10) }
        run.tare(at: 6); #expect(run.phase == .ready && run.guide.total == 0)
        for i in 61..<90 { run.weight(Double(i - 60) * 0.5, at: Double(i) / 10) }
        #expect(run.phase == .running && abs(run.tracker.total! - 14.5) < 1)
    }
}

struct ScaleTaresItself {
    @Test func `a scale that sets itself to zero as the pour starts doesn't lose the water`() {
        var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false); run.weight(412, at: 0); run.getReady(at: 0)
        var zeroed: Double?, held = 0.0
        for i in 1..<120 {
            let t = Double(i) / 10, water = max(t - 3, 0) * 5
            if run.phase == .running, zeroed == nil { zeroed = t + 0.2; }
            if let z = zeroed, t >= z, held == 0 { held = 412 + water }
            run.weight(412 + water - held, at: t)
        }
        #expect(run.tracker.isMeasuring && abs(run.tracker.total! - 44.5) < 2, "\(run.tracker.total!)")
    }
}
