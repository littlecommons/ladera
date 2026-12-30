import Foundation

/// One simulated pour-over (98 °C, three pours) and one simulated low-pressure shot. Not real brews.
nonisolated struct Sample { var t, w, f, p: Double }

nonisolated enum Phase { case pour(target: Double, flow: Double), hands(String), wait, drawdown }

nonisolated struct Step { var name: String; var start, end: Double; var phase: Phase; var from: Double }

nonisolated let threePours: [Step] = [
    .init(name: "bloom", start: 0, end: 10, phase: .pour(target: 50, flow: 5), from: 0),
    .init(name: "swirl", start: 10, end: 16, phase: .hands("moderate"), from: 50),
    .init(name: "wait", start: 16, end: 40, phase: .wait, from: 50),
    .init(name: "pour", start: 40, end: 60, phase: .pour(target: 150, flow: 5), from: 50),
    .init(name: "wait", start: 60, end: 70, phase: .wait, from: 150),
    .init(name: "pour", start: 70, end: 88, phase: .pour(target: 240, flow: 5), from: 150),
    .init(name: "swirl", start: 88, end: 93, phase: .hands("gentle"), from: 240),
    .init(name: "drain", start: 93, end: 195, phase: .drawdown, from: 240),
]

nonisolated struct Rng { var s: UInt64; mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s % 10_000) / 10_000 } }

nonisolated func simulatePour() -> [Sample] {
    var r = Rng(s: 88), w = 0.0, f = 0.0, out: [Sample] = [], wobble = 0.0
    for i in 0..<1950 {
        let t = Double(i) / 10
        var goal = 0.0
        for s in threePours { if case .pour(let target, let flow) = s.phase, t >= s.start + 0.6, w < target - 0.8, t < s.end + 6 {
            // A hand: a little fast in the middle of the second pour, slow in the third.
            var hand = flow
            if t > 46, t < 52 { hand = 7.4 }
            if t > 74, t < 79 { hand = 3.1 }
            goal = hand; break } }
        wobble += (r.next() - 0.5) * 0.35 - wobble * 0.12
        f += ((goal > 0 ? goal + wobble : 0) - f) * 0.28
        w += max(f, 0) * 0.1
        out.append(.init(t: t, w: w, f: max(f, 0) < 0.05 ? 0 : f, p: 0))
    }
    return out
}

nonisolated func shotTarget(_ t: Double) -> Double {
    if t < 6 { return t / 6 * 2 }
    if t < 14 { return 2 }
    if t < 20 { return 2 + (t - 14) / 6 * 4 }
    if t < 30 { return 6 }
    return max(6 - (t - 30) / 14 * 3.4, 2.6)
}

nonisolated func simulateShot() -> [Sample] {
    var r = Rng(s: 5), w = 0.0, f = 0.0, p = 0.0, wob = 0.0, out: [Sample] = []
    for i in 0..<440 {
        let t = Double(i) / 10
        wob += (r.next() - 0.5) * 0.25 - wob * 0.08
        p += (max(shotTarget(t - 0.4) + wob + (t > 23 && t < 27 ? 1.1 : 0), 0) - p) * 0.3
        let goal = t < 10 ? 0 : p * 0.36 * min((t - 10) / 9, 1)
        f += (goal - f) * 0.15; w += f * 0.1
        out.append(.init(t: t, w: w, f: f, p: p))
    }
    return out
}

nonisolated struct Moment {
    var trace: [Sample]; var i: Int
    var now: Sample { trace[i] }
    var step: Step { threePours.last { $0.start <= now.t } ?? threePours[0] }
    var next: Step? { threePours.first { $0.start > now.t } }
}
nonisolated func clock(_ s: Double) -> String { let v = Int(s.rounded(.down)); return "\(v / 60):" + String(format: "%02d", v % 60) }
