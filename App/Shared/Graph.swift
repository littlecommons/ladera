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
        var out: [(Double, Double)] = [], late = 0.0
        for p in r.plan() {
            // One that doesn't say how long it lasts gets some room, and the ones after it move along.
            let start = p.start + late; if p.end <= p.start { late += 12 }
            guard let c = p.step.pressure, let first = c.points.first, let last = c.points.last else { continue }
            let length = p.end > p.start ? p.end - p.start : 12
            if c.along == .time { out.append((start, first.value)); out += c.points.filter { $0.at > 0 && $0.at < length }.map { (start + $0.at, $0.value) }; out.append((start + length, c.value(at: length) ?? last.value)) }
            else { let span = max(last.at - first.at, 0.1); out += c.points.map { (start + ($0.at - first.at) / span * length, $0.value) } }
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
    /// Accidents that are over at once. They never set the height of a lane: the line runs off, with a small mark.
    var jumps: [Jump] = [], pressureJumps: [Jump] = []
    struct Jump: Identifiable, Sendable { let id: Int; let t, base, value: Double }
    var end = 0.0
    var beverage = false
    /// From a link, without the reasons for its gaps.
    var isShared = false
    /// The number beside each name. The dots are thinned, so a peak could be lost between them.
    var peakPressure: Double?, peakFlow: Double?, whole: Double?
    /// When pressure began and when the flow ended, for a shot.
    var moments: [Double] = []
    /// When pressure began, also when it isn't marked.
    var first: Double?
    /// An earlier brew that is followed.
    var old: Old?
    struct Old: Sendable { var name: String; var weight, flow, pressure: [Dot] }

    /// Puts an earlier brew behind this one. `now` while the first pressure is still awaited.
    nonisolated mutating func follow(_ f: Followed, named name: String, now: Double? = nil) {
        let later = f.later(first: first, now: now)
        func dots(_ all: [Followed.Point]) -> [Dot] { all.enumerated().compactMap { i, p in p.t + later >= 0 ? Dot(id: i, t: p.t + later, v: p.value, piece: p.piece) : nil } }
        old = Old(name: name, weight: dots(f.weight), flow: dots(f.flow), pressure: dots(f.pressure))
    }

    nonisolated init(brew: Brew, recording: Recording, shift: Double? = nil, points limit: Int = 360) {
        // Times count from where the brew began, unless they are lined up some other way.
        let shift = shift ?? brew.from
        beverage = brew.method.weighsBeverage
        end = max(brew.duration > 0 ? brew.to : recording.weight.last?.t ?? recording.pressure.last?.t ?? 0, 1)
        let curve = Analysis.curve(recording, excluded: brew.excluded, shot: beverage, from: brew.from, until: end), every = max(curve.count / limit, 1)
        var piece = 0
        for (i, p) in curve.enumerated() {
            guard let g = p.grams else { piece += 1; continue }
            guard i % every == 0 else { continue }
            weight.append(Dot(id: i, t: p.t - shift, v: g == 0 ? 0 : g, piece: piece))
            if let f = p.flow { flow.append(Dot(id: i, t: p.t - shift, v: max(f, 0), piece: piece)) }
        }
        let bars = recording.steadyPressure.filter { $0.t >= brew.from && $0.t <= end }, step = max(bars.count / limit, 1)
        var part = 0, last: Double?
        for (i, p) in bars.enumerated() {
            if let last, p.t - last > 1 { part += 1 }
            last = p.t
            if i % step == 0 { pressure.append(Dot(id: i, t: p.t - shift, v: p.bar, piece: part)) }
        }
        peakPressure = bars.map(\.bar).max(); peakFlow = curve.compactMap(\.flow).max(); whole = brew.finalWeight
        if let r = brew.recipe {
            if !beverage { plannedWeight = Plan.weight(r).enumerated().map { Dot(id: $0, t: $1.0 + brew.from - shift, v: $1.1, piece: 0) }; plannedFlow = Plan.flow(r).enumerated().map { Dot(id: $0, t: $1.0 + brew.from - shift, v: $1.1, piece: 0) } }
            else {
                // The target as the stages really went.
                let stops = stride(from: brew.from, through: end, by: max(end / 160, 0.1))
                let w = curve.filter { $0.grams != nil }
                if r.steps.contains(where: { $0.flowCurve != nil || $0.flow != nil }) { plannedFlow = stops.enumerated().map { i, t in Dot(id: i, t: t - shift, v: Analysis.flowTarget(at: t, brew: brew, grams: Analysis.grams(at: t, in: w)) ?? 0, piece: 0) } }
                plannedPressure = stops.enumerated().compactMap { i, t in Analysis.pressureTarget(at: t, brew: brew, grams: Analysis.grams(at: t, in: w)).map { Dot(id: i, t: t - shift, v: $0, piece: 0) } }
            }
        }
        func jump(_ i: Int, _ x: Touch, _ dots: [Dot]) -> Jump { Jump(id: i, t: (x.from + min(x.to, end)) / 2 - shift, base: dots.last { $0.t <= x.from - shift }?.v ?? 0, value: x.value) }
        let touches = recording.weightTouches(excluded: brew.excluded, shot: beverage, until: end)
        jumps = touches.enumerated().map { jump($0, $1, weight) }
        pressureJumps = recording.pressureTouches.filter { $0.from <= end }.enumerated().map { jump($0, $1, pressure) }
        if beverage, let m = brew.marks(in: recording) { first = m.firstPressure.map { $0 - shift }; moments = [m.begin == nil ? m.firstPressure : nil, m.end == nil ? m.flowEnd : nil].compactMap { $0 }.filter { $0 > brew.from + 0.2 && $0 < end - 0.2 }.map { $0 - shift } }
        gaps = brew.excluded.filter { x in x.from < end && x.to > brew.from }.filter { x in x.reason == .handsOn || x.to - x.from > 1 && !touches.contains { $0.from < x.to && $0.to > x.from } }.map { Exclusion(from: $0.from - shift, to: $0.to - shift, reason: $0.reason) }
        end -= shift
    }
}

/// One brew over time, in lanes that share the clock, each with its own unit. The recipe is the filled shape behind.
struct BrewGraph: View {
    let trace: Trace
    var pours: [PourMeasure] = []
    var height: CGFloat = 200
    var isLive = false
    /// Chips to leave a line out. Not in a picture.
    var hasSwitches = true
    /// The brew is being played again. Then the lines show how far it is.
    var player: Player?
    /// What the devices of a running brew can measure. Its lanes are there from the start, at their usual height.
    var expects: (weight: Bool, pressure: Bool) = (false, false)
    @State private var moment: Double?
    /// Lines someone left out. It isn't remembered, so nobody wonders later where one went.
    @State private var hidden: Set<Line> = []
    /// The top of a lane whose highest value is this.
    nonisolated static func most(_ top: Double) -> Double { max(top * 1.06, 0.5) }

    /// What is measured, each with its own color, its own name and its own scale.
    enum Line: String, CaseIterable { case pressure, flow, weight }
    private func name(_ l: Line) -> String { switch l { case .pressure: tr("pressure"); case .flow: trace.beverage ? tr("flow into the cup") : tr("pour flow"); case .weight: trace.beverage ? tr("in the cup") : tr("water poured") } }
    /// On its chip, so all of them fit one row.
    private func short(_ l: Line) -> String { l == .flow ? tr("flow") : name(l) }
    static func color(_ l: Line) -> Color { switch l { case .pressure: Theme.pressure; case .flow: Theme.flow; case .weight: Theme.water } }
    static func unit(_ l: Line) -> String { switch l { case .pressure: "bar"; case .flow: "g/s"; case .weight: "g" } }
    /// In a shot pressure and flow belong together. In a pour-over the water comes first.
    private var lines: [Line] { (trace.beverage ? [.pressure, .flow, .weight] : [.weight, .flow]).filter { $0 == .pressure ? hasPressure : hasWeight } }

    var body: some View {
        let all = lines, shown = all.filter { !hidden.contains($0) }
        VStack(alignment: .leading, spacing: isLive ? 8 : 16) {
            if !isLive, hasSwitches, all.count > 2 {
                FlowRow(spacing: 8) {
                    ForEach(all, id: \.self) { l in
                        let isOn = !hidden.contains(l)
                        Button { withAnimation(.snappy) { if !isOn { hidden.remove(l) } else if shown.count > 1 { hidden.insert(l) } } } label: {
                            HStack(spacing: 7) { LineKey(color: Self.color(l)).opacity(isOn ? 1 : 0.35); Text(short(l)).strikethrough(!isOn) }
                                .font(.footnote.weight(.medium)).foregroundStyle(isOn ? Theme.ink : Theme.quiet).padding(.horizontal, 12).frame(minHeight: 44)
                                .background { if isOn { RoundedRectangle(cornerRadius: 14).fill(.block) } else { RoundedRectangle(cornerRadius: 14).strokeBorder(.hair, lineWidth: 1.5) } }.contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityHint(tr("shows or hides this line"))
                    }
                }
            }
            ForEach(shown, id: \.self) { l in
                let isFirst = l == shown.first, isLast = l == shown.last
                switch l {
                case .pressure: lane(l, trace.pressure, old: trace.old?.pressure, isFirst: isFirst, plan: trace.plannedPressure, jumps: trace.pressureJumps, height: height, isLast: isLast)
                case .flow: lane(l, trace.flow, old: trace.old?.flow, isFirst: isFirst, plan: trace.plannedFlow, jumps: trace.jumps.map { .init(id: $0.id, t: $0.t, base: 0, value: $0.value < $0.base ? -1 : .infinity) }, height: height * (trace.beverage ? 0.9 : 0.5), isLast: isLast)
                case .weight: lane(l, trace.weight, old: trace.old?.weight, isFirst: isFirst, plan: trace.plannedWeight, jumps: trace.jumps, height: height * (trace.beverage ? 0.8 : 1), isLast: isLast)
                }
            }
            if !isLive { legend }
        }
        .onChange(of: moment) { _, m in if let m { player?.drag(to: m) } }
    }

    /// While a brew runs, a lane grows in steps, so a shot at 2 bar isn't a flat line and the line doesn't jump all the time.
    private func least(_ l: Line, _ top: Double) -> Double {
        guard isLive else { return 0 }
        let steps: [Double] = switch l { case .pressure: [3, 6, 9, 12]; case .flow: trace.beverage ? [3, 5, 7, 10] : [6, 8, 12, 16]; case .weight: [trace.beverage ? 30 : 60] }
        return steps.first { $0 >= top } ?? 0
    }
    /// What a line has to say in one number.
    private func most(_ l: Line, _ dots: [Trace.Dot]) -> String? {
        guard !dots.isEmpty else { return nil }
        if l == .weight { return (trace.whole ?? dots.last?.v).map { "\(Say.weight($0)) g" } }
        return ((l == .pressure ? trace.peakPressure : trace.peakFlow) ?? dots.map(\.v).max()).map { tr("\(Say.flow($0)) \(Self.unit(l)) at its peak") }
    }

    private var hasPressure: Bool { !trace.pressure.isEmpty || expects.pressure }
    private var hasWeight: Bool { !trace.weight.isEmpty || expects.weight }
    /// The lanes share one clock, as long as the brew or its recipe, whichever is longer.
    private var end: Double { max(trace.end, isLive ? 30 : 1, trace.plannedWeight.last?.t ?? 1, trace.plannedPressure.last?.t ?? 1, hasWeight ? trace.old?.weight.last?.t ?? 1 : 1, hasPressure ? trace.old?.pressure.last?.t ?? 1 : 1) }

    private func value(_ dots: [Trace.Dot], at t: Double) -> Double? {
        guard let near = dots.min(by: { abs($0.t - t) < abs($1.t - t) }), abs(near.t - t) < 1.5 else { return nil }
        return near.v
    }

    private func reading(_ dots: [Trace.Dot], _ jumps: [Trace.Jump], _ digits: Int, at t: Double) -> String {
        func say(_ v: Double) -> String { digits == 1 ? Say.flow(v) : Say.number(v, 1) }
        if let j = jumps.first(where: { abs($0.t - t) < max(end / 60, 0.5) }) { return j.value.isFinite && j.value != -1 ? tr("jumped to \(say(j.value)), left out,") : tr("a jump, left out,") }
        return value(dots, at: t).map(say) ?? tr("no reading")
    }

    private func lane(_ l: Line, _ dots: [Trace.Dot], old: [Trace.Dot]?, isFirst: Bool, plan: [Trace.Dot], jumps: [Trace.Jump], height: CGFloat, isLast: Bool) -> some View {
        let old = old ?? [], real = (dots + plan + old).map(\.v).max() ?? 0, top = max(real, least(l, real), real == 0 ? 1 : 0), name = name(l), color = Self.color(l), digits = l == .weight ? 0 : 1
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                LineKey(color: color).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                Text(isLive ? "\(name), \(Self.unit(l))" : name).font(isLive ? .footnote : .serif(.headline)).foregroundStyle(.ink)
                Spacer(minLength: 8)
                Group {
                    if let player { Played(player: player, line: l) }
                    else if let moment { Text(tr("\(reading(dots, jumps, digits, at: moment)) at \(Say.clock(moment))\(value(old, at: moment).map { tr(", \(digits == 1 ? Say.flow($0) : Say.number($0, 1)) in the old one") } ?? "")")).fontWeight(.semibold) }
                    else if isLive, isFirst, let name = trace.old?.name { HStack(spacing: 6) { OldKey(); Text(name) }.foregroundStyle(.ink).lineLimit(1) }
                    else if !isLive, let m = most(l, dots) { Text(m).foregroundStyle(.quiet) }
                }
                .font(.footnote.monospacedDigit())
            }
            Chart {
                ForEach(plan) { AreaMark(x: .value(tr("time"), $0.t), y: .value(tr("the recipe"), $0.v), stacking: .unstacked).foregroundStyle(.soft) }
                ForEach(trace.gaps, id: \.self) { g in RectangleMark(xStart: .value(tr("from"), g.from), xEnd: .value(tr("to"), g.to)).foregroundStyle(Theme.ink.opacity(0.1)) }
                ForEach(old) { LineMark(x: .value(tr("time"), $0.t), y: .value(tr("before"), $0.v), series: .value(tr("part"), tr("before \($0.piece)"))).foregroundStyle(.ink).lineStyle(OldKey.style) }
                ForEach(dots) { LineMark(x: .value(tr("time"), $0.t), y: .value(name, $0.v), series: .value(tr("part"), "\($0.piece)")).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)) }
                JumpMarks(jumps: jumps, top: Self.most(top))
                ForEach(trace.moments, id: \.self) { RuleMark(x: .value(tr("time"), $0)).foregroundStyle(.ink).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [2, 4])) }
                if player == nil, let moment { RuleMark(x: .value(tr("time"), moment)).foregroundStyle(.ink).lineStyle(StrokeStyle(lineWidth: 1.5)) }
            }
            .timeAxis(from: 0, to: end, labels: isLast)
            .valueAxis(top: top, lines: height > 75 ? 4 : 2)
            .chartXSelection(value: $moment)
            .chartOverlay { p in if let player { PlayedVeil(player: player, chart: p) } }
            .frame(height: height + (isLast && !isLive ? 18 : 0))
            .accessibilityLabel("\(name), \(Self.unit(l))")
        }
    }

    private var legend: some View {
        let hasPlan = !trace.plannedWeight.isEmpty || !trace.plannedPressure.isEmpty
        return FlowRow(spacing: 14) {
            if hasPlan { key { Rectangle().fill(.soft).frame(width: 18, height: 11) } text: { tr("the recipe") } }
            if let old = trace.old { key { OldKey() } text: { tr("\(old.name), which you followed") } }
            if !trace.moments.isEmpty { key { Path { p in p.move(to: CGPoint(x: 1, y: 0)); p.addLine(to: CGPoint(x: 1, y: 13)) }.stroke(.ink, style: StrokeStyle(lineWidth: 1.5, dash: [2, 3])).frame(width: 2, height: 13) } text: { trace.pressure.isEmpty || trace.moments.count == 1 && trace.moments[0] > trace.end / 2 ? tr("the flow ended") : trace.moments.count == 1 ? tr("first pressure") : tr("first pressure, and where the flow ended") } }
            if !trace.gaps.isEmpty { key { Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 18, height: 11) } text: { trace.isShared ? tr("not measured") : tr("hands on, not measured") } }
            if !trace.jumps.isEmpty || !trace.pressureJumps.isEmpty { key { Image(systemName: "arrowtriangle.up.fill").font(.system(size: 9)).foregroundStyle(.plum) } text: { tr("a jump, left out") } }
        }
        .font(.caption).foregroundStyle(.quiet)
        .accessibilityElement(children: .combine)
    }
    private func key(@ViewBuilder _ mark: () -> some View, text: () -> String) -> some View { HStack(spacing: 6) { mark(); Text(text()) } }
}

/// The color of a line beside its name.
struct LineKey: View {
    let color: Color
    var body: some View { Capsule().fill(color).frame(width: 18, height: 4).accessibilityHidden(true) }
}

/// How the line of an earlier brew looks: thin and broken, so it can't be taken for a reading of this one.
struct OldKey: View {
    static let style = StrokeStyle(lineWidth: 1.8, lineCap: .butt, lineJoin: .round, dash: [6, 4])
    var body: some View { Path { p in p.move(to: CGPoint(x: 0, y: 2)); p.addLine(to: CGPoint(x: 26, y: 2)) }.stroke(.ink, style: Self.style).frame(width: 26, height: 4) }
}

/// A line that leaves the lane and is back at once, with a small arrow where it went.
struct JumpMarks: ChartContent {
    let jumps: [Trace.Jump], top: Double
    var color = Theme.plum
    var body: some ChartContent {
        ForEach(jumps) { j in
            let isUp = j.value >= j.base, tip = min(max(j.value, 0), top)
            RuleMark(x: .value(tr("time"), j.t), yStart: .value(tr("from"), min(max(j.base, 0), top)), yEnd: .value(tr("to"), tip)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            PointMark(x: .value(tr("time"), j.t), y: .value(tr("to"), tip)).symbolSize(0)
                .annotation(position: .overlay, alignment: isUp ? .top : .bottom, spacing: 0) { Image(systemName: isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 9)).foregroundStyle(color).offset(y: isUp ? 5 : -5) }
        }
    }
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
        let most = BrewGraph.most(top), step = [0.5, 1, 2, 3, 5, 10, 20, 25, 50, 100, 200, 500].first { most / $0 <= Double(lines) } ?? 1000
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
        // The same width it was measured with. The bounds are as wide as the widest row, and a hair less would start a row nobody made room for.
        for (s, p) in zip(subviews, place(subviews, width: max(b.width, proposal.width ?? 0)).points) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: ProposedViewSize(width: max(b.width, proposal.width ?? 0), height: nil)) }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, row = 0.0, widest = 0.0, out: [CGPoint] = []
        for s in subviews {
            let z = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + z.width > width + 0.5 { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += z.width + spacing; row = max(row, z.height); widest = max(widest, x - spacing)
        }
        return (out, CGSize(width: width.isFinite ? min(widest, width) : widest, height: y + row))
    }
}

/// A picture as a place shows it.
nonisolated final class ShownPicture: Sendable {
    let image: UIImage
    /// How light a cut-out is. Nil for a photo.
    let light: Double?
    init(image: UIImage, light: Double?) { self.image = image; self.light = light }
}

/// What stands behind a cut-out: the app's own field, unless the thing would vanish in it.
struct CutOutTile: View {
    let light: Double
    @Environment(\.colorScheme) private var scheme
    var body: some View { scheme == .dark ? (light < 0.3 ? Theme.shelf : Theme.block) : (light > 0.8 ? Theme.shelf : Theme.block) }
}

/// What a picture's frame shows, cut to the shape of the place.
struct PictureView: View {
    /// The shape of the large picture on a coffee's page, width by height.
    static let page = 1.25
    let picture: Picture
    var side: CGFloat
    var shape: Double
    /// Chosen a moment ago and not saved yet.
    var fresh: Data?
    /// Something lies over this much of its right side. A cut-out stays clear of it.
    var covered: CGFloat
    @Environment(Library.self) private var library
    @State private var shown: ShownPicture?
    init(_ picture: Picture, side: CGFloat = 400, shape: Double = 1, fresh: Data? = nil, covered: CGFloat = 0) { self.picture = picture; self.side = side; self.shape = shape; self.fresh = fresh; self.covered = covered }
    var body: some View {
        Color.clear.overlay { if let shown { if let l = shown.light { Image(uiImage: shown.image).resizable().scaledToFit().padding(.trailing, covered).frame(maxWidth: .infinity, maxHeight: .infinity).background { CutOutTile(light: l) } } else { Image(uiImage: shown.image).resizable().scaledToFill() } } }.clipped()
            .task(id: picture) { shown = await library.picture(picture, side: side, shape: shape, fresh: fresh) }
            .accessibilityHidden(true)
    }
}
