import Foundation
import Testing
@testable import Model

struct VariationTests {
    /// Bloom to 50, swirl, wait until 40, pour to 150, wait, pour to 240, swirl, drawdown.
    let base = Seeds.recipes[0]

    @Test func `only what differs is kept, and the rest follows the recipe`() {
        var v = Variation(of: base); v.temperature = 96; v.setup.grind = "56"
        let r = base.with(v)
        #expect(r.temperature == 96 && r.setup.grind == "56" && r.setup.grinder == base.setup.grinder && r.steps == base.steps && r.id == base.id)
        // The recipe is corrected later: its other values come through, the variation's own stay.
        var later = base; later.dose = 16; later.temperature = 90
        #expect(later.with(v).dose == 16 && later.with(v).temperature == 96)
        #expect(base.changes(to: r).map(\.short) == ["96 °C", "grind 56"])
    }

    @Test func `a longer wait moves what comes after it`() {
        var v = Variation(of: base), c = StepChange(base.steps[2].id); c.duration = 30; v.steps = [c]
        let r = base.with(v)
        #expect(r.steps[2].duration == 30)
        #expect(zip(r.steps, base.steps).dropFirst(3).allSatisfy { $0.start == $1.start! + 5 })
        #expect(r.time == Span(155, 200) && r.problems().isEmpty)
        // One change, in one line.
        #expect(base.changes(to: r).map(\.short) == ["bloom wait 30 s"])
    }

    @Test func `another amount changes every pour and reads as one change`() {
        var v = Variation(of: base); v.water = 300
        let r = base.with(v)
        #expect(r.steps.compactMap(\.target) == [62.5, 187.5, 300] && r.problems().isEmpty)
        #expect(base.changes(to: r).map(\.short) == ["300 g water"])
    }

    @Test func `leaving out a swirl keeps the times`() {
        var v = Variation(of: base), c = StepChange(base.steps[1].id); c.skip = true; v.steps = [c]
        let r = base.with(v)
        #expect(r.steps.count == base.steps.count && r.steps[1].kind == .wait && r.steps[3].start == base.steps[3].start)
    }

    static let edits: [@Sendable (inout Recipe) -> Void] = [
        { _ in }, { $0.dose = 14 }, { $0.temperature = 91; $0.setup.speed = 700 }, { $0 = $0.scaled(to: 200) }, { $0 = $0.scaled(to: 280); $0.dose = 17.5 },
        { $0.steps[2].duration = 35; for i in 3..<8 { $0.steps[i].start! += 10 } }, { $0.steps[3].target = 140 }, { $0.steps[3].start = 45 },
        { $0.steps[0].flow = FlowTarget(6); $0.steps[0].duration = 8 }, { $0.steps[5].height = Span(6, 8); $0.steps[6].strength = .strong; $0.time = Span(100, 120) },
        { $0.steps.remove(at: 6) }, { $0.steps.insert(Step(.handsOn, start: 62, duration: 5), at: 4) }, { $0.steps[0].style = nil }, { $0.steps.swapAt(0, 1) },
        { $0.setup.slowFeeding = SlowFeeding(feeder: "x", setting: "4"); $0.setup.accessories = [UsedAccessory(name: "screen")] },
    ]
    @Test(arguments: edits.indices) func `whatever someone edits comes back exactly`(_ i: Int) {
        var edited = base; Self.edits[i](&edited)
        var v = Variation(of: base); v.take(edited, over: base)
        #expect(base.with(v) == edited)
        #expect(v.isPlain == (i == 0))
        // Editing again starts from the whole and must not pile up.
        var again = v; again.take(base.with(v), over: base)
        #expect(again == v)
        #expect(base.changes(to: edited).isEmpty == (i == 0))
        // Through storage.
        #expect(try! JSON.decoder().decode(Variation.self, from: JSON.encoder().encode(v)) == { var x = v; x.created = $0.created; x.updated = $0.updated; return x }(try! JSON.decoder().decode(Variation.self, from: JSON.encoder().encode(v))))
    }

    @Test func `it moves to a newer version of its recipe`() {
        var v = Variation(of: base), c = StepChange(base.steps[3].id); c.target = 140; v.steps = [c]; v.temperature = 95
        var next = base.nextVersion(); next.setup.grind = "60"
        let m = v.moved(from: base, to: next)
        #expect(m.base.id == next.id && next.with(m).steps[3].target == 140 && next.with(m).setup.grind == "60" && m.temperature == 95)
        next.steps.removeLast()
        #expect(next.with(v.moved(from: base, to: next)).steps.compactMap(\.target) == [50, 140, 240])
    }

    @Test func `as a recipe of its own it stands alone`() {
        var v = Variation(of: base); v.number = 4; v.temperature = 96
        let r = base.own(from: v)
        #expect(r.id != base.id && r.name == "three clear pours, day 4" && r.temperature == 96 && !r.validated && r.parent == nil)
        #expect(Set(r.steps.map(\.id)).isDisjoint(with: base.steps.map(\.id)))
    }

    @Test func `a brew says what it did differently`() {
        var b = Brew(); b.recipe = base; b.dose = 15; b.temperature = 98
        #expect(b.differences.isEmpty)
        b.temperature = 96; b.setup.grind = "60"; b.setup.filter = "tabbed"
        #expect(b.differences.map(\.short) == ["96 °C", "grind 60"])
        // A variation's change, and then another on top: compared with what the recipe said.
        b.changes = [FieldChange("temperature", from: "98 °C", to: "97 °C")]; b.recipe?.temperature = 97
        #expect(b.differences.first == FieldChange("temperature", from: "98 °C", to: "96 °C"))
        b.temperature = 98
        #expect(b.differences.map(\.short) == ["grind 60"])
    }
}

struct ThingTests {
    @Test func `a machine says which recipes don't suit it`() {
        var m = Brewer(name: "m", use: .espresso)
        #expect(m.misfits(.starter(.turbo)).isEmpty && m.can.setsPressure)
        m.abilities = Abilities()
        #expect(m.misfits(.starter(.turbo)).count == 1 && m.misfits(.starter(.espresso)).isEmpty && !m.can.setsPressure)
        m.abilities?.setsPressure = true; m.abilities?.most = 30
        #expect(m.misfits(.starter(.turbo)) == ["it makes 40 g, and this machine makes 30 ml at most"])
        #expect(Brewer(name: "v60").misfits(.starter(.turbo)).isEmpty)
    }

    @Test func `a step that waited for a pressure still ends on a machine that can't set one`() {
        var r = Recipe.starter(.turbo), s = Step(.stage, name: "rise")
        s.pressure = Curve(along: .time, [.init(0, 0), .init(5, 6)]); s.advance = .pressure; s.advancePressure = 6; s.longest = 12
        r.steps.insert(s, at: 0)
        var m = Brewer(name: "m", use: .espresso); m.abilities = Abilities()
        let new = r.adapted(to: m, with: Setup(), made: nil, keepsDepth: false).recipe.steps[0]
        #expect(new.ends == .time && new.duration == 12 && new.longest == nil && new.pressure == nil)
    }

    @Test(arguments: [(614.2, 402.0, 240.0, nil as CupWeight.Doubt?), (390, 402, 240, .lighterThanEmpty), (402.3, 402, 240, .nothing), (500, 402, 240, .littleForWater), (760, 402, 240, .moreThanWater), (639, 402, 240, .almostAllWater)])
    func `a weight that can't be right is noticed`(_ full: Double, _ empty: Double, _ water: Double, _ doubt: CupWeight.Doubt?) {
        #expect(CupWeight(full: full, empty: empty).doubt(water: water, dose: 15) == doubt)
    }

    @Test func `extraction of a pour-over uses the coffee in the cup, not the water`() {
        var b = Brew(); b.dose = 15; b.finalWeight = 240; b.tds = 1.4
        #expect(b.extraction == nil)
        b.beverage = 212.2
        #expect(abs(b.extraction! - 19.805) < 0.01)
    }

    @Test func `words on old equipment become accessories, one for each name`() {
        var a = Grinder(name: "a"), b = Grinder(name: "b"), m = Brewer(name: "m"); a.slowFeeder = "CremaLoop"; b.slowFeeder = "cremaloop "; m.accessories = ["puck screen", ""]
        let one = AccessoryWords.split(&a, known: [])!, two = AccessoryWords.split(&b, known: [one])!
        #expect(one.id == two.id && two.goesWith.count == 2 && two.use == .slowFeeder && a.slowFeeder == nil && !two.isUsual)
        #expect(AccessoryWords.split(&m, known: [two]).map(\.name) == ["puck screen"] && m.accessories.isEmpty)
    }
}
