import Foundation
import Model

/// A finished brew looked at once more, from what was recorded. It only answers what was measured at a moment:
/// it holds no brew that could be saved, takes no coffee and knows no device.
public struct Playback: Sendable {
    public struct Moment: Hashable, Sendable {
        public var grams, flow, bar: Double?
        /// The step of the recipe that was going on.
        public var step: Int?
        /// Someone held the brewer, so nothing counts.
        public var isHandsOn = false
    }
    /// Seconds from where the brew began to where it was over.
    public let length: Double
    private let curve: [CurvePoint], bars: [Recording.Pressure], steps: [(at: Double, step: Int)], held: [Exclusion], from: Double

    /// Nil when nothing was measured.
    public init?(_ brew: Brew, _ recording: Recording) {
        let last = max(recording.weight.last?.t ?? 0, recording.pressure.last?.t ?? 0), start = brew.from, end = brew.duration > 0 ? brew.to : last
        from = start; length = max(end - start, 1)
        curve = Analysis.curve(recording, excluded: brew.excluded, shot: brew.method.weighsBeverage, from: start, until: end)
        bars = recording.steadyPressure.filter { $0.t >= start && $0.t <= end }
        steps = brew.stepsTaken.compactMap { e in e.step.map { (e.at, $0) } }
        held = brew.excluded.filter { $0.reason == .handsOn }
        if curve.isEmpty, bars.isEmpty { return nil }
    }

    /// What was measured `t` seconds after the beginning. An old reading is never shown as if it were new.
    public func moment(at t: Double) -> Moment {
        let at = from + min(max(t, 0), length)
        var m = Moment()
        if let p = Self.last(curve, \.t, at), at - p.t < 1 { m.grams = p.grams; m.flow = p.flow.map { max($0, 0) } }
        if let p = Self.last(bars, \.t, at), at - p.t < 1 { m.bar = p.bar }
        m.step = steps.last { $0.at <= at + 0.001 }?.step
        m.isHandsOn = held.contains { at >= $0.from && at < $0.to }
        return m
    }

    /// The last one at or before a time, in a list that is in order.
    private static func last<T>(_ all: [T], _ time: KeyPath<T, Double>, _ at: Double) -> T? {
        var low = 0, high = all.count
        while low < high { let mid = (low + high) / 2; if all[mid][keyPath: time] <= at { low = mid + 1 } else { high = mid } }
        return low > 0 ? all[low - 1] : nil
    }
}

/// Until build 11, "replay" ran a whole brew from a recording and kept it as a brew of its own.
public enum Replays {
    /// Pairs worth a closer look: a brew marked as simulated, and an earlier one of the same kind that took as long.
    public static func likely(in brews: [Brew]) -> [(replay: Brew, original: Brew)] {
        func whole(_ b: Brew) -> Double { b.marks?.measured?.duration ?? b.duration }
        return brews.filter { b in b.simulated && b.recordedIn == nil && !b.devices.isEmpty && b.devices.allSatisfy { $0.model == "simulated" } }.flatMap { b in
            brews.filter { $0.id != b.id && $0.started < b.started && $0.method.weighsBeverage == b.method.weighsBeverage && abs(whole($0) - whole(b)) < 3 }.sorted { $0.started > $1.started }.map { (b, $0) }
        }
    }

    /// True only when every reading of one is a reading of the other, in the same order and at the same time.
    /// Two real brews never do that: even the noise of the scale would have to be the same.
    public static func isSame(_ replay: Recording, as original: Recording) -> Bool {
        let w = replay.weight.map { ($0.t, $0.grams) }, p = replay.pressure.map { ($0.t, $0.bar) }
        guard w.count + p.count >= 20, Set((w + p).map(\.1)).count >= 5 else { return false }
        return isPart(w, of: original.weight.map { ($0.t, $0.grams) }) && isPart(p, of: original.pressure.map { ($0.t, $0.bar) })
    }
    private static func isPart(_ some: [(Double, Double)], of all: [(Double, Double)]) -> Bool {
        // Nearly all of it, so a short piece that happens to fit isn't enough. The last moment could get lost.
        guard some.count <= all.count, Double(some.count) >= Double(all.count) * 0.8 else { return false }
        guard let first = some.first else { return all.isEmpty }
        guard let start = all.firstIndex(where: { abs($0.0 - first.0) < 0.002 }), start + some.count <= all.count else { return false }
        return zip(some, all[start...]).allSatisfy { abs($0.0 - $1.0) < 0.002 && $0.1 == $1.1 }
    }
}
