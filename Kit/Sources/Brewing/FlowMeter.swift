import Foundation

/// Flow worked out from weight: the slope of the straight line that fits the last second best.
/// The idea comes from dot remote's FlowEstimator; a fitted line is calmer than two end points.
public struct FlowMeter: Sendable {
    public var window: Double
    private var points: [(t: Double, g: Double)] = []
    public init(window: Double = 1) { self.window = window }
    public mutating func reset() { points = [] }

    /// Grams each second, or nil until there is enough to say.
    public mutating func add(_ grams: Double, at t: Double) -> Double? {
        if let last = points.last, t - last.t > 1 || t <= last.t { points = [] }
        points.append((t, grams))
        while points.count > 2, t - points[1].t >= window { points.removeFirst() }
        return Self.slope(points)
    }

    static func slope(_ points: [(t: Double, g: Double)]) -> Double? {
        guard let first = points.first, let last = points.last, points.count >= 3, last.t - first.t >= 0.25 else { return nil }
        let n = Double(points.count), mt = points.reduce(0) { $0 + $1.t } / n, mg = points.reduce(0) { $0 + $1.g } / n
        var top = 0.0, bottom = 0.0
        for p in points { top += (p.t - mt) * (p.g - mg); bottom += (p.t - mt) * (p.t - mt) }
        return bottom > 0 ? top / bottom : nil
    }
}
