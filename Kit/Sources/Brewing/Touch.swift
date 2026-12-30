import Foundation
import Model

/// Something that jumped away and came straight back: a touched cup, or a broken packet. It stays in the recording,
/// and no graph, figure or decision uses it. What doesn't come back is real, however fast it was.
public struct Touch: Hashable, Sendable {
    public var from, to: Double
    /// The reading furthest from where it was.
    public var value: Double

    /// Smallest jump that counts, and the longest it can last.
    struct Limits: Sendable {
        var least, longest, back: Double
        /// A shot adds a few grams a second, so a jump of two is already strange. A kettle can do that.
        static func weight(shot: Bool) -> Limits { Limits(least: shot ? 1.5 : 4, longest: 1.6, back: shot ? 0.8 : 1.5) }
        static let pressure = Limits(least: 4, longest: 0.6, back: 1.5)
    }
    /// The most any sensor for coffee can mean, in bar.
    static let highestBar = 20.0

    static func find(in points: [(t: Double, v: Double)], _ l: Limits) -> [Touch] {
        var out: [Touch] = [], i = 0
        while i + 1 < points.count {
            let a = points[i], near = points[(i + 1)...].prefix { $0.t - a.t <= 0.35 }
            // The first reading that is too far away. The one before it is where the weight really was.
            guard let k = near.indices.first(where: { abs(points[$0].v - a.v) > l.least }), k == i + 1 || abs(points[i + 1].v - a.v) > l.least * 0.25 else { i += 1; continue }
            let up = points[k].v > a.v
            var j = k + 1, back: Int?
            while j < points.count, points[j].t - a.t <= l.longest {
                // Back where it was, plus what may have been added honestly in the meantime.
                let gone = points[j].v - a.v, honest = l.least * 2 * (points[j].t - a.t)
                if gone > -l.back, gone < l.back + honest, j + 1 >= points.count || abs(points[j + 1].v - points[j].v) < l.least { back = j; break }
                j += 1
            }
            guard let back else { i += 1; continue }
            let inside = points[(i + 1)..<back].map(\.v), peak = up ? inside.max() : inside.min()
            // A steady rise that wobbles isn't a touch: it has to stand out from both sides.
            guard let peak, up ? peak - max(a.v, points[back].v) > l.least * 0.8 : min(a.v, points[back].v) - peak > l.least * 0.8 else { i += 1; continue }
            out.append(Touch(from: points[i + 1].t, to: points[back].t, value: peak)); i = back
        }
        return out
    }
}

extension Recording {
    /// The pressure without readings that can't be true.
    public var steadyPressure: [Pressure] {
        let bad = pressureTouches
        return pressure.filter { p in Self.isPossible(p.bar) && !bad.contains { p.t >= $0.from && p.t < $0.to } }
    }
    public var pressureTouches: [Touch] {
        let broken = pressure.filter { !Self.isPossible($0.bar) }.map { Touch(from: $0.t, to: $0.t, value: $0.bar) }
        return (broken + Touch.find(in: pressure.filter { Self.isPossible($0.bar) }.map { ($0.t, $0.bar) }, .pressure)).sorted { $0.from < $1.from }
    }
    static func isPossible(_ bar: Double) -> Bool { bar > -1 && bar <= Touch.highestBar }

    /// Touches of the cup or the dripper, with the grams they showed. Swirls and stirs aren't among them.
    public func weightTouches(excluded: [Exclusion], shot: Bool, until end: Double = .infinity) -> [Touch] {
        let points = weight.filter { $0.t <= end }.map { (t: $0.t, v: $0.grams - offset(at: $0.t)) }
        let known = excluded.filter { ($0.reason == .bump || $0.reason == .lifted) && $0.to < end && $0.to - $0.from < 3 }.map { Touch(from: $0.from, to: $0.to, value: 0) }
        let found = Touch.find(in: points.filter { p in !excluded.contains { p.t >= $0.from && p.t < $0.to } }, .weight(shot: shot))
        // One accident can be noticed twice, going up and coming down.
        var one: [Touch] = []
        for x in (known + found).sorted(by: { $0.from < $1.from }) {
            if let last = one.last, x.from <= last.to + 0.25 { one[one.count - 1].to = max(last.to, x.to) } else { one.append(x) }
        }
        return one.compactMap { x in
            guard let before = points.last(where: { $0.t < x.from })?.v ?? points.first?.v, let far = points.filter({ $0.t >= x.from && $0.t < x.to }).max(by: { abs($0.v - before) < abs($1.v - before) }) else { return nil }
            return Touch(from: x.from, to: x.to, value: far.v)
        }
    }
}
