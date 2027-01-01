import Foundation
import Model

extension HowItWent {
    /// What the analysis says about a brew, in the numbers the app shows. Raw readings never come along.
    public init(_ brew: Brew, _ recording: Recording, points: Int = 400) {
        let a = Analysis(brew: brew, recording: recording), zero = brew.from, isShot = brew.method.weighsBeverage
        func at(_ t: Double) -> Double { Self.short(max(t - zero, 0)) }
        func known(_ v: Double?, _ r: ClosedRange<Double>) -> Double? { v.flatMap { $0.isFinite && r.contains($0) ? Self.short($0) : nil } }
        self.init(method: brew.method, duration: Self.short(max(brew.duration, 0)))
        methodName = brew.methodName; dose = brew.dose; temperature = brew.temperature
        finalWeight = known(brew.finalWeight, 0...10_000); ice = brew.ice?.grams; addedWater = brew.addedWater?.grams; beverage = brew.beverage; tds = brew.tds; targetRatio = brew.recipe == nil ? brew.targetRatio : nil
        setup = brew.used
        daysSinceRoast = brew.coffee?.daysSinceRoast; daysFrozen = brew.coffee?.daysFrozen; fromFrozen = brew.coffee?.fromFrozen ?? false
        changes = brew.differences; tasting = brew.tasting.flatMap { $0.isEmpty ? nil : $0 }; notes = brew.notes

        let start = isShot ? a.marks?.begin ?? a.marks?.firstPressure ?? zero : zero
        firstDrip = a["firstDrip"].map { m in at(m.value + (m.nature == .measured ? zero : start)) }
        if let d = a["drawdown"], let last = a.pours.last { drawdownEnd = at(last.to + d.value) }
        pours = a.pours.prefix(60).map { p in
            let planned = Pour.Planned(start: p.plannedStart, total: p.plannedTotal, flow: p.plannedFlow)
            return Pour(from: at(p.from), to: at(p.to), total: known(max(p.total, 0), 0...10_000) ?? 0, added: known(max(p.added, 0), 0...10_000), flow: known(p.averageFlow, 0...100), planned: planned == .init() ? nil : planned)
        }
        stages = a.stages.prefix(60).map { s in
            var new = Stage(from: at(s.from), to: at(s.to), name: s.name)
            new.total = known(s.total.map { max($0, 0) }, 0...10_000); new.gained = known(s.gained, 0...10_000); new.pressure = known(s.averagePressure.map { max($0, 0) }, 0...20); new.flow = known(s.averageFlow, 0...100)
            let planned = Stage.Planned(duration: s.plannedDuration, total: s.plannedTotal)
            new.planned = planned == .init() ? nil : planned
            return new
        }
        let end = brew.duration > 0 ? brew.to : .infinity
        var lines = Lines()
        lines.weight = Self.thin(a.curve.map { .init($0.t - zero, $0.grams) }, points, -1000...10_000)
        lines.flow = Self.thin(a.curve.map { .init($0.t - zero, $0.flow) }, points, -100...100)
        var bars: [Point] = []
        for p in recording.steadyPressure where p.t >= zero && p.t <= end {
            if let last = bars.last, p.t - zero - last.t > 1 { bars.append(.init((last.t + p.t - zero) / 2, nil)) }
            bars.append(.init(p.t - zero, p.bar))
        }
        lines.pressure = Self.thin(bars, points, -1...20)
        curve = lines.isEmpty ? nil : lines
    }

    private static func short(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    /// Few enough points for a page. Every gap stays, and every piece keeps its first and last point.
    private static func thin(_ all: [Point], _ most: Int, _ range: ClosedRange<Double>) -> [Point] {
        var pieces: [[Point]] = [[]]
        for p in all { if let v = p.value, v.isFinite, range.contains(v) { pieces[pieces.count - 1].append(p) } else if !pieces[pieces.count - 1].isEmpty { pieces.append([]) } }
        pieces.removeAll(where: \.isEmpty)
        // A hundred gaps are a broken connection, and then only the long pieces say something.
        if pieces.count > most / 8 { let long = Set(pieces.indices.sorted { pieces[$0].count > pieces[$1].count }.prefix(most / 8)); pieces = pieces.enumerated().filter { long.contains($0.offset) }.map(\.element) }
        func taken(_ every: Int) -> [Point] {
            var out: [Point] = []
            func add(_ t: Double, _ v: Double?) { let t = short(max(t, 0)); if t > out.last?.t ?? -1 { out.append(.init(t, v.map(short))) } }
            for p in pieces {
                if let last = out.last { add((last.t + p[0].t) / 2, nil) }
                for (i, x) in p.enumerated() where i % every == 0 || i == p.count - 1 { add(x.t, x.value) }
            }
            return out
        }
        var every = max(all.count / most, 1), out = taken(every)
        while out.count > most { every += 1; out = taken(every) }
        return out.filter { $0.value != nil }.count > 1 ? out : []
    }
}

extension Brew {
    /// Everything it was made with: what was set for it, and what its recipe says where nobody set anything.
    public var used: Setup {
        var s = setup
        if let g = grinder { s.grinder = Link(id: g.id, name: g.name); s.burrs = g.burrs ?? s.burrs }
        if let b = brewer { s.brewer = Link(id: b.id, name: b.name) }
        if let w = water { s.water = Link(id: w.id, name: w.name) }
        return recipe.map { Setup(filling: s, from: $0.setup) } ?? s
    }
}

public extension HowItWent {
    /// The person's own brew as a recipe of its own. Nil when too little was measured.
    func recipe(of b: Brew) -> Recipe? {
        guard canBecomeRecipe(following: b.recipe), b.recordedIn == nil || !pours.isEmpty || curve != nil else { return nil }
        var r = recipe(named: (b.recipe?.name ?? b.coffee?.name).map { tr("\($0), as brewed") } ?? tr("as brewed"), following: b.recipe, coffee: b.coffee.map { Link(id: $0.id, name: $0.name) })
        for i in r.steps.indices { r.steps[i].id = UUID() }
        r.source = b.recipe.map { Source(.adaptation, credit: $0.source.credit.map { c in "“\(b.recipe!.name)”, \(c)" } ?? "“\($0.name)”", link: $0.source.link) } ?? Source(.personal)
        return r.problems().isEmpty ? r : nil
    }
}
