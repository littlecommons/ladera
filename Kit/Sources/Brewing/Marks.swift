import Foundation
import Model

extension Recording {
    /// When pressure began to build: where it left nothing behind on its way to 0.4 bar.
    public var firstPressure: Double? {
        let p = steadyPressure
        guard var i = p.firstIndex(where: { $0.bar >= 0.4 }) else { return nil }
        while i > 0, p[i - 1].bar >= 0.1, p[i].t - p[i - 1].t < 2 { i -= 1 }
        return p[i].t
    }
}

extension Analysis {
    /// When coffee stopped running into the cup: the end of the last stretch at 0.3 g/s or more that brought a gram.
    /// Single drops afterwards aren't flow. Nil when it was still running at the last reading.
    public static func flowEnd(in curve: [CurvePoint]) -> Double? {
        var runs: [(from: Double, to: Double)] = []
        for p in curve where (p.flow ?? 0) >= Rule.stillFlowing {
            if let last = runs.last, p.t - last.to < Rule.joinGap { runs[runs.count - 1].to = p.t } else { runs.append((p.t, p.t)) }
        }
        guard let run = runs.last(where: { r in (grams(at: r.to, in: curve) ?? 0) - (grams(at: r.from, in: curve) ?? 0) >= 1 }), let last = curve.last?.t, last - run.to > 0.3 else { return nil }
        return run.to
    }
}

extension Brew {
    /// The steps in the order they were really done. Going back takes the ones after it out again.
    var stepsTaken: [BrewEvent] {
        events.filter { $0.kind == .step && $0.step != nil }.sorted { $0.at < $1.at }.reduce(into: []) { all, e in
            guard let i = all.firstIndex(where: { $0.step! >= e.step! }) else { return all.append(e) }
            let known = all[i]
            all.removeSubrange(i...); all.append(known.step == e.step ? known : e)
        }
    }

    /// What the readings say about a shot. Marks the person moved stay.
    public func marks(in recording: Recording) -> Marks? {
        guard method.weighsBeverage else { return marks }
        var m = marks ?? Marks()
        let whole = m.measured?.duration ?? duration
        m.firstPressure = m.firstPressure ?? recording.firstPressure
        m.flowEnd = m.flowEnd ?? Analysis.flowEnd(in: Analysis.curve(recording, excluded: excluded, shot: true, until: whole > 0 ? whole : .infinity))
        return m == Marks() ? nil : m
    }

    /// The last moment that can be the end: everything recorded, or what was timed without a scale.
    public func latestEnd(in recording: Recording) -> Double {
        max(recording.weight.last?.t ?? 0, recording.pressure.last?.t ?? 0, marks?.measured?.duration ?? duration)
    }

    /// Moves the beginning and the end. Nil is where it was measured. No reading changes, and time and weight follow.
    public mutating func move(begin: Double?, end: Double?, in recording: Recording) {
        var m = marks(in: recording) ?? Marks()
        let measured = m.measured ?? .init(duration: duration, finalWeight: finalWeight)
        m.begin = begin; m.end = end; m.measured = m.isMoved ? measured : nil
        marks = m == Marks() ? nil : m
        duration = max((end ?? measured.duration) - (begin ?? 0), 0)
        let curve = end == nil ? [] : Analysis.curve(recording, excluded: excluded, shot: method.weighsBeverage, until: to)
        finalWeight = end.flatMap { Analysis.grams(at: $0, in: curve) }.map { ($0 * 100).rounded() / 100 } ?? measured.finalWeight
    }

    /// What was in the cup before it was lifted, when something else was saved. Older versions could count what came back.
    public func weightBeforeLifting(in recording: Recording) -> Double? {
        guard method.weighsBeverage, marks?.isMoved != true, let finalWeight, let lift = excluded.first(where: { $0.reason == .lifted && $0.to <= duration + 0.1 })?.from,
              let real = Analysis.curve(recording, excluded: excluded, shot: true, until: lift).last(where: { $0.grams != nil })?.grams, abs(real - finalWeight) > 5,
              // Coffee that ran into the cup after it was put back is real.
              let after = Analysis.curve(recording, excluded: excluded, shot: true, until: duration).last(where: { $0.grams != nil })?.grams, abs(after - finalWeight) > 5 else { return nil }
        return (after * 100).rounded() / 100
    }
}
