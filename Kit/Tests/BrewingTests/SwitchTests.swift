import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

/// What the app does by itself, and what it leaves to the person.
struct SwitchTests {
    let base = 500_000.0
    func count(_ r: Rehearsal.Result, _ is: (Cue) -> Bool) -> Int { r.cues.count { `is`($0.cue) } }

    @Test func `with every switch off nothing starts, goes on or ends by itself`() {
        let r = Rehearsal.perform(threePours, limit: 60, auto: .none)
        #expect(r.run.phase == .ready && r.run.recording.weight.isEmpty)
        #expect(count(r) { $0 == .arriving } == 1)
        let started = Rehearsal.perform(threePours, limit: 300, auto: .none, waitsForStart: true) { run, t, g in if run.phase == .ready, t > 500_005 { run.start(at: t) }; return g }
        #expect(started.run.phase == .running && started.run.guide.index == 0 && started.run.guide.isDue)
        // The clock, the guide line and the word to stop go on helping.
        #expect(count(started) { $0 == .stopPouring } == 1 && count(started) { $0 == .due(.pour) } == 1)
        #expect(abs((started.run.guide.total ?? 0) - 50) < 4)
    }

    @Test func `touched through, it is the same brew`() throws {
        let r = Rehearsal.perform(threePours, auto: .none, waitsForStart: true) { run, t, g in
            if run.phase == .ready, t > 500_005 { run.start(at: t) }
            if run.guide.isDue { run.next(at: t) }
            if run.guide.ended != nil { run.finish(at: t) }
            return g
        }
        #expect(r.run.phase == .finished && r.run.events.filter { $0.kind == .step }.compactMap(\.step) == Array(0..<8))
        #expect(!r.run.events.contains { $0.kind == .skipped })
        #expect((140...175).contains(r.run.duration) && abs((r.run.result(into: Brew()).finalWeight ?? 0) - 240) < 4)
    }

    @Test func `each switch works alone`() {
        let starts = Rehearsal.perform(threePours, limit: 60, auto: Automatic(starts: true))
        #expect(starts.run.phase == .running && starts.run.guide.index == 0 && starts.run.guide.isDue)
        let steps = Rehearsal.perform(threePours, limit: 400, auto: Automatic(starts: true, steps: true))
        #expect(steps.run.phase == .running && steps.run.guide.index == 7 && steps.run.guide.ended != nil)
        #expect(count(steps) { $0 == .seemsOver } == 1)
    }

    @Test func `water before the touch is kept, and the time counts from it`() throws {
        var touched = 0.0
        let r = Rehearsal.perform(threePours, auto: Automatic(steps: true, ends: true)) { run, t, g in
            if run.guide.isArriving, touched == 0 { touched = t }
            if touched > 0, run.phase == .ready, t > touched + 4 { #expect((run.guide.total ?? 0) > 15); run.start(at: t) }
            return g
        }
        #expect(r.run.phase == .finished)
        let first = try #require(r.run.recording.weight.first)
        #expect(first.t < 0.2 && abs(first.grams - 412.6) < 1.5)
        #expect(abs(r.run.recording.offset(at: 0) - 412.6) < 0.3)
        #expect(abs((r.run.tracker.total ?? 0) - 240) < 8)
        let w = r.run.recording.weight
        #expect(zip(w, w.dropFirst()).allSatisfy { $1.t - $0.t < 0.3 })
    }

    @Test(arguments: [Automatic.all, .none, Automatic(starts: true)]) func `putting something down or taring never starts a brew`(_ auto: Automatic) {
        var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false, auto: auto), cues: [Cue] = []
        run.getReady(at: base)
        for i in 1...300 {
            let t = base + Double(i) * 0.1
            // A server at 4 s, tared by the scale at 10 s, a brewer at 15 s, taken away again at 25 s.
            let g = i < 40 ? 0 : i < 100 ? 402.0 : i < 150 ? 0 : i < 250 ? 118.0 : 0
            run.weight(g, at: t); if i == 200 { run.tare(at: t) }
            cues += run.takeCues()
        }
        #expect(run.phase == .ready && !run.guide.isArriving && !cues.contains(.arriving))
    }

    @Test func `water that is poured away again is nothing`() {
        var run = BrewRun(recipe: threePours, usesScale: true, usesPressure: false, auto: .none)
        run.getReady(at: base)
        for i in 1...200 { let g = i < 30 ? 0 : i < 60 ? Double(i - 30) * 0.5 : i < 100 ? 15 : 0.0; run.weight(300 + g, at: base + Double(i) * 0.1); if i == 90 { #expect(run.guide.isArriving) } }
        #expect(!run.guide.isArriving && run.phase == .ready)
        run.start(at: base + 20.1)
        #expect(run.clock < 0.1 && abs(run.tracker.total ?? 0) < 0.5)
    }

    @Test func `a forgotten end takes the time and the weight from before`() throws {
        let r = Rehearsal.perform(threePours, limit: 600, auto: Automatic(starts: true, steps: true))
        var run = r.run
        let t = base + 600, over = try #require(run.guide.ended)
        #expect(over < 180 && run.clock > 400)
        run.finish(at: t)
        #expect(run.phase == .finished && run.duration == over)
        let b = run.result(into: Brew())
        #expect(abs((b.finalWeight ?? 0) - 240) < 4 && run.recording.weight.last!.t <= over + 3 && run.events.allSatisfy { $0.at <= over + 0.1 })
        #expect(run.excluded.allSatisfy { $0.to <= over + 0.1 })
    }

    @Test func `what isn't over can go on`() {
        var asked = 0
        let r = Rehearsal.perform(threePours, limit: 500, auto: Automatic(starts: true, steps: true)) { run, t, g in if run.guide.ended != nil { asked += 1; run.stillGoing(at: t) }; return g }
        #expect(asked == 1 && r.run.phase == .running && r.run.guide.ended == nil)
    }

    @Test func `a dripper lifted without going on to the draining still offers the end`() {
        let r = Rehearsal.perform(threePours, limit: 400, auto: Automatic(starts: true)) { run, t, g in
            if run.guide.isDue, run.guide.index != 5 { run.next(at: t) }
            return run.clock > 200 ? g - 300 : g
        }
        #expect(r.run.guide.index == 5 && (r.run.guide.ended.map { abs($0 - 200) < 1 } ?? false))
    }

    @Test func `an espresso waits at each stage and holds its pressure`() {
        var r = Recipe.starter(.turbo); r.steps = soup().steps; r.yield = 45
        let shot = Rehearsal.perform(r, limit: 40, auto: Automatic(starts: true))
        #expect(shot.run.phase == .running && shot.run.guide.index == 0 && shot.run.guide.isDue && shot.run.guide.pressureTarget == 2)
        let all = Rehearsal.perform(r, auto: .none, waitsForStart: true) { run, t, g in
            if run.phase == .ready, t > 500_005 { run.start(at: t) }; if run.guide.isDue { run.next(at: t) }; if run.guide.ended != nil { run.finish(at: t) }; return g
        }
        #expect(all.run.phase == .finished && all.cues.contains { $0.cue == .yieldReached })
    }

    @Test(arguments: [BrewMethod.pourOver, .espresso]) func `a target without a recipe is a line to aim for and nothing more`(_ method: BrewMethod) {
        let aim = method == .pourOver ? 240.0 : 36
        let r = Rehearsal.perform(nil, method: method, limit: 300, auto: Automatic(starts: true), aim: aim)
        #expect(r.run.phase == .running && r.run.guide.target == aim && r.run.guide.hasReached)
        #expect(count(r) { $0 == (method == .pourOver ? .stopPouring : .yieldReached) } == 1)
        #expect(r.run.guide.ended != nil)
        #expect(Rehearsal.perform(nil, method: method, limit: 300, aim: aim).run.phase == .finished)
        #expect(Rehearsal.perform(nil, method: method, limit: 40).run.guide.target == nil)
    }
}
