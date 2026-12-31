import Foundation

public extension Recipe {
    /// What the scale is meant to say at the end: water poured, or beverage for espresso. Ice and added water aren't in it.
    var output: Double? { method.weighsBeverage ? yield : (water ?? yield) }

    /// The same recipe for another amount of water or beverage. Every pour grows by the same part at the same flow,
    /// so a pour takes a little longer. A wait after it gets shorter, and what comes after the wait keeps its time.
    func scaled(to amount: Double) -> Recipe {
        guard let now = output, now > 0, amount > 0, amount.isFinite, abs(amount - now) > 0.001 else { return self }
        let part = amount / now
        func grams(_ g: Double) -> Double { abs(g - now) < 0.001 ? amount : (g * part * 10).rounded() / 10 }
        var new = self, late = 0.0
        if method.weighsBeverage || water == nil { new.yield = amount } else { new.water = amount }
        new.ice = ice.map { ($0 * part).rounded() }; new.addedWater = addedWater.map { ($0 * part).rounded() }
        for i in new.steps.indices {
            new.steps[i].target = steps[i].target.map(grams)
            new.steps[i].until = steps[i].until.map { $0.when == .weight ? Ending(.weight, $0.value.map(grams)) : $0 }
            if let c = steps[i].pressure, c.along == .yield { new.steps[i].pressure?.points = c.points.map { .init($0.at * part, $0.value) } }
            if let c = steps[i].flowCurve, c.along == .yield { new.steps[i].flowCurve?.points = c.points.map { .init($0.at * part, $0.value) } }
            guard !method.weighsBeverage else { continue }
            if let s = steps[i].start { new.steps[i].start = ((s + late) * 10).rounded() / 10 }
            guard let length = steps[i].duration else { continue }
            if steps[i].kind == .pour {
                let longer = (length * part * 10).rounded() / 10
                late += longer - length; new.steps[i].duration = longer
            } else if steps[i].kind == .wait, late != 0 {
                let rest = max(length - late, 0)
                late = rest > 0 ? 0 : late - length
                new.steps[i].duration = (rest * 10).rounded() / 10
            }
        }
        if abs(late) >= 0.5, let t = time { new.time = Span(t.low + late.rounded(), t.high + late.rounded()) }
        return new
    }

    /// The next version, with what a brew really used filled in. The step before is kept as it was.
    func nextVersion(using brew: Brew) -> Recipe {
        var new = nextVersion()
        if let d = brew.dose { new.dose = d }
        if let t = brew.temperature { new.temperature = t }
        var s = brew.setup
        if let g = brew.grinder { s.grinder = Link(id: g.id, name: g.name); s.burrs = g.burrs ?? s.burrs }
        if let b = brew.brewer { s.brewer = Link(id: b.id, name: b.name) }
        if let w = brew.water { s.water = Link(id: w.id, name: w.name) }
        // A setting nobody wrote down for the brew is taken from the recipe, not lost.
        new.setup = Setup(filling: s, from: setup)
        new.keepNotes(on: madeOn)
        return new
    }
}

public extension Setup {
    init(filling mine: Setup, from other: Setup) {
        self = mine
        brewer = mine.brewer ?? other.brewer; filter = mine.filter ?? other.filter; grinder = mine.grinder ?? other.grinder
        burrs = mine.burrs ?? (mine.grinder == nil || mine.grinder?.name == other.grinder?.name ? other.burrs : nil)
        grind = mine.grind ?? other.grind; speed = mine.speed ?? other.speed; slowFeeding = mine.slowFeeding ?? other.slowFeeding; water = mine.water ?? other.water
        preinfusion = mine.preinfusion ?? other.preinfusion; pressure = mine.pressure ?? other.pressure; accessories = mine.accessories.isEmpty ? other.accessories : mine.accessories
        heatLevel = mine.heatLevel ?? (mine.brewer == nil || mine.brewer?.name == other.brewer?.name ? other.heatLevel : nil)
    }
}
