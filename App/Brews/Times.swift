import Brewing
import Model
import SwiftUI

/// Where a brew began and where it was over, moved by hand. The readings are never changed, and there is always a way back to what was measured.
struct TimesCorrection: View {
    let brew: Brew
    let save: (Brew) -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var recording: Recording?
    @State private var begin: Double?
    @State private var end: Double?

    /// The brew with the two moments where they are now.
    private var moved: Brew { var b = brew; if let recording { b.move(begin: begin, end: end, in: recording) }; return b }
    private var measured: Double { brew.marks?.measured?.duration ?? brew.duration }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let recording {
                    let b = moved, latest = max(b.latestEnd(in: recording), 1), isShot = b.method.weighsBeverage
                    let from = Binding<Double>(get: { b.from }, set: { set(begin: $0, latest) }), to = Binding<Double>(get: { b.to }, set: { set(end: $0, latest) })
                    VStack(alignment: .leading, spacing: 28) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) { Text(Say.number(b.duration, 1)).font(.system(size: 64, weight: .medium, design: .serif)).monospacedDigit().contentTransition(.numericText()); Text("s").font(.serif(.title3)) }
                            if let w = b.finalWeight { Text("\(Say.weight(w)) g \(isShot ? tr("in the cup") : tr("of water"))").font(.serif(.title3)) }
                        }
                        .accessibilityElement(children: .combine)
                        TimesGraph(brew: brew, recording: recording, latest: latest, begin: from, end: to)
                        moment(tr("it began at"), from, starts(recording), isSet: begin != nil)
                        moment(tr("it was over at"), to, ends(recording), isSet: end != nil)
                        VStack(alignment: .leading, spacing: 12) {
                            if begin != nil || end != nil { Button(tr("back to what was measured"), systemImage: "arrow.uturn.backward") { withAnimation { begin = nil; end = nil } }.buttonStyle(ChipButton(rest: Theme.block)) }
                            Text(tr("time, weight and \(isShot ? tr("stages") : tr("pours")) follow. every reading is kept.")).font(.footnote).foregroundStyle(.quiet)
                        }
                    }
                    .column().padding(.vertical, 12)
                }
            }
            .page().navigationTitle(tr("times")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { save(moved); dismiss() } } }
            .task { begin = brew.marks?.begin; end = brew.marks?.end; recording = await library.recording(brew.id) ?? Recording() }
        }
        .tint(.ink)
    }

    private func set(begin t: Double, _ latest: Double) { let t = (min(max(t, 0), moved.to - 1) * 100).rounded() / 100; begin = t < 0.05 ? nil : t }
    private func set(end t: Double, _ latest: Double) { let t = (min(max(t, moved.from + 1), latest) * 100).rounded() / 100; end = abs(t - measured) < 0.05 ? nil : t }

    /// The exact number, and the moments the readings suggest.
    private func moment(_ name: String, _ t: Binding<Double>, _ known: [(String, Double)], isSet: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NumberDial(name: name, unit: "s", value: Binding(get: { (t.wrappedValue * 10).rounded() / 10 }, set: { if let v = $0, abs(v - t.wrappedValue) >= 0.05 { t.wrappedValue = v } }), step: 0.1, tone: isSet ? .water : .plain, isWide: true)
            FlowRow { ForEach(known, id: \.0) { k in let isOn = abs(k.1 - t.wrappedValue) < 0.05; Button("\(k.0), \(Say.number(k.1, 1)) s") { withAnimation(.snappy) { t.wrappedValue = k.1 } }.buttonStyle(ChipButton(isOn: isOn, rest: Theme.block)).accessibilityAddTraits(isOn ? .isSelected : []) } }
        }
    }

    private func starts(_ r: Recording) -> [(String, Double)] {
        let known = brew.marks(in: r), drip = brew.events.first { $0.kind == .firstDrip }?.at
        let water = brew.method.weighsBeverage ? nil : Analysis(brew: whole(r), recording: r).pours.first?.from
        return tidy([(tr("the start"), 0), (tr("first pressure"), known?.firstPressure), (tr("first water"), water), (tr("first drip"), drip ?? (brew.method.weighsBeverage ? Analysis(brew: whole(r), recording: r)["firstDrip"].map { $0.value + (known?.firstPressure ?? 0) } : nil))])
    }
    private func ends(_ r: Recording) -> [(String, Double)] {
        let lift = brew.excluded.last { $0.reason == .lifted && $0.from <= r.weight.last?.t ?? 0 }?.from
        let last = brew.method.weighsBeverage ? nil : Analysis(brew: whole(r), recording: r).pours.last?.to
        return tidy([(tr("the flow ended"), brew.marks(in: r)?.flowEnd), (tr("last pour ended"), last), (tr("drained"), brew.events.last { $0.kind == .drawdownEnd }?.at), (brew.method.weighsBeverage ? tr("the cup was lifted") : tr("lifted off"), lift), (tr("as measured"), measured)])
    }
    private func whole(_ r: Recording) -> Brew { var b = brew; b.marks = nil; b.duration = brew.latestEnd(in: r); return b }
    private func tidy(_ all: [(String, Double?)]) -> [(String, Double)] { all.reduce(into: []) { out, m in if let t = m.1, !out.contains(where: { abs($0.1 - t) < 0.1 }) { out.append((m.0, t)) } } }
}

/// Everything that was recorded, with a handle at each end of the brew.
private struct TimesGraph: View {
    let brew: Brew, recording: Recording, latest: Double
    @Binding var begin: Double
    @Binding var end: Double
    @State private var trace: Trace?
    @State private var held: Held?
    private enum Held { case begin, end }
    private let high: CGFloat = 210

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .topLeading) {
                    Theme.block
                    if let trace {
                        let both = !trace.pressure.isEmpty && !trace.weight.isEmpty
                        if !trace.pressure.isEmpty { line(trace.pressure).stroke(.ink, style: Self.stroke).frame(height: both ? high * 0.42 : high * 0.86).padding(.top, 12) }
                        if !trace.weight.isEmpty { line(trace.weight).stroke(.water, style: Self.stroke).frame(height: both ? high * 0.42 : high * 0.86).padding(.top, both ? high * 0.52 : 12) }
                    }
                    // What lies outside doesn't count.
                    Theme.paper.opacity(0.72).frame(width: max(x(begin, w), 0))
                    Theme.paper.opacity(0.72).frame(width: max(w - x(end, w), 0)).offset(x: x(end, w))
                    ForEach([Held.begin, .end], id: \.self) { h in Rectangle().fill(.ink).frame(width: held == h ? 4 : 2.5).offset(x: min(max(x(h == .begin ? begin : end, w) - 1.25, 0), w - 2.5)) }
                    handle(.begin, w); handle(.end, w)
                }
                .coordinateSpace(.named(tr("times")))
            }
            .frame(height: high).clipShape(.rect(cornerRadius: 18)).environment(\.layoutDirection, .leftToRight)
            HStack { Text("0 s"); Spacer(); if let trace { Text([trace.pressure.isEmpty ? nil : tr("pressure above"), trace.weight.isEmpty ? nil : tr("weight")].compactMap { $0 }.joined(separator: ", ")) }; Spacer(); Text("\(Say.number(latest, 0)) s") }.font(.caption.monospacedDigit()).foregroundStyle(.quiet)
        }
        .task {
            var b = brew; b.marks = nil; b.duration = latest
            let whole = b, r = recording
            trace = await Task.detached { Trace(brew: whole, recording: r) }.value
        }
        .sensoryFeedback(.selection, trigger: held)
    }

    private static let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
    private func x(_ t: Double, _ w: CGFloat) -> CGFloat { min(max(t / latest, 0), 1) * w }
    private func line(_ dots: [Trace.Dot]) -> TimeLine { TimeLine(dots: dots.map { ($0.t, $0.v, $0.piece) }, length: latest) }

    private func handle(_ which: Held, _ w: CGFloat) -> some View {
        let t = which == .begin ? $begin : $end, at = x(t.wrappedValue, w), isFirst = which == .begin
        return ZStack(alignment: isFirst ? .bottomLeading : .topTrailing) {
            Color.clear
            Circle().fill(.ink).overlay { Image(systemName: isFirst ? "chevron.right" : "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(.paper) }.frame(width: 28, height: 28).scaleEffect(held == which ? 1.25 : 1).frame(maxWidth: .infinity).padding(8)
        }
        .frame(width: 48, height: high).contentShape(.rect)
        .position(x: min(max(at, 18), w - 18), y: high / 2)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(tr("times"))).onChanged { d in held = which; t.wrappedValue = Double(d.location.x / w) * latest }.onEnded { _ in held = nil })
        .animation(.snappy(duration: 0.15), value: held)
        .accessibilityElement().accessibilityLabel(isFirst ? tr("where it began") : tr("where it was over")).accessibilityValue(tr("\(Say.number(t.wrappedValue, 1)) seconds"))
        .accessibilityAdjustableAction { d in t.wrappedValue += d == .increment ? 0.5 : -0.5 }
    }
}

/// One line over the whole recording. Pieces with a gap between them are never joined.
private struct TimeLine: Shape {
    let dots: [(t: Double, v: Double, piece: Int)], length: Double
    nonisolated func path(in r: CGRect) -> Path {
        let top = max(dots.map(\.v).max() ?? 1, 0.1)
        return Path { p in
            var piece: Int?
            for d in dots {
                let q = CGPoint(x: r.minX + d.t / length * r.width, y: r.maxY - max(d.v, 0) / top * r.height)
                if d.piece == piece { p.addLine(to: q) } else { p.move(to: q); piece = d.piece }
            }
        }
    }
}

/// Shown when an older version counted what came back on the scale. Nothing is changed before the person says so.
struct WeightRepair: View {
    let brew: Brew
    let save: (Brew) -> Void
    @Environment(Library.self) private var library
    @State private var right: Double?
    var body: some View {
        // Something has to be there for the search to begin.
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
            if let right, let was = brew.finalWeight, brew.beverage == nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("was it \(Say.weight(right)) g?")).font(.serif(.title3))
                    Text(tr("\(Say.weight(was)) g is saved, but that counts what was put on the scale after the cup was lifted. before that it was \(Say.weight(right)) g.")).font(.subheadline)
                    FlowRow {
                        Button(tr("use \(Say.weight(right)) g")) { var b = brew; b.finalWeight = right; save(b) }.buttonStyle(ChipButton(isOn: true))
                        Button(tr("\(Say.weight(was)) g is right")) { var b = brew; b.beverage = was; save(b) }.buttonStyle(ChipButton())
                    }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block().padding(.bottom, 24)
            }
        }
        .task(id: [brew.finalWeight, brew.duration]) {
            guard brew.method.weighsBeverage, let r = await library.recording(brew.id) else { return }
            let b = brew; right = await Task.detached { b.weightBeforeLifting(in: r) }.value
        }
    }
}
