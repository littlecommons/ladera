import Foundation
import Testing
@testable import Model

/// The endings of a stage, next to the older fields that said the same.
struct EndingWordsTests {
    func stage(_ list: Ending...) -> Step { var s = Step(.stage, name: "press"); s.end(when: list); return s }

    @Test func `an older recipe reads the same and says so in one sentence`() {
        var s = Step(.stage, name: "press", duration: 8); s.advance = .pressure; s.advancePressure = 7.5; s.longest = 10; s.target = 12
        #expect(s.endings.words == "until 7.5 bar, at 12 g, or after 10 seconds")
        s = Step(.stage, name: "soak"); s.advance = .firstDrip; #expect(s.endings.words == "until the first drops, or after 30 seconds" && s.usualTime == 30)
        s = Step(.stage, name: "out", target: 40); s.advance = .weight; #expect(s.endings.first == Ending(.weight, 40) && s.limit == 45)
        s = Step(.stage, name: "fill", duration: 1); #expect(s.endings.words == "after 1 second" && s.usualTime == nil)
        s = Step(.stage, name: "x"); s.advance = .manual; #expect(s.endings.isEmpty && s.endings.words == "until you tap" && s.limit == nil)
    }

    @Test func `what the older fields can say stays in them`() {
        let plain = stage(Ending(.pressureOver, 7.5), Ending(.weight, 12), Ending(.time, 10))
        #expect(plain.until.isEmpty && plain.advance == .pressure && plain.advancePressure == 7.5 && plain.target == 12 && plain.longest == 10)
        // This is new, so an older ladera gets the nearest it knows.
        let fall = stage(Ending(.pressureUnder, 4), Ending(.weight, 30))
        #expect(fall.until.count == 2 && fall.advance == .weight && fall.target == 30 && fall.endings.words == "until it falls under 4 bar, at 30 g, or after 15 seconds")
        #expect(stage(Ending(.pressureUnder, 4), Ending(.time, 20)).ends == .time)
        let both = stage(Ending(.firstDrip), Ending(.pressureOver, 3), Ending(.time, 15))
        #expect(both.until.count == 3 && both.advance == .firstDrip && both.longest == 15)
    }

    @Test func `every list goes in and comes out the same`() {
        let some = [Ending(.time, 9), Ending(.weight, 20), Ending(.pressureOver, 6), Ending(.pressureUnder, 3), Ending(.firstDrip)]
        for a in some { for b in some where b.when != a.when { for c in some where c.when != a.when && c.when != b.when {
            let s = stage(a, b, c)
            #expect(s.endings.first == a && Set(s.endings).isSuperset(of: [a, b, c]) && s.limit != nil, "\(s.endings.words)")
        } } }
    }

    @Test func `another dose changes the grams and nothing else`() {
        var r = Recipe(name: "a", method: .lever, dose: 18); r.yield = 36; r.steps = [stage(Ending(.pressureUnder, 4), Ending(.weight, 30), Ending(.time, 20))]
        #expect(r.scaled(to: 18).steps[0].until == [Ending(.pressureUnder, 4), Ending(.weight, 15), Ending(.time, 20)])
    }

    @Test func `a variation changes a list and can be taken back`() throws {
        var r = Recipe(name: "a", method: .lever, dose: 18); r.yield = 36
        r.steps = [stage(Ending(.pressureUnder, 4), Ending(.weight, 30), Ending(.time, 20)), Step(.stage, name: "ease off", target: 36)]
        // One of the older fields means the entry in the list.
        var c = StepChange(r.steps[0].id); c.target = 25; var v = Variation(of: r); v.steps = [c]
        #expect(r.with(v).steps[0].until == [Ending(.pressureUnder, 4), Ending(.weight, 25), Ending(.time, 20)])
        #expect(r.changes(to: r.with(v)).filter { $0.name.contains("goes on") }.count == 1, "\(r.changes(to: r.with(v)))")
        // A whole new list.
        c = StepChange(r.steps[0].id); c.until = [Ending(.pressureUnder, 3), Ending(.time, 20)]; v.steps = [c]
        let other = r.with(v); #expect(other.steps[0].until == c.until && other.steps[0].target == nil)
        // The same found from two recipes, also back to a plain ending.
        func found(_ new: Recipe) -> Recipe { var v = Variation(of: r); v.take(new, over: r); return r.with(v) }
        #expect(found(other).steps == other.steps)
        var plain = r; plain.steps[0].end(when: [Ending(.pressureOver, 8), Ending(.time, 12)]); #expect(found(plain).steps == plain.steps)
        // A stage that ends by its time alone, made longer.
        var timed = r; timed.steps[0].end(when: [Ending(.time, 9), Ending(.pressureOver, 6)]); var longer = timed; longer.steps[0].end(when: [Ending(.time, 12), Ending(.pressureOver, 6)])
        var w = Variation(of: timed); w.take(longer, over: timed); #expect(timed.with(w).steps[0].endings == longer.steps[0].endings)
        c = StepChange(timed.steps[0].id); c.duration = 14; w.steps = [c]; w.ownSteps = []; #expect(timed.with(w).steps[0].endings.first == Ending(.time, 14))
        let again = try JSON.decoder().decode(Variation.self, from: JSON.encoder().encode(v)); #expect(r.with(again) == other)
    }

    @Test func `a machine that can't press so hard gets endings it can reach`() {
        var r = Recipe(name: "a", method: .lever, dose: 18); var s = stage(Ending(.pressureOver, 9), Ending(.firstDrip), Ending(.time, 20)); s.pressure = .constant(9); r.steps = [s]
        #expect(r.steps[0].until.count == 3 && r.problems().filter { $0.contains("press") }.isEmpty)
    }

    @Test func `mistakes in a list are said`() {
        func problems(_ list: [Ending], _ kind: Step.Kind = .stage) -> String { var s = Step(kind, name: "press", target: 20); s.until = list; var r = Recipe(name: "a", method: .lever, dose: 18); r.steps = [s]; return r.problems().joined(separator: ". ") }
        #expect(problems([Ending(.time, 3), Ending(.time, 5)]).contains("twice") && problems([Ending(.weight)]).contains("how much") && problems([Ending(.time, 3)], .pour).contains("only those can have a list"))
        #expect(problems([Ending(.time, 3), Ending(.weight, 5), Ending(.firstDrip), Ending(.pressureOver, 5)]).contains("more than 3") && !problems([Ending(.firstDrip), Ending(.time, 5)]).contains("end"))
    }

    @Test func `an ending from a later version is left out, not the recipe`() throws {
        var s = try JSON.encoder().encode(stage(Ending(.pressureUnder, 4), Ending(.time, 20)))
        s = Data(String(decoding: s, as: UTF8.self).replacing("pressureUnder", with: "moonPhase").utf8)
        #expect(try JSON.decoder().decode(Step.self, from: s).until == [Ending(.time, 20)])
        // Without a list nothing new is written, so files of older recipes stay as they are.
        #expect(!String(decoding: try JSON.encoder().encode(Step(.stage)), as: UTF8.self).contains("until"))
    }

    @Test func `flow and pouring read as plain sentences, flow with one decimal`() {
        #expect(stage(Ending(.flowOver, 2), Ending(.weight, 26), Ending(.time, 25)).endings.words == "until more than 2.0 g/s run into the cup, at 26 g, or after 25 seconds")
        #expect(stage(Ending(.pressureOver, 8), Ending(.flowUnder, 1.25), Ending(.time, 25)).endings.words.contains("under 1.2 g/s") || stage(Ending(.pressureOver, 8), Ending(.flowUnder, 1.25), Ending(.time, 25)).endings.words.contains("under 1.3 g/s"))
        var w = Step(.wait, duration: 25); w.end(when: [Ending(.pour), Ending(.time, 32)])
        #expect(w.endings.words == "until you pour again, or after 32 seconds" && w.duration == 25 && w.limit == 32)
        w.end(when: [Ending(.pour)]); #expect(w.until == [Ending(.pour)] && w.endingWords() == "until you pour again, or after 25 seconds")
        w.end(when: []); #expect(w.until.isEmpty && w.advance == .manual)
        // A wait without a list stays what it was, on the recipe's clock.
        #expect(Step(.wait, duration: 25).endings.isEmpty)
    }

    @Test func `a start nobody can know isn't given`() {
        var a = stage(Ending(.firstDrip)), b = stage(Ending(.pressureOver, 8)); a.duration = nil; b.duration = 5
        var r = Recipe(name: "a", method: .lever, dose: 18); r.steps = [b, a, b, b]
        #expect(r.plan().map(\.knowsStart) == [true, true, false, false])
        r.steps[3].start = 40; #expect(r.plan().map(\.knowsStart) == [true, true, false, true])
    }

    @Test func `a pour can't end a stage, and no pressure ends a wait`() {
        var a = Step(.stage, name: "press"); a.until = [Ending(.pour)]; var b = Step(.wait, name: "bloom", duration: 20); b.until = [Ending(.pressureOver, 3)]
        var r = Recipe(name: "a", method: .lever, dose: 18); r.steps = [a, b]
        #expect(r.problems().filter { $0.contains("can't end by") }.count == 2)
    }

    @Test func `a variation can make a soak longer`() {
        var r = Recipe(name: "soaked", method: .pourOver, dose: 15); r.water = 240
        var w = Step(.wait, name: "soak"); w.end(when: [Ending(.time, 40)]); r.steps = [Step(.pour, duration: 20, target: 240), w, Step(.drawdown)]
        var c = StepChange(w.id); c.duration = 60; var v = Variation(of: r); v.steps = [c]
        #expect(r.with(v).steps[1].until == [Ending(.time, 60)] && r.with(v).plan()[2].start == 80)
        var new = r; new.steps[1].end(when: [Ending(.pour), Ending(.time, 50)]); v = Variation(of: r); v.take(new, over: r); #expect(r.with(v).steps == new.steps)
    }
}
