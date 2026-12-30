import Brewing
import Model
import Simulation
import Testing

/// What stands on the scale before a shot must never be counted as coffee.
struct ShotStartTests {
    private func shot() -> Recipe {
        var r = Recipe(name: "shot", method: .espresso, dose: 18); r.yield = 36
        var s = Step(.stage, name: "press", target: 36); s.pressure = .constant(6); s.advance = .weight
        r.steps = [s]
        return r
    }

    @Test func `the cup is put on the scale after getting ready`() {
        var run = BrewRun(recipe: shot(), method: .espresso, usesScale: true, usesPressure: true)
        run.getReady(at: 100)
        for i in 0..<20 { run.weight(0, at: 100 + Double(i) * 0.1) }
        for i in 20..<50 { run.weight(186.4, at: 100 + Double(i) * 0.1); run.pressure(0, at: 100 + Double(i) * 0.1) }
        #expect(run.phase == .ready)
        for i in 50..<100 { let t = 100 + Double(i) * 0.1; run.weight(186.4 + Double(i - 50) * 0.1, at: t); run.pressure(4, at: t) }
        #expect(run.phase == .running)
        #expect(abs((run.guide.total ?? 0) - 4.9) < 0.3)
    }

    @Test func `pressure comes before the scale ever sent anything`() {
        var run = BrewRun(recipe: shot(), method: .espresso, usesScale: true, usesPressure: true)
        run.getReady(at: 100); run.pressure(2, at: 100.1)
        for i in 2..<40 { let t = 100 + Double(i) * 0.1; run.pressure(3, at: t); run.weight(186.4 + Double(i) * 0.05, at: t) }
        #expect(run.phase == .running)
        #expect((run.guide.total ?? 99) < 3)
    }

    @Test func `pressing at once with the scale only just connected`() {
        var run = BrewRun(recipe: shot(), method: .espresso, usesScale: true, usesPressure: true)
        run.getReady(at: 100); run.weight(186.4, at: 100.1); run.pressure(2, at: 100.12)
        for i in 2..<40 { let t = 100 + Double(i) * 0.1; run.pressure(3, at: t); run.weight(186.4 + Double(i) * 0.05, at: t) }
        #expect((run.guide.total ?? 99) < 3)
    }

    @Test func `a pour-over started by hand before the scale sent anything`() {
        var run = BrewRun(recipe: nil, method: .pourOver, usesScale: true, usesPressure: false)
        run.getReady(at: 100); run.start(at: 100.1)
        for i in 2..<40 { run.weight(412 + Double(i) * 0.4, at: 100 + Double(i) * 0.1) }
        #expect((run.guide.total ?? 99) < 17)
    }
}
