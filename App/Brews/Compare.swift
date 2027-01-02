import Brewing
import Charts
import Model
import SwiftUI

/// Up to four brews over each other. It shows what was different and doesn't claim to know why.
struct CompareScreen: View {
    let ids: [UUID]
    @Environment(Library.self) private var library
    @State private var alignment = Comparison.Alignment.start
    @State private var data: [Line] = []
    @State private var showsSame = false

    struct Line: Identifiable, Sendable { let id: UUID; let number: Int; let brew: Brew; let recording: Recording; let analysis: Analysis; var trace: Trace; var isAligned = true }

    private static let looks: [(Color, [CGFloat])] = [(Theme.water, []), (Theme.ink, [7, 5]), (Theme.plum, [2, 4]), (Theme.quiet, [12, 4, 2, 4])]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) { ForEach(data) { legend($0) } }
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("line them up by")).font(.footnote).foregroundStyle(.quiet)
                    FlowRow { ForEach(options, id: \.self) { a in Button(words(a)) { alignment = a; align() }.buttonStyle(ChipButton(isOn: alignment == a, rest: Theme.block)).accessibilityAddTraits(alignment == a ? .isSelected : []) } }
                    ForEach(data.filter { !$0.isAligned }) { Text(tr("brew \($0.number) doesn't have that moment, so it's lined up by its start.")).font(.footnote).foregroundStyle(.quiet) }
                }
                if data.contains(where: { !$0.trace.pressure.isEmpty }) { lane(tr("pressure, bar"), \.pressure, \.pressureJumps, 170) }
                // In a shot pressure and flow belong together. In a pour-over the water comes first.
                let isShot = data.allSatisfy(\.brew.method.weighsBeverage)
                if isShot { lane(tr("flow into the cup, g/s"), \.flow, nil, 170) }
                lane(isShot ? tr("in the cup, g") : tr("weight, g"), \.weight, \.jumps, isShot ? 170 : 200)
                if !isShot { lane(tr("flow, g/s"), \.flow, nil, 130) }
                Block(tr("what was different")) { Differences(rows: rows.filter(\.differs), names: names) }
                let same = rows.filter { !$0.differs }
                if !same.isEmpty { VStack(alignment: .leading, spacing: 14) { Button(showsSame ? tr("hide what was the same") : tr("show what was the same")) { withAnimation { showsSame.toggle() } }.buttonStyle(ChipButton(rest: Theme.block)); if showsSame { Differences(rows: same, names: names) } } }
                if !results.isEmpty { Block(tr("how they went")) { Differences(rows: results, names: names) } }
                let parts = Comparison.parts(data.map(\.analysis))
                if !parts.isEmpty { Block(brews.contains { $0.method.weighsBeverage } ? tr("stage by stage") : tr("pour by pour")) { Differences(rows: parts, names: names) } }
                if !tastes.isEmpty { Block(tr("how they tasted")) { Differences(rows: tastes, names: names) } }
                Text(tr("two brews can differ for reasons nobody wrote down. to learn what one change does, change only that.")).font(.footnote).foregroundStyle(.quiet)
            }
            .column(820).padding(.vertical, 8)
        }
        .page().navigationTitle(tr("compare")).navigationBarTitleDisplayMode(.inline)
        .task(id: ids) { await load() }
    }

    private var brews: [Brew] { data.map(\.brew) }
    private var names: [String] { data.map { tr("brew \($0.number)") } }
    private var options: [Comparison.Alignment] { brews.contains { $0.method.weighsBeverage } ? [.start, .firstDrip, .end] : [.start, .secondPour] + (brews.allSatisfy { $0.events.contains { $0.kind == .firstDrip } } ? [.firstDrip] : []) + [.end] }
    private func words(_ a: Comparison.Alignment) -> String { switch a { case .start: tr("start", "moment"); case .firstDrip: tr("first drip"); case .secondPour: tr("second pour"); case .end: tr("end", "moment") } }
    private var rows: [Comparison.Row] { Comparison.rows(brews) }
    private var results: [Comparison.Row] {
        var seen: [String] = []; for l in data { for m in l.analysis.metrics where !seen.contains(m.id) { seen.append(m.id) } }
        return seen.map { id in Comparison.Row(name: data.compactMap { $0.analysis[id]?.name }.first ?? id, values: data.map { l in l.analysis[id].map { BrewWords.metric($0, $0.value) } }) }
    }
    private var tastes: [Comparison.Row] {
        var out = [Comparison.Row(name: tr("enjoyment"), values: brews.map { $0.tasting?.enjoyment.map { Say.number($0) } })]
        out += Tasting.Quality.allCases.map { q in Comparison.Row(name: BrewWords.quality(q), values: brews.map { $0.tasting?[q].map { Say.number($0) } }) }
        out.append(Comparison.Row(name: tr("words"), values: brews.map { b in (b.tasting?.words).flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } }))
        return out.filter { $0.values.contains { $0 != nil } }
    }

    private func legend(_ l: Line) -> some View {
        let look = Self.looks[(l.number - 1) % 4]
        return HStack(spacing: 12) {
            Path { p in p.move(to: CGPoint(x: 0, y: 6)); p.addLine(to: CGPoint(x: 40, y: 6)) }.stroke(look.0, style: StrokeStyle(lineWidth: 3.5, lineCap: look.1.isEmpty ? .round : .butt, dash: look.1)).frame(width: 40, height: 12)
            VStack(alignment: .leading) { Text("\(l.number). \(l.brew.title)").font(.serif(.headline)); Text("\(BrewWords.numbers(l.brew)), \(Say.day(l.brew.started))\(l.brew.simulated ? tr(", simulated") : "")").font(.subheadline).foregroundStyle(.quiet) }
        }
        .accessibilityElement(children: .combine)
    }

    private func lane(_ name: String, _ key: KeyPath<Trace, [Trace.Dot]>, _ jumps: KeyPath<Trace, [Trace.Jump]>?, _ height: CGFloat) -> some View {
        let top = (data.flatMap { $0.trace[keyPath: key].map(\.v) }.max() ?? 1) * 1.08
        return VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.serif(.headline))
            Chart {
                ForEach(data) { l in
                    let look = Self.looks[(l.number - 1) % 4], dots = l.trace[keyPath: key]
                    ForEach(dots) { d in LineMark(x: .value(tr("time"), d.t), y: .value(name, d.v), series: .value(tr("brew"), "\(l.number)-\(d.piece)")).foregroundStyle(look.0).lineStyle(StrokeStyle(lineWidth: 2.6, lineJoin: .round, dash: look.1)) }
                    if let jumps { JumpMarks(jumps: l.trace[keyPath: jumps], top: BrewGraph.most(top), color: look.0) }
                    if let end = dots.last { PointMark(x: .value(tr("time"), end.t), y: .value(name, end.v)).symbolSize(0).annotation(position: .topLeading, spacing: 2) { Text("\(l.number)").font(.caption.weight(.bold)).foregroundStyle(look.0) } }
                }
            }
            .chartPlotStyle { $0.padding(.trailing, 6) }
            .timeAxis(from: data.flatMap { [$0.trace.weight.first?.t ?? 0, $0.trace.pressure.first?.t ?? 0] }.min() ?? 0, to: data.map(\.trace.end).max() ?? 1)
            .valueAxis(top: top, lines: height > 130 ? 4 : 3)
            .frame(height: height).accessibilityLabel(name)
        }
    }

    private func load() async {
        var pairs: [(Brew, Recording)] = []
        for id in ids.prefix(4) { if let b = library.brew(id) { pairs.append((b, await library.recording(id) ?? Recording())) } }
        let ready = pairs
        data = await Task.detached { ready.enumerated().map { i, p in Line(id: p.0.id, number: i + 1, brew: p.0, recording: p.1, analysis: Analysis(brew: p.0, recording: p.1), trace: Trace(brew: p.0, recording: p.1)) } }.value
        align()
    }
    private func align() {
        for i in data.indices {
            let shift = Comparison.shift(data[i].brew, data[i].analysis, to: alignment)
            data[i].isAligned = shift != nil
            data[i].trace = Trace(brew: data[i].brew, recording: data[i].recording, shift: shift)
        }
    }
}
