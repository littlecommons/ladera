import Brewing
import Charts
import Model
import SwiftUI

/// A recipe as a small landscape: how the water rises, or how the pressure goes. It stands for the recipe everywhere.
struct RecipeShape: Shape {
    let recipe: Recipe
    nonisolated func path(in r: CGRect) -> Path {
        let points = Self.points(recipe)
        guard let end = points.last?.0, end > 0, let top = points.map(\.1).max(), top > 0 else { return Path(CGRect(x: r.minX, y: r.maxY - 3, width: r.width, height: 3)) }
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            for (t, v) in points { p.addLine(to: CGPoint(x: r.minX + t / end * r.width, y: r.maxY - v / top * r.height)) }
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
        }
    }
    nonisolated static func points(_ recipe: Recipe) -> [(Double, Double)] {
        if recipe.method.weighsBeverage, recipe.steps.contains(where: { $0.pressure != nil }) { return Plan.pressure(recipe) }
        return Plan.weight(recipe)
    }
}

/// What a recipe asks for, as lines to draw.
enum Plan {
    nonisolated static func weight(_ r: Recipe) -> [(Double, Double)] {
        var out: [(Double, Double)] = [(0, 0)]
        for p in r.plan() { for q in [(p.start, p.from), (p.end, p.to)] where out.last! != q { out.append(q) } }
        if let end = r.time?.middle, let last = out.last, end > last.0 { out.append((end, last.1)) }
        return out
    }
    /// The flow of every pour that names one, with nothing in between.
    nonisolated static func flow(_ r: Recipe) -> [(Double, Double)] {
        r.plan().flatMap { p -> [(Double, Double)] in
            guard p.step.kind == .pour, let f = p.step.flow?.target, p.end > p.start else { return [] }
            return [(p.start, 0), (p.start, f), (p.end, f), (p.end, 0)]
        }
    }
    /// Against time. Targets that follow the cup's weight are spread over the stage, because their time isn't known.
    nonisolated static func pressure(_ r: Recipe) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for p in r.plan() {
            guard let c = p.step.pressure, let first = c.points.first, let last = c.points.last else { continue }
            let length = p.end > p.start ? p.end - p.start : 12
            if c.along == .time { out.append((p.start, first.value)); out += c.points.filter { $0.at > 0 && $0.at < length }.map { (p.start + $0.at, $0.value) }; out.append((p.start + length, c.value(at: length) ?? last.value)) }
            else { let span = max(last.at - first.at, 0.1); out += c.points.map { (p.start + ($0.at - first.at) / span * length, $0.value) } }
        }
        return out
    }
}

/// Lines for drawing one brew. Stretches with gaps are separate pieces, never joined.
struct Trace: Sendable {
    struct Dot: Identifiable, Sendable { let id: Int; let t, v: Double; let piece: Int }
    var weight: [Dot] = [], flow: [Dot] = [], pressure: [Dot] = []
    var plannedWeight: [Dot] = [], plannedPressure: [Dot] = [], plannedFlow: [Dot] = []
    var gaps: [Exclusion] = []
    var end = 0.0
    var beverage = false

    nonisolated init(brew: Brew, recording: Recording, shift: Double = 0, points limit: Int = 360) {
        beverage = brew.method.weighsBeverage
        end = max(brew.duration > 0 ? brew.duration : recording.weight.last?.t ?? recording.pressure.last?.t ?? 0, 1)
        let curve = Analysis.curve(recording, excluded: brew.excluded, until: end), every = max(curve.count / limit, 1)
        var piece = 0
        for (i, p) in curve.enumerated() {
            guard let g = p.grams else { piece += 1; continue }
            guard i % every == 0 else { continue }
            weight.append(Dot(id: i, t: p.t - shift, v: g, piece: piece))
            if let f = p.flow { flow.append(Dot(id: i, t: p.t - shift, v: max(f, 0), piece: piece)) }
        }
        let bars = recording.pressure.filter { $0.t <= end }, step = max(bars.count / limit, 1)
        var part = 0, last: Double?
        for (i, p) in bars.enumerated() {
            if let last, p.t - last > 1 { part += 1 }
            last = p.t
            if i % step == 0 { pressure.append(Dot(id: i, t: p.t - shift, v: p.bar, piece: part)) }
        }
        if let r = brew.recipe {
            if !beverage { plannedWeight = Plan.weight(r).enumerated().map { Dot(id: $0, t: $1.0 - shift, v: $1.1, piece: 0) }; plannedFlow = Plan.flow(r).enumerated().map { Dot(id: $0, t: $1.0 - shift, v: $1.1, piece: 0) } }
            else {
                // The target as the stages really went.
                let stops = stride(from: 0, through: end, by: max(end / 160, 0.1))
                let w = curve.filter { $0.grams != nil }
                if r.steps.contains(where: { $0.flowCurve != nil || $0.flow != nil }) { plannedFlow = stops.enumerated().map { i, t in Dot(id: i, t: t - shift, v: Analysis.flowTarget(at: t, brew: brew, grams: Analysis.grams(at: t, in: w)) ?? 0, piece: 0) } }
                plannedPressure = stops.enumerated().compactMap { i, t in Analysis.pressureTarget(at: t, brew: brew, grams: Analysis.grams(at: t, in: w)).map { Dot(id: i, t: t - shift, v: $0, piece: 0) } }
            }
        }
        gaps = brew.excluded.filter { $0.reason == .handsOn || $0.to - $0.from > 1 }.map { Exclusion(from: $0.from - shift, to: $0.to - shift, reason: $0.reason) }
        end -= shift
    }
}

/// One brew over time, in lanes that share the clock, each with its own unit. The recipe is the filled shape behind.
struct BrewGraph: View {
    let trace: Trace
    var pours: [PourMeasure] = []
    var height: CGFloat = 200
    var isLive = false
    @State private var moment: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: isLive ? 8 : 18) {
            if !trace.pressure.isEmpty { lane(isLive ? "bar" : "pressure, bar", trace.pressure, plan: trace.plannedPressure, digits: 1, height: height, isLast: trace.weight.isEmpty) }
            if !trace.weight.isEmpty {
                lane(isLive ? "g" : trace.beverage ? "beverage in the cup, g" : "water poured, g", trace.weight, plan: trace.plannedWeight, digits: 0, height: trace.beverage ? height * 0.6 : height)
                lane(isLive ? "g/s" : trace.beverage ? "beverage flow, g/s" : "pour flow, g/s", trace.flow, plan: trace.plannedFlow, digits: 1, height: height * (isLive && trace.beverage ? 0.6 : 0.45), isLast: true)
            }
            if !isLive { legend }
        }
    }

    /// The lanes share one clock, as long as the brew or its recipe, whichever is longer.
    private var end: Double { max(trace.end, trace.plannedWeight.last?.t ?? 1, trace.plannedPressure.last?.t ?? 1) }

    private func value(_ dots: [Trace.Dot], at t: Double) -> Double? {
        guard let near = dots.min(by: { abs($0.t - t) < abs($1.t - t) }), abs(near.t - t) < 1.5 else { return nil }
        return near.v
    }

    private func lane(_ name: String, _ dots: [Trace.Dot], plan: [Trace.Dot], digits: Int, height: CGFloat, isLast: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.footnote).foregroundStyle(.quiet)
                Spacer()
                if let moment { Text("\(value(dots, at: moment).map { digits == 1 ? Say.flow($0) : Say.number($0, 1) } ?? "no reading") at \(Say.clock(moment))").font(.footnote.monospacedDigit().weight(.semibold)) }
            }
            Chart {
                ForEach(plan) { AreaMark(x: .value("time", $0.t), y: .value("planned", $0.v), stacking: .unstacked).foregroundStyle(.soft) }
                ForEach(trace.gaps, id: \.self) { g in RectangleMark(xStart: .value("from", g.from), xEnd: .value("to", g.to)).foregroundStyle(Theme.ink.opacity(0.1)) }
                ForEach(dots) { LineMark(x: .value("time", $0.t), y: .value(name, $0.v), series: .value("piece", $0.piece)).foregroundStyle(.water).lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)) }
                if let moment { RuleMark(x: .value("time", moment)).foregroundStyle(.ink).lineStyle(StrokeStyle(lineWidth: 1.5)) }
            }
            .timeAxis(from: 0, to: end, labels: !isLive || isLast)
            .valueAxis(top: ((dots + plan).map(\.v).max() ?? 1), lines: height > 100 ? 4 : 2)
            .chartXSelection(value: $moment)
            .frame(height: height)
            .accessibilityLabel(name)
        }
    }

    private var legend: some View {
        let hasPlan = !trace.plannedWeight.isEmpty || !trace.plannedPressure.isEmpty
        return FlowRow(spacing: 14) {
            key { Capsule().fill(.water).frame(width: 18, height: 3) } text: { "what happened" }
            if hasPlan { key { Rectangle().fill(.soft).frame(width: 18, height: 11) } text: { "the recipe" } }
            if !trace.gaps.isEmpty { key { Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 18, height: 11) } text: { "hands on, not measured" } }
        }
        .font(.caption).foregroundStyle(.quiet)
        .accessibilityElement(children: .combine)
    }
    private func key(@ViewBuilder _ mark: () -> some View, text: () -> String) -> some View { HStack(spacing: 6) { mark(); Text(text()) } }
}

extension View {
    /// Minutes and seconds at round times.
    func timeAxis(from start: Double, to end: Double, labels: Bool = true) -> some View {
        let step = [5.0, 10, 15, 30, 60, 120, 300].first { (end - start) / $0 <= 6 } ?? 600
        return chartXScale(domain: start...max(end, start + 1))
            .chartXAxis { AxisMarks(values: Array(stride(from: (start / step).rounded(.up) * step, through: end - step * 0.3, by: step))) { v in AxisGridLine().foregroundStyle(Theme.line); if labels { AxisValueLabel(anchor: .top) { if let t = v.as(Double.self) { Text(t < 0 ? "-\(Say.clock(-t))" : Say.clock(t)).font(.caption2.monospacedDigit()) } } } } }
    }
    /// From zero up, with labels of the same width in every lane so that times stand under each other.
    func valueAxis(top: Double, lines: Int) -> some View {
        let most = max(top * 1.06, 0.5), step = [0.5, 1, 2, 3, 5, 10, 20, 25, 50, 100, 200, 500].first { most / $0 <= Double(lines) } ?? 1000
        return chartYScale(domain: 0...most)
            .chartYAxis { AxisMarks(position: .leading, values: Array(stride(from: 0, through: most, by: step))) { v in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel { if let n = v.as(Double.self) { Text(Say.number(n)).font(.caption2.monospacedDigit()).frame(width: 26, alignment: .trailing) } } } }
            .chartPlotStyle { $0.clipped() }
            // The numbers beside the lines grow a little. The reading above the graph grows all the way.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Things side by side that go on to the next line when there is no more room.
nonisolated struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, width: proposal.width ?? .infinity).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, place(subviews, width: b.width).points) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, row = 0.0, widest = 0.0, out: [CGPoint] = []
        for s in subviews {
            let z = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + z.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += z.width + spacing; row = max(row, z.height); widest = max(widest, x - spacing)
        }
        return (out, CGSize(width: width.isFinite ? min(widest, width) : widest, height: y + row))
    }
}

/// A stored picture, or the coffee's own field of colour when there is none.
struct PictureView: View {
    let id: UUID?
    var side: CGFloat = 400
    @Environment(Library.self) private var library
    @State private var image: UIImage?
    var body: some View {
        Color.clear.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }.clipped()
            .task(id: id) { if let id { image = await library.picture(id, side: side) } else { image = nil } }
            .accessibilityHidden(true)
    }
}
