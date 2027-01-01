import Foundation

/// A brew as it went, without the person: no date, bag, place or device, and no raw readings. It is what a link to a brew
/// carries, and what a recipe is made from when somebody wants to brew the same again. Times are seconds from the start of the brew.
public struct HowItWent: Codable, Hashable, Sendable {
    public var method: BrewMethod
    public var methodName: String?
    public var duration: Double
    public var dose, temperature: Double?
    /// Water poured, or beverage for a shot.
    public var finalWeight: Double?
    public var ice, addedWater, beverage, tds, targetRatio: Double?
    /// What was really used.
    public var setup: Setup?
    public var daysSinceRoast, daysFrozen: Int?
    public var fromFrozen = false
    /// What was done differently from the recipe.
    public var changes: [FieldChange] = []
    public var firstDrip, drawdownEnd: Double?
    public var pours: [Pour] = []
    public var stages: [Stage] = []
    public var curve: Lines?
    public var tasting: Tasting?
    public var notes: String?
    public init(method: BrewMethod, duration: Double) { self.method = method; self.duration = duration }

    public struct Pour: Codable, Hashable, Sendable {
        public var from, to, total: Double
        public var added, flow: Double?
        public var planned: Planned?
        public struct Planned: Codable, Hashable, Sendable {
            public var start, total, flow: Double?
            public init(start: Double? = nil, total: Double? = nil, flow: Double? = nil) { self.start = start; self.total = total; self.flow = flow }
        }
        public init(from: Double, to: Double, total: Double, added: Double? = nil, flow: Double? = nil, planned: Planned? = nil) { self.from = from; self.to = to; self.total = total; self.added = added; self.flow = flow; self.planned = planned }
    }
    public struct Stage: Codable, Hashable, Sendable {
        public var from, to: Double
        public var name: String?
        public var total, gained: Double?
        /// Averages.
        public var pressure, flow: Double?
        public var planned: Planned?
        public struct Planned: Codable, Hashable, Sendable {
            public var duration, total: Double?
            public init(duration: Double? = nil, total: Double? = nil) { self.duration = duration; self.total = total }
        }
        public init(from: Double, to: Double, name: String? = nil) { self.from = from; self.to = to; self.name = name }
    }
    public struct Lines: Codable, Hashable, Sendable {
        public var weight, flow, pressure: [Point]
        public init(weight: [Point] = [], flow: [Point] = [], pressure: [Point] = []) { self.weight = weight; self.flow = flow; self.pressure = pressure }
        public var isEmpty: Bool { weight.isEmpty && flow.isEmpty && pressure.isEmpty }
    }
    /// Written `[12.4, 180.5]`. No value is a gap, where somebody held the brewer, and never a zero.
    public struct Point: Codable, Hashable, Sendable {
        public var t: Double
        public var value: Double?
        public init(_ t: Double, _ value: Double?) { self.t = t; self.value = value }
        public init(from decoder: any Decoder) throws { var c = try decoder.unkeyedContainer(); t = try c.decode(Double.self); value = try c.decodeIfPresent(Double.self) }
        public func encode(to encoder: any Encoder) throws { var c = encoder.unkeyedContainer(); try c.encode(t); if let value { try c.encode(value) } else { try c.encodeNil() } }
    }

    /// Water for each gram of coffee, with ice and later water. For a shot, the beverage.
    public var ratio: Double? {
        guard let dose, dose > 0, let w = method.weighsBeverage ? beverage ?? finalWeight : finalWeight else { return nil }
        return (w + (method.weighsBeverage ? 0 : (ice ?? 0) + (addedWater ?? 0))) / dose
    }
    public var extraction: Double? {
        guard let tds, let dose, dose > 0, let out = beverage ?? (method.weighsBeverage ? finalWeight : nil) else { return nil }
        return tds * out / dose
    }
}

// MARK: - A recipe from it

private func whole(_ v: Double) -> Double { v.rounded() }
private func tenth(_ v: Double) -> Double { (v * 10).rounded() / 10 }
private func half(_ v: Double) -> Double { (v * 2).rounded() / 2 }

public extension HowItWent {
    /// Whether enough of it was measured to say how to do it again. A brew without a scale only knows its settings.
    func canBecomeRecipe(following recipe: Recipe? = nil) -> Bool {
        guard (dose ?? recipe?.dose ?? 0) > 0 else { return false }
        if !method.weighsBeverage { return !pours.isEmpty }
        return !stages.isEmpty || curve?.pressure.isEmpty == false || duration >= 5 && (beverage ?? finalWeight ?? 0) > 0
    }

    /// The same brew as a recipe: the amounts, pours and stages as they really were, rounded to what a person can follow.
    /// What nothing measures, such as swirls, heights and notes, comes from the recipe that was followed. Steps keep their
    /// ids, so the new one can be told as a variation of the old one.
    func recipe(named name: String, following old: Recipe?, coffee: Link? = nil) -> Recipe {
        var r = old ?? Recipe(name: name, method: method, dose: dose ?? 0)
        r.id = UUID(); r.name = name; r.method = method; r.methodName = methodName
        r.version = 1; r.parent = nil; r.changes = nil; r.validated = false; r.validationNote = nil; r.favorite = false; r.sharedFrom = nil; r.archived = nil
        r.created = .now; r.updated = .now; r.coffee = coffee ?? old?.coffee
        r.dose = dose.map(tenth) ?? r.dose; r.temperature = temperature ?? r.temperature
        r.setup = setup ?? r.setup
        if let old { r.keepNotes(on: old.madeOn) }
        if method.weighsBeverage {
            r.yield = (beverage ?? finalWeight).map(tenth) ?? r.yield; r.steps = shotSteps(old, yield: r.yield)
            r.time = { $0 > 0 ? Span($0, $0) : old?.time }(r.steps.compactMap(\.duration).reduce(0, +))
        } else {
            r.ice = ice.map(whole); r.addedWater = addedWater.map(whole)
            r.steps = pourSteps(old); r.water = r.steps.compactMap(\.target).max() ?? finalWeight.map(whole); r.yield = nil
            r.time = duration > 0 ? Span(whole(duration), whole(duration)) : old?.time
        }
        return r
    }

    // MARK: Pours

    private func pourSteps(_ old: Recipe?) -> [Step] {
        var reached = 0.0, clock = 0.0
        let real = pours.sorted { $0.from < $1.from }.enumerated().map { i, p -> (from: Double, to: Double, total: Double, flow: Double) in
            // Nobody waits a second before the first water.
            let from = i == 0 && p.from < 1.5 ? 0 : max(whole(p.from), clock), to = max(whole(p.to), from + 1)
            let isLast = i == pours.count - 1, total = max(whole(isLast ? finalWeight ?? p.total : p.total), reached)
            reached = total; clock = to
            return (from, to, total, tenth(p.flow ?? (p.added ?? 0) / max(p.to - p.from, 0.1)))
        }
        let plan = old?.plan() ?? [], asked = plan.indices.filter { plan[$0].step.kind == .pour }, same = matches(real.map(\.total), asked.map { plan[$0].to })
        /// What the recipe has after a pour and before the next one. Before the first one for nil.
        func between(_ k: Int?) -> ArraySlice<PlannedStep> {
            guard let first = asked.first else { return [] }
            guard let k else { return plan[..<first] }
            return plan[(asked[k] + 1)..<(k + 1 < asked.count ? asked[k + 1] : plan.count)]
        }
        var out: [Step] = same.first == .some(0) ? fill(between(nil), from: 0, to: real[0].from, isLast: false) : []
        for (i, p) in real.enumerated() {
            var s = same[i].map { plan[asked[$0]].step } ?? Step(.pour)
            // The first little water has a name everywhere.
            if same[i] == nil, i == 0, real.count > 1, let d = dose ?? old?.dose, p.total <= d * 4 { s.name = tr("bloom") }
            s.start = p.from; s.duration = p.to - p.from; s.target = p.total; s.flow = p.flow > 0 ? FlowTarget(min(p.flow, 50)) : nil; s.advance = nil; s.longest = nil
            out.append(s)
            let isLast = i == real.count - 1
            out += fill(same[i].map { between($0) } ?? [], from: p.to, to: isLast ? max(whole(duration), p.to) : real[i + 1].from, isLast: isLast)
        }
        return out
    }

    /// Which pour of the recipe each real one was. With another number of them the total decides, and some stay without one.
    private func matches(_ real: [Double], _ asked: [Double]) -> [Int?] {
        if real.count == asked.count { return Array(asked.indices) }
        var next = 0
        return real.map { t in
            guard let j = asked.indices.dropFirst(next).first(where: { abs(asked[$0] - t) <= max(8, t * 0.06) }) else { return nil }
            next = j + 1; return j
        }
    }

    /// Puts the recipe's swirls and waits into the time there really was. Hands take as long as the recipe says, and waiting takes the rest.
    private func fill(_ part: ArraySlice<PlannedStep>, from: Double, to: Double, isLast: Bool) -> [Step] {
        let gap = max(to - from, 0)
        func isHands(_ p: PlannedStep) -> Bool { p.step.kind == .handsOn }
        func length(_ p: PlannedStep) -> Double { max(p.end - p.start, 0) }
        let hands = part.filter(isHands).reduce(0) { $0 + length($1) }, squeeze = hands > gap ? gap / hands : 1, rest = gap - hands * squeeze
        let waits = part.filter { !isHands($0) }, waiting = waits.reduce(0) { $0 + length($1) }
        var out: [Step] = [], clock = from
        for p in part {
            var s = p.step; s.start = clock
            if isHands(p) {
                let long = whole(length(p) * squeeze)
                // A valve has to be moved all the same. A swirl nobody had time for didn't happen.
                if long < 1, !(s.action?.movesValve == true || s.action == .press) { continue }
                s.duration = long
            } else {
                let share = waiting > 0 ? length(p) / waiting : 1 / Double(waits.count), long = min(whole(rest * share), to - clock)
                if s.kind == .drawdown { s.duration = nil; clock += max(long, 0); out.append(s); continue }
                if long < 1 { continue }
                s.duration = long; s.until = []; s.advance = nil; s.longest = nil
            }
            clock += s.duration ?? 0
            out.append(s)
        }
        if !isLast, to - clock >= 1 {
            // Rounding, or a recipe that said nothing about it.
            if let i = out.lastIndex(where: { $0.kind == .wait }), i == out.count - 1 { out[i].duration = to - (out[i].start ?? clock) } else { out.append(Step(.wait, start: clock, duration: to - clock)) }
        }
        if isLast, !out.contains(where: { $0.kind == .drawdown }), to - clock >= 1 { out.append(Step(.drawdown, start: clock)) }
        return out
    }

    // MARK: Stages

    private func shotSteps(_ old: Recipe?, yield: Double?) -> [Step] {
        var all = stages.sorted { $0.from < $1.from }; if all.isEmpty { all = [Stage(from: 0, to: duration)] }
        let bars = curve?.pressure.compactMap { p in p.value.map { (t: p.t, bar: $0) } } ?? []
        // The time before any pressure is only the way to the machine.
        if let first = bars.first(where: { $0.bar >= 0.4 })?.t, first > all[0].from, first < all[0].to - 1 { all[0].from = first }
        let asked = old?.steps ?? []
        var next = 0, reached = 0.0
        return all.enumerated().map { i, real in
            let j = all.count == asked.count ? i : asked.indices.dropFirst(next).first { real.name != nil && asked[$0].name == real.name }
            if let j { next = j + 1 }
            let before = j.map { asked[$0] }, isLast = i == all.count - 1
            var s = before ?? Step(.stage)
            s.name = s.name ?? real.name; s.start = nil; s.until = []; s.advance = nil; s.longest = nil; s.advancePressure = nil
            s.duration = max(whole(real.to - real.from), 1); s.target = nil
            guard s.kind == .stage else { return s }
            if isLast, let yield, yield > 0 { s.target = max(yield, reached); s.advance = .weight }
            // A few drops early on would end a stage too soon.
            else if let t = real.total.map(tenth), before?.target != nil || (real.gained ?? 0) >= 5, t >= max(reached, 1) { s.target = t; reached = t }
            var inside = bars.filter { $0.t >= real.from && $0.t <= real.to }.map { (t: $0.t - real.from, bar: max($0.bar, 0)) }
            // How a pump or an arm gets going is nothing to follow.
            if i == 0, inside.count > 4 { let usual = inside.map(\.bar).sorted()[inside.count / 2]; if let up = inside.firstIndex(where: { $0.bar >= usual * 0.8 }), inside[up].t <= 4 { inside.removeFirst(up) } }
            if inside.count > 2 { s.pressure = Curve(Self.shape(inside), tolerance: before?.pressure?.tolerance) }
            else if let p = real.pressure, p >= 0.3 { s.pressure = Curve([.init(0, half(p))], tolerance: before?.pressure?.tolerance) }
            if let f = real.flow.map(tenth), f > 0, before?.flow != nil || before?.flowCurve != nil || s.pressure == nil { s.flow = FlowTarget(min(f, 50)); s.flowCurve = nil }
            return s
        }
    }

    /// The fewest points that tell how the pressure went, in whole seconds and half bars.
    private static func shape(_ all: [(t: Double, bar: Double)]) -> [Curve.Point] {
        let bars = all.map(\.bar), low = bars.min()!, high = bars.max()!
        if high - low <= 0.8 { return [.init(0, half(min(bars.reduce(0, +) / Double(bars.count), 20)))] }
        func few(_ a: Int, _ b: Int, _ off: Double) -> [Int] {
            guard b > a + 1 else { return [] }
            func line(_ i: Int) -> Double { all[a].bar + (all[b].bar - all[a].bar) * (all[i].t - all[a].t) / max(all[b].t - all[a].t, 0.001) }
            let far = ((a + 1)..<b).max { abs(all[$0].bar - line($0)) < abs(all[$1].bar - line($1)) }!
            return abs(all[far].bar - line(far)) > off ? few(a, far, off) + [far] + few(far, b, off) : []
        }
        var off = 0.6, kept = few(0, all.count - 1, off)
        while kept.count > 6 { off *= 1.4; kept = few(0, all.count - 1, off) }
        var out: [Curve.Point] = []
        for i in [0] + kept + [all.count - 1] {
            let p = Curve.Point(out.isEmpty ? 0 : whole(all[i].t), half(min(all[i].bar, 20)))
            if out.last?.at == p.at { if out.count > 1 { out[out.count - 1] = p } } else { out.append(p) }
        }
        return Set(out.map(\.value)).count == 1 ? [.init(0, out[0].value)] : out
    }
}
