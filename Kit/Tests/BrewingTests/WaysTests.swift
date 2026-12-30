import Foundation
import Testing
import Model
import Simulation
@testable import Brewing

/// Valves, plungers, ice, added water and a temperature for one pour.
struct WaysTests {
    func classic(_ name: String) throws -> Recipe { try #require(Classic.all.first { $0.recipe.name == name }).recipe }

    @Test(arguments: Classic.ways.map(\.recipe)) func `every new recipe can be followed to its end`(_ r: Recipe) throws {
        #expect(r.problems().isEmpty)
        let result = Rehearsal.perform(r)
        #expect(result.run.phase == .finished)
        let brew = result.run.result(into: Brew())
        #expect(abs(try #require(brew.finalWeight) - (r.water ?? 0)) < 9, "\(r.name) ended at \(brew.finalWeight ?? 0)")
        #expect(brew.duration > (r.time?.low ?? 0) - 45 && brew.duration < (r.time?.high ?? 0) + 45, "\(r.name) took \(brew.duration)")
    }

    @Test func `ids of the built-in recipes are never used twice`() {
        let ids = Classic.all.flatMap { [$0.recipe.id] + $0.recipe.steps.map(\.id) }
        #expect(Set(ids).count == ids.count)
    }

    @Test func `the valve is known before anybody touches it`() throws {
        let soak = try classic("soak and release"), half = try classic("pour, then soak")
        #expect(soak.steps.isClosed(at: 0) == true && soak.steps.isClosed(at: 4) == false)
        #expect(half.steps.isClosed(at: 0) == false && half.steps.isClosed(at: 5) == true && half.steps.isClosed(at: 8) == false)
        #expect(try classic("on ice").steps.isClosed(at: 0) == nil)
        let guides = Rehearsal.perform(soak).guides
        #expect(guides.first { $0.moment == .ready }?.isClosed == true)
        #expect(guides.last { $0.moment == .drawdown }?.isClosed == false)
    }

    @Test func `opening twice is noticed`() throws {
        var r = try classic("pour, then soak")
        let i = try #require(r.steps.firstIndex { $0.action == .closeValve }); r.steps[i].action = .openValve
        #expect(r.problems().contains { $0.contains("open already") })
    }

    @Test func `ice and added water count in the ratio, apart from what was poured`() throws {
        let ice = try classic("on ice"), strong = try classic("strong, then add water")
        #expect(ice.ratio == 15 && ice.pouredRatio == 9)
        #expect(strong.ratio == 15 && strong.pouredRatio == 12)
        var b = Rehearsal.perform(ice).run.result(into: Brew()); b.dose = 20; b.recipe = ice
        #expect(abs(try #require(b.ratio) - 9) < 0.4)
        b.ice = Weighed(118, isMeasured: true)
        #expect(abs(try #require(b.ratio) - 14.9) < 0.4)
        let a = Analysis(brew: b, recording: Recording())
        #expect(a["ice"]?.value == 118 && a["ice"]?.nature == .measured && a["pouredRatio"] != nil && a["addedWater"] == nil)
        #expect(abs(try #require(a["water"]).value - 180) < 8)
        // Strength belongs to what is in the cup, so extraction asks for nothing more.
        b.tds = 1.5; b.beverage = 260
        #expect(try #require(b.extraction) == 19.5)
    }

    @Test func `another amount takes ice and added water along`() throws {
        let r = try classic("on ice").scaled(to: 90)
        #expect(r.ice == 60 && r.water == 90)
        #expect(try classic("strong, then add water").scaled(to: 480).addedWater == 120)
        #expect(try classic("on ice").changes(to: r).map(\.name) == ["water"])
    }

    @Test func `a variation can change the ice, and leave it out`() throws {
        let r = try classic("on ice"); var new = r; new.ice = 100
        var v = Variation(of: r); v.take(new, over: r)
        #expect(v.ice == 100 && r.with(v).ice == 100 && r.changes(to: r.with(v)).map(\.short) == ["100 g ice"])
        new.ice = nil; v.take(new, over: r)
        #expect(v.ice == 0 && r.with(v).ice == nil)
        #expect(v.undoing(try #require(r.changes(to: r.with(v)).first), over: r).isPlain)
    }

    @Test func `one pour can want cooler water, and it is said while there is time`() throws {
        var r = try classic("gentle for dark roasts"); r.temperature = 96
        let last = try #require(r.steps.lastIndex { $0.kind == .pour }); r.steps[last].temperature = 85
        let guides = Rehearsal.perform(r).guides
        #expect(guides.first { $0.index == 0 }?.heat == 96)
        #expect(guides.first { $0.index == last - 1 }?.heat == 85)
        #expect(Rehearsal.perform(try classic("gentle for dark roasts")).guides.allSatisfy { $0.heat == nil })
        var v = Variation(of: r), new = r; new.steps[last].temperature = 80; v.take(new, over: r)
        #expect(v.ownSteps.isEmpty && r.with(v).steps[last].temperature == 80)
    }

    @Test func `ice falling into the server never starts the brew`() throws {
        var run = BrewRun(recipe: try classic("on ice"), usesScale: true, usesPressure: false)
        run.takesIce = true
        run.getReady(at: 0)
        // Small ice, sliding in as evenly as water.
        for i in 0..<100 { let t = Double(i) * 0.1; run.weight(300 + min(max(t - 2, 0) * 20, 120), at: t); #expect(run.phase == .ready) }
        #expect(abs(try #require(run.guide.total) - 420) < 0.1)
        run.takesIce = false; run.tare(at: 10)
        for i in 0..<30 { let t = 10 + Double(i) * 0.1; run.weight(420 + max(t - 11, 0) * 5, at: t) }
        #expect(run.phase == .running)
        #expect(try #require(run.guide.total) < 12)
    }

    @Test(arguments: [true, false]) func `pressing ends the brew, and what the scale feels meanwhile counts for nothing`(_ byItself: Bool) throws {
        let auto = byItself ? Automatic.all : Automatic(starts: true, steps: true, ends: false)
        let result = Rehearsal.perform(try classic("soak and press"), limit: 200, auto: auto)
        #expect(abs(try #require(result.run.guide.total) - 200) < 5)
        if byItself { #expect(result.run.phase == .finished && abs(result.run.duration - 120) < 5) }
        else {
            #expect(result.run.phase == .running && result.run.guide.ended != nil)
            #expect(result.cues.filter { $0.cue == .seemsOver }.count == 1)
            var run = result.run; run.next(at: 500_200)
            #expect(run.phase == .finished && run.duration < 125)
        }
    }

    @Test func `a brewer set on a cup comes back heavier, and the water stays the same`() throws {
        let r = try classic("soak and release"); let open = try #require(r.steps.firstIndex { $0.action == .openValve })
        // Lifted, then it stands on a cup of 310 g.
        var began: Double?
        let result = Rehearsal.perform(r, limit: 260) { run, t, grams in
            guard run.guide.index.map({ $0 >= open }) == true else { return grams }
            began = began ?? t
            let since = t - began!
            return since < 3 ? 2 : since < 60 ? 412.6 + 310 + 250 : 0
        }
        #expect(result.run.phase == .finished)
        #expect(abs(try #require(result.run.result(into: Brew()).finalWeight) - 250) < 6)
        #expect(!result.guides.contains { $0.moment == .drawdown && $0.clock > 150 && $0.clock < 185 && $0.isOff })
    }

    @Test func `lifting the brewer while it soaks doesn't look like the end`() throws {
        let r = try classic("soak and release")
        let result = Rehearsal.perform(r, limit: 100, auto: Automatic(starts: true, steps: false, ends: false)) { run, t, grams in
            if run.guide.isDue { run.next(at: t) }
            return run.clock > 60 && run.clock < 70 ? 5 : grams
        }
        #expect(result.run.guide.ended == nil && result.run.phase == .running)
    }

    @Test func `a brewer says what doesn't work on it`() throws {
        func brewer(_ name: String) throws -> Brewer { try #require(Preset.brewers.first { $0.name == name }?.item as? Brewer) }
        let soak = try classic("soak and release"), half = try classic("pour, then soak"), press = try classic("soak and press"), dark = try classic("gentle for dark roasts")
        #expect(try brewer("Hario V60 02").misfits(soak).count == 1)
        #expect(try brewer("Hario Switch 03").misfits(soak).isEmpty && brewer("Hario Switch 03").misfits(half).isEmpty && brewer("Hario Switch 03").misfits(press).count == 1)
        #expect(try brewer("Clever Dripper").misfits(soak).isEmpty && brewer("Clever Dripper").misfits(half).count == 1)
        #expect(try brewer("AeroPress").misfits(press).isEmpty && brewer("AeroPress").misfits(dark).isEmpty)
        // One that was added before the app knew this, and one nobody described.
        var old = try brewer("Hario Switch 02"); old.drain = nil
        #expect(old.drains == .valve && Brewer(name: "my own").drains == nil && Brewer(name: "my own").misfits(soak).isEmpty)
    }
}

@Suite struct RoomTests {
    private func classic(_ name: String) throws -> Recipe { try #require(Classic.all.first { $0.recipe.name == name }).recipe }
    private func brewer(_ name: String) throws -> Brewer { try #require(Preset.brewers.first { $0.name == name }?.item as? Brewer) }

    @Test func `a brewer that would run over says so, and what fits really fits`() throws {
        let small = try brewer("Hario Switch 02"), soak = try classic("soak and release")
        #expect(soak.mostHeld == 250)
        #expect(small.misfits(soak).first?.contains("runs over") == true)
        let fit = try #require(small.fitting(soak))
        #expect(fit.output == 200 && fit.dose == 12)
        #expect(small.misfits(soak.scaled(to: fit.output)).isEmpty)
        #expect(try brewer("Hario Switch 03").misfits(soak).isEmpty)
        // One that isn't said to hold anything is not accused of it.
        #expect(try brewer("Clever Dripper").misfits(soak).isEmpty)
    }
    @Test func `only what is poured while it is closed counts`() throws {
        let half = try classic("pour, then soak")
        #expect(half.mostHeld == 120)
        #expect(try brewer("Hario Switch 02").misfits(half).isEmpty)
        #expect(try classic("slow center pour").mostHeld == nil)
    }
    @Test func `a ratio counts ice, and choosing one keeps the recipe in proportion`() throws {
        let ice = try classic("on ice"), poured = try #require(ice.poured(forRatio: 10)), new = ice.scaled(to: poured)
        #expect(ice.ratio == 15 && new.ratio == 10)
        #expect(new.water == 120 && new.ice == 80)
    }
    @Test func `a valve and a plunger are only offered where there is one`() throws {
        let plain = try classic("slow center pour")
        #expect(!plain.hands(on: .open).contains { $0.movesValve || $0 == .press })
        #expect(!plain.hands(on: nil).contains { $0.movesValve || $0 == .press })
        #expect(plain.hands(on: .valve).contains(.closeValve) && plain.hands(on: .plunger).contains(.press))
        #expect(plain.hands(on: .onCup).contains(.openValve) && !plain.hands(on: .onCup).contains(.closeValve))
        #expect(try classic("soak and release").hands(on: .open).contains(.openValve))
    }
    @Test func `another temperature is said one pour early`() throws {
        var r = try classic("slow center pour"); let pours = r.steps.indices.filter { r.steps[$0].kind == .pour }
        r.steps[pours[1]].temperature = 80
        var run = BrewRun(recipe: r, usesScale: false, usesPressure: false, auto: .all); run.getReady(at: 0); run.start(at: 0); run.tick(at: 1)
        #expect(run.guide.heat == r.temperature && run.guide.heatAfter == 80)
        run.tick(at: 20); #expect(run.guide.heat == 80)
    }
}

@Suite struct CreditTests {
    @Test func `somebody's own recipe says whose it is, and only in the source`() throws {
        let r = try #require(Classic.ways.first { $0.recipe.name == "sweet or bright" }).recipe
        #expect(r.source.credit?.contains("Tetsu Kasuya") == true && r.source.link != nil)
        #expect(r.steps.filter { $0.kind == .pour }.map(\.target) == [50, 120, 180, 240, 300])
        #expect(r.steps.last?.start == 172)
        #expect(!Classic.all.contains { $0.recipe.name.contains("Kasuya") || ($0.recipe.name + $0.line).contains("descending") })
    }
    @Test func `the cool pour is cooler, and what nobody pressed yet isn't suggested`() throws {
        let r = try #require(Classic.ways.first { $0.recipe.name == "hot start, cool finish" }).recipe
        #expect(r.steps.compactMap(\.temperature) == [85] && r.temperature == 96)
        #expect(Classic.ways.first { $0.recipe.name == "soak and press" }?.isSuggested == false)
        #expect(Set(Classic.all.map(\.recipe.id)).count == Classic.all.count)
    }
}
