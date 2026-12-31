import Foundation
import Model

/// The lines of an earlier brew, to stand behind a new one. They are only something to look at: no step, cue or
/// judgement ever comes from them. Times count from where that brew began.
public struct Followed: Sendable {
    public struct Point: Hashable, Sendable { public let t, value: Double; public let piece: Int }
    public private(set) var weight: [Point] = [], flow: [Point] = [], pressure: [Point] = []
    public let firstPressure: Double?
    public let length: Double

    /// Nil when nothing was measured.
    public init?(_ brew: Brew, _ recording: Recording, points: Int = 160) {
        let from = brew.from, last = max(recording.weight.last?.t ?? 0, recording.pressure.last?.t ?? 0), end = brew.duration > 0 ? brew.to : last
        length = max(end - from, 1)
        firstPressure = brew.method.weighsBeverage ? recording.firstPressure.map { max($0 - from, 0) } : nil
        let curve = Analysis.curve(recording, excluded: brew.excluded, shot: brew.method.weighsBeverage, from: from, until: end), every = max(curve.count / points, 1)
        var piece = 0
        for (i, p) in curve.enumerated() {
            guard let g = p.grams else { piece += 1; continue }
            guard i % every == 0 else { continue }
            weight.append(Point(t: p.t - from, value: g, piece: piece))
            if let f = p.flow { flow.append(Point(t: p.t - from, value: max(f, 0), piece: piece)) }
        }
        let bars = recording.steadyPressure.filter { $0.t >= from && $0.t <= end }, step = max(bars.count / points, 1)
        var part = 0, before: Double?
        for (i, p) in bars.enumerated() {
            if let before, p.t - before > 1 { part += 1 }
            before = p.t
            if i % step == 0 { pressure.append(Point(t: p.t - from, value: p.bar, piece: part)) }
        }
        if weight.isEmpty, pressure.isEmpty { return nil }
    }

    /// How much later the lines stand, so that both shots begin with their first pressure. Until the new one has any,
    /// they wait at `now`. Nil for `now` when nothing measures the pressure or the brew is over.
    public func later(first: Double?, now: Double?) -> Double {
        guard let mine = firstPressure else { return 0 }
        if let first { return first - mine }
        return now.map { max($0 - mine, 0) } ?? 0
    }
}
