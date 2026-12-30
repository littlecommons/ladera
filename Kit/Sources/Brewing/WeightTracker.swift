import Foundation
import Model

/// Turns raw grams into a total that can be trusted, and says when it can't.
///
/// While someone swirls, lifts the dripper or knocks the scale, the total stays where it was and the stretch is
/// marked as excluded. When the weight is back and calm, counting goes on from the same total.
public struct WeightTracker: Sendable {
    public enum State: Equatable, Sendable {
        case waiting
        case measuring
        case handsOn
        /// After a swirl, until the weight is calm.
        case settling
        /// The weight fell or jumped in a way no pour can.
        case disturbed(lifted: Bool)
    }

    public private(set) var state = State.waiting
    /// Grams of water or beverage. It keeps its last good value while the scale can't be trusted.
    public private(set) var total: Double?
    public private(set) var flow: Double?
    public private(set) var offset = 0.0
    /// Whether anything was weighed yet, so that `offset` means something.
    public var hasOffset: Bool { !offsets.isEmpty }
    public private(set) var excluded: [Exclusion] = []
    public private(set) var offsets: [Curve.Point] = []
    public private(set) var lastReading: Double?
    public private(set) var duplicates = 0
    /// When the weight stopped making sense.
    public private(set) var since = 0.0

    private var meter = FlowMeter()
    private var recent: [(t: Double, g: Double)] = []
    /// The last two seconds, to notice what jumped and came back, and the flow that was believed then.
    private var trail: [(t: Double, v: Double)] = []
    private var flows: [(t: Double, v: Double)] = []
    private let isShot: Bool
    private var before = 0.0
    /// The least it weighed while it made no sense. A cup that was taken away weighs far less than one somebody touched.
    private var lowest = 0.0
    /// Since when it is near its old weight again.
    private var backSince: Double?
    private var reason = Exclusion.Reason.lifted
    private var calmSince: Double?
    private var zeroNext = false
    private var lastDevice: (time: Double, grams: Double)?

    /// Faster than any hand pours, grams each second.
    static let fastest = 16.0
    static let calm = 0.5
    /// The same for coffee into a cup, and the smallest jump that can't be either.
    private var quickest: Double { isShot ? 10 : Self.fastest }
    private var jump: Double { isShot ? 4 : 9 }

    public init(shot: Bool = false) { isShot = shot }

    public var isMeasuring: Bool { state == .measuring }

    /// Takes the current weight as nothing.
    public mutating func zero(at t: Double) {
        guard let last = recent.last else { return }
        setOffset(Self.middle(recent.filter { last.t - $0.t <= 0.5 }.map(\.g)), at: t)
        total = 0; flow = 0; before = 0; meter.reset(); state = .measuring; trail = []; flows = []
    }

    /// Starts at a known offset, for a start that was only noticed a moment later.
    /// Without one, the first reading that comes counts as empty.
    public mutating func begin(offset: Double?, at t: Double) {
        guard let offset else { zeroNext = true; state = .measuring; total = 0; before = 0; return }
        setOffset(offset, at: t); meter.reset(); state = .measuring; total = recent.last.map { $0.g - offset } ?? 0; before = 0
    }

    private mutating func setOffset(_ value: Double, at t: Double) { offset = value; offsets.append(.init(t, value)) }

    /// Moves every stored time, once the real start of the brew is known.
    public mutating func forgetHistory() { excluded = []; offsets = [] }

    /// Returns false for a reading that was seen already.
    @discardableResult
    public mutating func receive(_ grams: Double, deviceTime: Double? = nil, at t: Double) -> Bool {
        guard grams.isFinite else { return false }
        if let last = recent.last {
            // The same packet delivered twice arrives almost at once with the same clock and weight.
            if t <= last.t || (t - last.t < 0.02 && grams == last.g && lastDevice?.time == deviceTime) { duplicates += 1; return false }
        }
        lastDevice = deviceTime.map { ($0, grams) }
        let silence = lastReading.map { t - $0 } ?? 0, gap = silence > 2
        lastReading = t
        recent.append((t, grams))
        if zeroNext { zeroNext = false; setOffset(grams, at: t) }
        while recent.count > 2, t - recent[0].t > 1.2 { recent.removeFirst() }
        let net = grams - offset

        switch state {
        case .waiting:
            total = net; flow = meter.add(net, at: t)
        case .measuring:
            if gap {
                // Water poured while the scale was away is still on it. A scale that restarted is not.
                if net < before - 4 { disturb(lifted: true, from: t, keeping: total ?? 0) } else if net > before + quickest * silence + 3 { disturb(lifted: false, from: t, keeping: total ?? 0) } else { accept(net, at: t) }
            } else if let jump = suddenChange(at: t) {
                disturb(lifted: jump.fell, from: jump.since, keeping: jump.level)
            } else { accept(net, at: t) }
        case .handsOn: break
        case .settling, .disturbed: tryToReturn(net, at: t)
        }
        return true
    }

    private mutating func accept(_ net: Double, at t: Double) {
        total = net; before = max(net, 0)
        flow = meter.add(net, at: t).map { abs($0) < 0.15 ? 0 : $0 }
        trail.append((t, net)); trail.removeAll { t - $0.t > 2 }
        flows.append((t, flow ?? 0)); flows.removeAll { t - $0.t > 1.2 }
        // A touch too small to notice at once shows itself when the weight is back.
        if let x = Touch.find(in: trail, .weight(shot: isShot)).last, x.to < t {
            excluded.append(Exclusion(from: x.from, to: x.to, reason: .bump))
            trail.removeAll { $0.t < x.to }; flows = []; meter.reset()
            for p in trail { flow = meter.add(p.v, at: p.t) ?? 0 }
        }
    }

    /// The weight went up more than the flow so far explains. It may be a touch, so nothing is decided on it for a moment.
    public var isSudden: Bool {
        guard isMeasuring, let last = trail.last else { return false }
        let usual = max(flows.first?.v ?? 0, 0)
        return trail.contains { last.t - $0.t <= 0.9 && last.v - $0.v > (isShot ? 1.5 : 4) + usual * 2.5 * (last.t - $0.t) }
    }

    /// Compares with the reading about a third of a second ago.
    private func suddenChange(at t: Double) -> (fell: Bool, since: Double, level: Double)? {
        guard let now = recent.last, let old = recent.last(where: { t - $0.t >= 0.25 }) ?? recent.first, now.t > old.t else { return nil }
        let change = now.g - old.g, span = max(now.t - old.t, 0.1)
        let level = old.g - offset
        if change < -7 { return (true, old.t, level) }
        if change > max(jump, quickest * span * 1.6) { return (false, old.t, level) }
        return nil
    }

    private mutating func disturb(lifted: Bool, from t: Double, keeping level: Double) {
        state = .disturbed(lifted: lifted); reason = lifted ? .lifted : .bump
        since = t; before = max(level, 0); lowest = before; backSince = nil; total = before; flow = nil; calmSince = nil; meter.reset(); trail = []; flows = []
    }

    public mutating func beginHandsOn(at t: Double) {
        if state == .measuring || state == .waiting { before = max(total ?? 0, 0); since = t }
        state = .handsOn; reason = .handsOn; total = before; flow = nil; calmSince = nil; meter.reset(); trail = []; flows = []
    }

    public mutating func endHandsOn(at t: Double) {
        guard state == .handsOn else { return }
        excluded.append(Exclusion(from: since, to: t, reason: .handsOn))
        state = .settling; reason = .settling; since = t; calmSince = nil
    }

    private var spread: Double? {
        guard let last = recent.last else { return nil }
        let few = recent.filter { last.t - $0.t <= 0.7 }
        guard few.count >= 3, let low = few.map(\.g).min(), let high = few.map(\.g).max(), last.t - few[0].t >= 0.45 else { return nil }
        return high - low
    }

    /// True while hands are on the brew but the weight is back and calm.
    public var looksReturned: Bool {
        guard let spread, let last = recent.last else { return false }
        return spread <= Self.calm && abs(last.g - offset - before) <= 8
    }

    private mutating func tryToReturn(_ net: Double, at t: Double) {
        let isCalm = (spread ?? .infinity) <= Self.calm
        calmSince = isCalm ? (calmSince ?? t) : (calmSince.map { t - $0 > 1 ? $0 : nil } ?? nil)
        let away = t - since, change = net - before
        lowest = min(lowest, net)
        if change < -30 { backSince = nil } else if backSince == nil { backSince = t }
        // A nudge is over at once and the weight is where it would have been. Anything longer is a cup in somebody's hand.
        let isNudge = (backSince ?? t) - since < 1 && change > -3 && change < quickest * away + 3
        if isShot, state != .settling, reason == .lifted, lowest < before - 30, !isNudge {
            // The cup was taken away. Whatever it weighs when it comes back, nothing of that is coffee from this shot.
            if away > 0.5, net > -3, let slope, slope > -1, slope < quickest, steady { return resume(at: t, movingOffsetBy: change) }
        } else if state == .settling {
            // After a swirl a few grams either way are drips and nudges, not water.
            if isCalm, abs(change) <= 8 { return resume(at: t, movingOffsetBy: abs(change) > 0.3 ? change : 0) }
            // It stands on something else now: a brewer that drains into a cup came back with the cup.
            if isCalm, change > 40, let calmSince, t - calmSince > 1.5 { return resume(at: t, movingOffsetBy: change) }
            // Already pouring again on a dripper that is back.
            if away > 0.5, change > -8, change < 40, let slope = slope, slope > 1.5, slope < Self.fastest, steady { return resume(at: t, movingOffsetBy: change - slope * 0.4) }
        } else {
            // A knock while pouring: the weight is back on the path it was on.
            if away > 0.3, change > -3, change < Self.fastest * away + 3, let slope = slope, slope > -3, slope < Self.fastest, steady { return resume(at: t, movingOffsetBy: 0) }
            // Someone leaned on it and let go. Nothing that is lifted off weighs so little.
            if reason == .lifted, away > 0.5, change > -30, change < Self.fastest * away + 3, net > -3, let slope = slope, slope > -1, slope < Self.fastest, steady { return resume(at: t, movingOffsetBy: 0) }
        }
        // The scale was set to zero in the middle of pouring: it says nothing, and the water goes on.
        if reason == .lifted, away > 0.5, change < -7, let slope, slope > 1, slope < Self.fastest, steady, let first = recent.last(where: { t - $0.t >= 0.5 }), first.g > -1, first.g < slope * away + 1 {
            return resume(at: t, movingOffsetBy: change - slope * away)
        }
        // Something was added to or taken off the scale for good, and pouring starts from the new weight.
        if let calmSince, !isCalm, t - calmSince > 1, let slope, slope > 1, slope < Self.fastest, steady, let first = recent.first {
            return resume(at: t, movingOffsetBy: first.g - offset - before)
        }
        if case .disturbed(lifted: false) = state, let calmSince, t - calmSince > 2 { resume(at: t, movingOffsetBy: change) }
    }

    private var slope: Double? { recent.last.flatMap { last in FlowMeter.slope(recent.filter { last.t - $0.t <= 0.5 }) } }
    /// No jumps within the last half second.
    private var steady: Bool {
        guard let last = recent.last else { return false }
        let few = recent.filter { last.t - $0.t <= 0.5 }
        return few.count >= 3 && zip(few, few.dropFirst()).allSatisfy { abs($1.g - $0.g) <= max(Self.fastest * 1.6 * ($1.t - $0.t), 1.2) }
    }

    private mutating func resume(at t: Double, movingOffsetBy change: Double) {
        excluded.append(Exclusion(from: since, to: t, reason: reason))
        if change != 0 { setOffset(offset + change, at: t) }
        state = .measuring; meter.reset(); calmSince = nil; trail = []; flows = []
        if let last = recent.last { recent = [last]; accept(last.g - offset, at: t) }
        flow = 0
    }

    /// Closes whatever is open, for the end of the brew.
    public mutating func finish(at t: Double) {
        switch state {
        case .handsOn, .settling, .disturbed: if t > since { excluded.append(Exclusion(from: since, to: t, reason: reason)) }
        case .waiting, .measuring: break
        }
    }

    static func middle(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.isEmpty ? 0 : s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
