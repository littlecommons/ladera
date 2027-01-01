import Foundation
import Model

/// One figure about a brew, with where it comes from.
public struct Metric: Codable, Hashable, Sendable, Identifiable {
    public enum Nature: String, Codable, Sendable {
        /// Read from a device or typed in by the person.
        case measured
        /// Arithmetic on measurements.
        case calculated
        /// Rests on a rule that decides what something was, such as where a pour begins.
        case interpreted
    }
    public var id: String
    public var name: String
    public var value: Double
    public var unit: String
    public var nature: Nature
    public var how: String
    /// The same thing according to the recipe, when it says.
    public var planned: Double?
    public init(_ id: String, _ name: String, _ value: Double, _ unit: String, _ nature: Nature, how: String, planned: Double? = nil) {
        self.id = id; self.name = name; self.value = value; self.unit = unit; self.nature = nature; self.how = how; self.planned = planned
    }
}

public struct PourMeasure: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var from, to: Double
    /// Grams of water added.
    public var added: Double
    /// Total when it ended.
    public var total: Double
    public var averageFlow, peakFlow: Double
    /// Standard deviation of the flow within the pour, first and last half second left out.
    public var flowVariation: Double?
    public var plannedTotal, plannedStart, plannedEnd, plannedFlow: Double?
    /// Seconds without pouring since the pour before.
    public var pause: Double?
    public var duration: Double { to - from }
}

/// One stage of a shot as it really went.
public struct StageMeasure: Codable, Hashable, Sendable, Identifiable {
    /// Which step of the recipe, counted from zero.
    public var id: Int
    public var name: String?
    public var from, to: Double
    /// Beverage that reached the cup in it, and what was in the cup when it ended.
    public var gained, total: Double?
    public var averagePressure, highestPressure, averageFlow: Double?
    /// Average gap to the recipe's targets, whichever way it went.
    public var pressureError, flowError: Double?
    public var plannedDuration, plannedTotal: Double?
    /// What it went on for, when that wasn't what it waited for: "went on after 10 s. 7.5 bar didn't come, the most was 6.1".
    public var why: String?
    public var duration: Double { to - from }
}

/// A point on the calculated curve. Nil values are gaps, not zeros.
public struct CurvePoint: Hashable, Sendable {
    public var t: Double
    public var grams, flow: Double?
    public init(t: Double, grams: Double?, flow: Double?) { self.t = t; self.grams = grams; self.flow = flow }
}

public struct Analysis: Sendable, Hashable {
    public var curve: [CurvePoint]
    public var pours: [PourMeasure]
    public var stages: [StageMeasure]
    public var metrics: [Metric]
    /// Where the brew began and ended, and what the readings say about a shot. Seconds of the recording.
    public var from, to: Double
    public var marks: Marks?
    public subscript(_ id: String) -> Metric? { metrics.first { $0.id == id } }

    /// Rules used below, also given to anyone who gets an export.
    public enum Rule {
        public static let pourFlow = 0.8, pourLength = 0.8, pourGrams = 3.0, joinGap = 1.2, knock = 1.6, firstDrip = 0.4, stillFlowing = 0.3
    }

    public init(brew: Brew, recording: Recording) {
        // Readings after the end are the dripper being carried away.
        var brew = brew; brew.marks = brew.marks(in: recording)
        let curve = Self.curve(recording, excluded: brew.excluded, shot: brew.method.weighsBeverage, from: brew.from, until: brew.duration > 0 ? brew.to : .infinity)
        from = brew.from; to = brew.to; marks = brew.marks
        self.curve = curve
        let beverage = brew.method.weighsBeverage
        let detected = beverage ? [] : brew.pours ?? Self.detectPours(in: curve)
        pours = beverage ? [] : Self.measure(detected, on: curve, recipe: brew.recipe)
        stages = beverage ? Self.stages(brew, recording, curve) : []
        metrics = beverage ? Self.shot(brew, recording, curve) : Self.pourOver(brew, pours, curve)
        // Another app wrote these down, and it doesn't say which came from a scale.
        if brew.duration <= 0, brew.recordedIn != nil { metrics.removeAll { $0.id == "time" } }
        if beverage, !metrics.contains(where: { $0.id == "firstDrip" }), let t = brew.events.first(where: { $0.kind == .firstDrip })?.at { metrics.append(Metric("firstDrip", tr("first drip"), t - brew.from, "s", .measured, how: tr("when you marked it"))) }
        if let app = brew.recordedIn, recording.weight.isEmpty { for i in metrics.indices where metrics[i].nature == .measured { metrics[i].how = tr("as it was written down in \(app)") } }
        if let r = brew.ratio { metrics.append(Metric("ratio", tr("ratio"), r, "", .calculated, how: beverage ? tr("beverage in the cup divided by dry coffee") : brew.besides > 0 ? tr("all the water divided by dry coffee: poured, \([brew.ice.map { _ in tr("ice") }, brew.addedWater.map { _ in tr("added afterwards") }].compactMap { $0 }.joined(separator: tr(" and ")))") : tr("water poured divided by dry coffee"), planned: brew.recipe?.ratio)) }
        if brew.besides > 0, let w = brew.finalWeight, let d = brew.dose, d > 0 { metrics.append(Metric("pouredRatio", tr("ratio through the coffee"), w / d, "", .calculated, how: tr("only the water that was poured, divided by dry coffee"), planned: brew.recipe?.pouredRatio)) }
        if let e = brew.extraction { metrics.append(Metric("extraction", tr("extraction yield"), e, "%", .calculated, how: tr("measured strength (TDS)\(brew.tdsMeter.map { tr(" from \($0.name)") } ?? "") times the coffee in the cup, divided by dry coffee"))) }
    }

    /// Grams after taking off the offset, and flow as the slope of one second around each point.
    /// Excluded stretches, touches and breaks of more than a second have no values.
    public static func curve(_ recording: Recording, excluded: [Exclusion], shot: Bool, from start: Double = 0, until end: Double = .infinity) -> [CurvePoint] {
        let w = recording.weight.filter { $0.t <= end }
        guard !w.isEmpty else { return [] }
        let touches = recording.weightTouches(excluded: excluded, shot: shot, until: end).map { Exclusion(from: $0.from, to: $0.to, reason: .bump) }
        // Each clean stretch is worked out alone, so nothing leaks across a gap.
        var pieces: [[(t: Double, g: Double)]] = [[]], points: [CurvePoint] = []
        var o = 0, x = 0
        let gaps = (excluded + touches.filter { !excluded.contains($0) }).sorted { $0.from < $1.from }
        var offset = recording.offsets.first?.value ?? 0, carried = 0.0, away: Exclusion?
        for r in w {
            while o < recording.offsets.count, recording.offsets[o].at <= r.t { offset = recording.offsets[o].value; o += 1 }
            while x < gaps.count, gaps[x].to < r.t { x += 1 }
            let out = gaps[x...].prefix(3).contains { r.t >= $0.from && r.t < $0.to }
            if out {
                if !(pieces.last!.isEmpty) { pieces.append([]) }
                if shot, let lift = gaps[x...].prefix(3).first(where: { $0.reason == .lifted && r.t >= $0.from && r.t < $0.to }) { away = lift }
                continue
            }
            // A cup that came back with another weight has no more coffee in it. Older recordings don't know that yet.
            if let lift = away, let level = pieces.last(where: { !$0.isEmpty })?.last?.g {
                let change = r.grams - offset - carried - level
                if change < -7 || change > 10 * (lift.to - lift.from) + 3 { carried += change }
            }
            away = nil
            if let last = pieces.last!.last, r.t - last.t > 1 { pieces.append([]) }
            pieces[pieces.count - 1].append((r.t, r.grams - offset - carried))
        }
        for piece in pieces where !piece.isEmpty {
            if let last = points.last?.t { points.append(CurvePoint(t: (last + piece[0].t) / 2, grams: nil, flow: nil)) }
            var low = 0, high = 0
            for i in piece.indices {
                let t = piece[i].t
                while piece[low].t < t - 0.5 { low += 1 }
                while high + 1 < piece.count, piece[high + 1].t <= t + 0.5 { high += 1 }
                let f = FlowMeter.slope(Array(piece[low...max(high, low)]))
                points.append(CurvePoint(t: t, grams: piece[i].g, flow: f))
            }
        }
        return start > 0 ? points.filter { $0.t >= start } : points
    }

    /// A pour is water arriving at 0.8 g/s or more for at least 0.8 s and 3 g. Pauses under 1.2 s don't split it.
    public static func detectPours(in curve: [CurvePoint]) -> [Pour] {
        var found: [Pour] = [], open: Double?, last = 0.0
        func close(_ to: Double) { if let from = open { found.append(Pour(from: from, to: to)) }; open = nil }
        for p in curve {
            guard let f = p.flow else { close(last); continue }
            if f >= Rule.pourFlow { if open == nil { open = p.t }; last = p.t } else { close(last) }
        }
        close(last)
        var joined: [Pour] = []
        for p in found {
            // A swirl parts two pours. A knock while pouring doesn't, and is over sooner than any swirl.
            let hasGap = joined.last.map { j in curve.contains { $0.grams == nil && $0.t > j.to && $0.t < p.from } } ?? true
            if let j = joined.last, p.from - j.to < (hasGap ? Rule.knock : Rule.joinGap) { joined[joined.count - 1].to = p.to } else { joined.append(p) }
        }
        return joined.filter { p in
            guard p.to - p.from >= Rule.pourLength, let a = grams(at: p.from, in: curve), let b = grams(at: p.to, in: curve) else { return false }
            return b - a >= Rule.pourGrams
        }
    }

    public static func grams(at t: Double, in curve: [CurvePoint]) -> Double? {
        var low = 0, high = curve.count
        while low < high { let m = (low + high) / 2; if curve[m].t < t { low = m + 1 } else { high = m } }
        let near = curve[max(low - 2, 0)..<min(low + 2, curve.count)].filter { $0.grams != nil }
        return near.min { abs($0.t - t) < abs($1.t - t) }?.grams ?? curve[..<min(low, curve.count)].last { $0.grams != nil }?.grams
    }

    static func measure(_ pours: [Pour], on curve: [CurvePoint], recipe: Recipe?) -> [PourMeasure] {
        let planned = recipe?.plan().filter { $0.step.kind == .pour } ?? []
        // Pours are only matched with the recipe when there are as many of them.
        let matches = planned.count == pours.count
        var before = 0.0, stopped: Double?
        return pours.sorted { $0.from < $1.from }.enumerated().map { i, p in
            let inside = curve.filter { $0.t >= p.from && $0.t <= p.to }, flows = inside.compactMap(\.flow)
            let end = grams(at: min(p.to + 0.5, curve.last?.t ?? p.to), in: curve) ?? before
            let added = end - before
            let middle = curve.filter { $0.t >= p.from + 0.5 && $0.t <= p.to - 0.5 }.compactMap(\.flow)
            let mean = middle.isEmpty ? 0 : middle.reduce(0, +) / Double(middle.count)
            let spread = middle.count > 4 ? (middle.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(middle.count)).squareRoot() : nil
            defer { before = end; stopped = p.to }
            return PourMeasure(id: p.id, from: p.from, to: p.to, added: added, total: end, averageFlow: p.to > p.from ? added / (p.to - p.from) : 0,
                               peakFlow: flows.max() ?? 0, flowVariation: spread, plannedTotal: matches ? planned[i].to : nil, plannedStart: matches ? planned[i].start : nil, plannedEnd: matches ? planned[i].end : nil,
                               plannedFlow: matches ? planned[i].step.flow?.target : nil, pause: stopped.map { max(p.from - $0, 0) })
        }
    }

    /// Why a stage ended by something else than what it waited for first. Nothing to say when that came.
    private static func why(_ step: Step, _ ended: Ending, _ bars: [Double], _ grams: Double?, _ flows: [Double]) -> String? {
        guard let main = step.endings.first, main.when != ended.when else { return nil }
        func n(_ v: Double?) -> String { Words.number(v ?? 0) }
        let went = switch ended.when {
        case .time: tr("went on after \(n(ended.value)) s")
        case .weight: tr("went on at \(n(ended.value)) g")
        case .pressureOver: tr("went on at \(n(ended.value)) bar")
        case .pressureUnder: tr("went on under \(n(ended.value)) bar")
        case .firstDrip: tr("went on at the first drops")
        case .flowOver: tr("went on over \(Words.flow(ended.value ?? 0)) g/s")
        case .flowUnder: tr("went on under \(Words.flow(ended.value ?? 0)) g/s")
        case .pour: tr("went on when you poured")
        }
        guard let v = main.value else { return main.when == .firstDrip ? tr("\(went). the first drops didn't come") : went }
        switch main.when {
        case .pressureOver:
            guard let most = bars.max() else { return tr("\(went). there was no pressure to see") }
            return most >= v ? tr("\(went). \(n(v)) bar didn't last") : tr("\(went). \(n(v)) bar didn't come, the most was \(n(most))")
        case .pressureUnder:
            guard let least = bars.min() else { return tr("\(went). there was no pressure to see") }
            return least < v ? tr("\(went). it wasn't under \(n(v)) bar for long enough") : tr("\(went). it didn't fall under \(n(v)) bar, the least was \(n(least))")
        case .weight: return grams.map { tr("\(went). \(n(v)) g weren't there yet, only \(n($0))") } ?? went
        case .flowOver:
            guard let most = flows.max() else { return tr("\(went). there was no flow to see") }
            return most >= v ? tr("\(went). \(Words.flow(v)) g/s didn't last") : tr("\(went). the flow didn't reach \(Words.flow(v)) g/s, the most was \(Words.flow(most))")
        case .flowUnder: return tr("\(went). the flow didn't stay under \(Words.flow(v)) g/s")
        case .time, .firstDrip, .pour: return went
        }
    }

    /// Stages begin where the brew went on to them, not where the recipe planned it.
    static func stages(_ brew: Brew, _ recording: Recording, _ curve: [CurvePoint]) -> [StageMeasure] {
        guard let recipe = brew.recipe else { return [] }
        let plan = recipe.plan(), steady = recording.steadyPressure, begun = brew.stepsTaken
        return begun.enumerated().compactMap { n, e in
            guard let i = e.step, plan.indices.contains(i) else { return nil }
            // The last stage is over when nothing flows any more, not when somebody touched the phone.
            let start = max(e.at, brew.from), end = min(n + 1 < begun.count ? begun[n + 1].at : brew.marks?.end ?? brew.marks?.flowEnd.flatMap { $0 > start ? $0 : nil } ?? brew.to, brew.to)
            guard end > start else { return nil }
            var m = StageMeasure(id: i, name: plan[i].step.name, from: start, to: end)
            let bars = steady.filter { $0.t >= start && $0.t <= end }, inside = curve.filter { $0.t >= start && $0.t <= end && $0.grams != nil }
            m.averagePressure = average(bars.map { ($0.t, $0.bar) }); m.highestPressure = bars.map(\.bar).max()
            if n + 1 < begun.count, let ended = begun[n + 1].ended { m.why = why(plan[i].step, ended, bars.map(\.bar), inside.last?.grams, inside.compactMap(\.flow)) }
            if let a = inside.first?.grams, let b = inside.last?.grams { m.gained = max(b - a, 0); m.total = b; m.averageFlow = max(b - a, 0) / (end - start) }
            let misses = bars.compactMap { b in pressureTarget(at: b.t, brew: brew, grams: grams(at: b.t, in: inside)).map { abs($0 - b.bar) } }
            if !misses.isEmpty { m.pressureError = misses.reduce(0, +) / Double(misses.count) }
            let off = inside.compactMap { p in p.flow.flatMap { f in flowTarget(at: p.t, brew: brew, grams: p.grams).map { abs($0 - f) } } }
            if !off.isEmpty { m.flowError = off.reduce(0, +) / Double(off.count) }
            m.plannedDuration = plan[i].step.duration; m.plannedTotal = plan[i].step.target
            return m
        }
    }

    private static func pourOver(_ brew: Brew, _ pours: [PourMeasure], _ curve: [CurvePoint]) -> [Metric] {
        var m = [Metric("time", tr("total time"), brew.duration, "s", .measured, how: tr("from the first water to the end of the brew"), planned: brew.recipe?.time?.middle)]
        if let w = brew.finalWeight { m.append(Metric("water", tr("water poured"), w, "g", .measured, how: tr("weight added to the scale, without the stretches when the dripper was held"), planned: brew.recipe?.water)) }
        // Ice that nobody weighed is still in the cup. It counts as planned, and says so.
        for (id, name, w, planned) in [("ice", tr("ice"), brew.ice, brew.recipe?.ice), ("addedWater", tr("water added after"), brew.addedWater, brew.recipe?.addedWater)] {
            if let w { m.append(Metric(id, name, w.grams, "g", w.isMeasured ? .measured : .interpreted, how: w.isMeasured ? tr("read from the scale") : tr("taken from what you planned. it wasn't weighed here"), planned: planned)) }
        }
        if let b = brew.beverage {
            let how = brew.cupWeight.map { tr("the full \($0.vessel?.name ?? tr("cup")), \(Words.number($0.full)) g, less \(Words.number($0.empty)) g empty") }
            m.append(Metric("beverage", tr("coffee in the cup"), b, "g", how == nil ? .measured : .calculated, how: how ?? tr("typed in after the brew")))
        }
        if let first = pours.first {
            m.append(Metric("bloomWeight", tr("bloom water"), first.total, "g", .interpreted, how: tr("total when the first pour ended"), planned: first.plannedTotal))
            if pours.count > 1 {
                let planned = brew.recipe?.plan().filter { $0.step.kind == .pour }.dropFirst().first?.start
                m.append(Metric("bloomTime", tr("bloom time"), pours[1].from - first.from, "s", .interpreted, how: tr("from the start of the first pour to the start of the second"), planned: planned))
            }
        }
        let flowing = pours.reduce(0) { $0 + $1.duration }
        if flowing > 0 { m.append(Metric("averageFlow", tr("average pour flow"), pours.reduce(0) { $0 + $1.added } / flowing, "g/s", .calculated, how: tr("water added in all pours divided by the time spent pouring"))) }
        let asked = pours.compactMap { p in p.plannedFlow.map { abs(p.averageFlow - $0) * p.duration } }
        if !asked.isEmpty, flowing > 0 { m.append(Metric("flowError", tr("distance from the target flow"), asked.reduce(0, +) / flowing, "g/s", .calculated, how: tr("average gap between each pour's flow and the recipe's, longer pours counting more"))) }
        if let drip = brew.events.first(where: { $0.kind == .firstDrip })?.at { m.append(Metric("firstDrip", tr("first drip"), drip - brew.from, "s", .measured, how: tr("when you marked it. the scale can't see it in a pour-over"))) }
        if let peak = pours.map(\.peakFlow).max() { m.append(Metric("peakFlow", tr("highest pour flow"), peak, "g/s", .calculated, how: tr("steepest slope of the weight over one second, within pours"))) }
        if let end = brew.events.last(where: { $0.kind == .drawdownEnd })?.at ?? (brew.events.contains { $0.kind == .lifted && abs($0.at - brew.to) < 1 } ? brew.to : nil), let last = pours.last, end > last.to {
            m.append(Metric("drawdown", tr("drawdown"), end - last.to, "s", .interpreted, how: tr("from the end of the last pour until you marked it drained or lifted the dripper. the scale can't see liquid leave the bed")))
        }
        return m
    }

    private static func shot(_ brew: Brew, _ recording: Recording, _ curve: [CurvePoint]) -> [Metric] {
        // The recipe's time is that of the shot. Without a sensor the whole time is all there is.
        let start = brew.marks?.begin ?? brew.marks?.firstPressure ?? brew.from, shotTime = brew.shotTime.flatMap { abs($0 - brew.duration) > 0.3 ? $0 : nil }
        var m: [Metric] = []
        if let shotTime { m.append(Metric("shotTime", tr("shot time"), shotTime, "s", .interpreted, how: tr("from \(brew.marks?.begin != nil ? tr("the beginning you set") : tr("the first pressure")) until \(brew.marks?.end != nil ? tr("the end you set") : brew.marks?.flowEnd != nil ? tr("nothing flowed into the cup any more") : tr("the end"))"), planned: brew.recipe?.time?.middle)) }
        m.append(Metric("time", shotTime == nil ? tr("total time") : tr("whole time"), brew.duration, "s", .measured, how: brew.marks?.isMoved == true ? tr("between the beginning and the end you set") : tr("from the start to the end of the recording, with the waiting before and after"), planned: shotTime == nil ? brew.recipe?.time?.middle : nil))
        if let w = brew.finalWeight { m.append(Metric("yield", tr("beverage in the cup"), w, "g", .measured, how: tr("weight added to the cup"), planned: brew.recipe?.yield)) }
        let first = curve.first { ($0.grams ?? 0) >= Rule.firstDrip && ($0.flow ?? 0) > 0.05 }?.t
        if let first { m.append(Metric("firstDrip", tr("first drip"), first - start, "s", .interpreted, how: tr("when the cup had gained 0.4 g, counted from \(start > brew.from ? tr("the first pressure") : tr("the start"))"))) }
        let stop = brew.marks?.end ?? brew.marks?.flowEnd ?? brew.to
        if shotTime == nil, brew.marks?.end == nil, let end = brew.marks?.flowEnd, end <= brew.to { m.append(Metric("flowEnd", tr("flow ended"), end - start, "s", .interpreted, how: tr("when less than 0.3 g/s ran into the cup, counted from \(start > brew.from ? tr("the first pressure") : tr("the start")). single drops afterwards don't count"))) }
        let p = recording.steadyPressure.filter { $0.t >= brew.from && $0.t <= brew.to }
        if let peak = p.map(\.bar).max(), peak > 0 {
            m.append(Metric("peakPressure", tr("highest pressure"), peak, "bar", .measured, how: tr("highest single reading of the sensor, without jumps that were gone at once")))
            if let mean = average(p.filter { $0.bar >= 0.5 }.map { ($0.t, $0.bar) }) { m.append(Metric("averagePressure", tr("average pressure"), mean, "bar", .calculated, how: tr("time average while it was 0.5 bar or more"))) }
        }
        let flows = curve.filter { first != nil && $0.t >= first! && $0.t <= stop }.compactMap(\.flow)
        if let first, let w = brew.finalWeight, stop > first { m.append(Metric("averageFlow", tr("average beverage flow"), w / (stop - first), "g/s", .calculated, how: tr("beverage weight divided by the time from the first drip to the end of the flow. it is not flow into the puck"))) }
        if let peak = flows.max() { m.append(Metric("peakFlow", tr("highest beverage flow"), peak, "g/s", .calculated, how: tr("steepest slope of the cup's weight over one second"))) }
        if brew.recipe != nil {
            let off = deviation(brew, recording, curve, until: stop)
            if let off { m.append(Metric("pressureError", tr("distance from the target pressure"), off, "bar", .calculated, how: tr("average gap between the reading and the recipe's target, whichever way it went"))) }
            let misses = curve.filter { first != nil && $0.t >= first! && $0.t <= stop }.compactMap { p in p.flow.flatMap { f in flowTarget(at: p.t, brew: brew, grams: p.grams).map { abs($0 - f) } } }
            if !misses.isEmpty { m.append(Metric("flowError", tr("distance from the target flow"), misses.reduce(0, +) / Double(misses.count), "g/s", .calculated, how: tr("average gap between the beverage flow and the recipe's target since the first drip"))) }
        }
        return m
    }

    /// Weighted by time, so a slower stretch of packets counts the same.
    static func average(_ points: [(t: Double, v: Double)]) -> Double? {
        guard points.count > 1 else { return points.first?.v }
        var area = 0.0, time = 0.0
        for (a, b) in zip(points, points.dropFirst()) where b.t - a.t < 1 { area += (a.v + b.v) / 2 * (b.t - a.t); time += b.t - a.t }
        return time > 0 ? area / time : nil
    }

    /// The pressure asked for at a moment of a finished shot, from the stages as they really began.
    public static func pressureTarget(at t: Double, brew: Brew, grams: Double?) -> Double? {
        guard let recipe = brew.recipe, let e = brew.events.last(where: { $0.kind == .step && $0.at <= t }), let i = e.step, recipe.steps.indices.contains(i), let c = recipe.steps[i].pressure else { return nil }
        return c.along == .time ? c.value(at: t - max(e.at, brew.from)) : grams.flatMap { c.value(at: $0) }
    }

    /// The beverage flow asked for at a moment of a finished shot.
    public static func flowTarget(at t: Double, brew: Brew, grams: Double?) -> Double? {
        guard let recipe = brew.recipe, let e = brew.events.last(where: { $0.kind == .step && $0.at <= t }), let i = e.step, recipe.steps.indices.contains(i) else { return nil }
        guard let c = recipe.steps[i].flowCurve else { return recipe.steps[i].flow?.target }
        return c.along == .time ? c.value(at: t - max(e.at, brew.from)) : grams.flatMap { c.value(at: $0) }
    }

    private static func deviation(_ brew: Brew, _ recording: Recording, _ curve: [CurvePoint], until end: Double) -> Double? {
        var sum = 0.0, n = 0.0
        for p in recording.steadyPressure where p.t >= brew.from && p.t <= end {
            if let want = pressureTarget(at: p.t, brew: brew, grams: grams(at: p.t, in: curve)) { sum += abs(want - p.bar); n += 1 }
        }
        return n > 0 ? sum / n : nil
    }
}
