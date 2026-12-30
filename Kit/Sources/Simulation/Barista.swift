import Foundation
import Brewing
import Devices
import Model

/// A pretend person with a pretend kettle, dripper and lever. It watches the same guide the screen shows and
/// reacts a little late, so a whole brew can be made without coffee. Everything it makes is simulated.
public struct Barista: Sendable {
    public struct Habits: Sendable {
        /// Multiplies the flow the recipe asks for.
        public var hand = 1.0
        public var wobble = 0.35
        /// Seconds before reacting.
        public var delay = 0.45
        /// Pours too fast for a moment, then too slowly.
        public var drifts = true
        /// Lifts the dripper without being told, at this second.
        public var liftsAt: Double?
        /// How long the bed takes to drain after the last pour.
        public var drains = 62.0
        public init() {}
    }

    public var habits: Habits
    /// What stands on the scale before any water: dripper, server and coffee.
    public private(set) var vessel: Double
    public private(set) var water = 0.0
    public private(set) var beverage = 0.0
    public private(set) var bar = 0.0
    private var flow = 0.0, wobble = 0.0, lifted = 0.0, seed: UInt64
    private var movedAt = -1.0, seenMoment: BrewRun.Guide.Moment?, pourTime = 0.0, reacting = 0.0, lastPourEnd: Double?, reachedAt: Double?

    public init(habits: Habits = Habits(), vessel: Double = 412.6, seed: UInt64 = 7) { self.habits = habits; self.vessel = vessel; self.seed = seed | 1 }

    private mutating func random() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 100_000) / 100_000 }

    /// Moves the world on by `dt` seconds and returns grams on the scale and bar at the sensor.
    public mutating func live(_ guide: BrewRun.Guide, method: BrewMethod, dt: Double, waitsForStart: Bool = false) -> (grams: Double, bar: Double) {
        // When the start is a touch, nobody pours before it.
        if waitsForStart, guide.moment == .ready { return (vessel + water + beverage + (random() - 0.5) * 0.06, 0) }
        if guide.moment != seenMoment { seenMoment = guide.moment; reacting = 0 } else { reacting += dt }
        wobble += (random() - 0.5) * habits.wobble - wobble * 1.6 * dt
        return method.weighsBeverage ? shot(guide, dt) : pour(guide, dt)
    }

    private mutating func pour(_ g: BrewRun.Guide, _ dt: Double) -> (Double, Double) {
        var wanted = 0.0
        if g.moment == .ready { wanted = reacting > 1.2 ? 5 : 0 }
        if g.moment == .pour, reacting > habits.delay || flow > 0.5, let target = g.target, (g.total ?? 0) + flow * 0.42 < target {
            pourTime += dt
            var hand = habits.hand
            if habits.drifts, let i = g.index, i > 0 { let into = (g.progress ?? 0); if i == 3, into > 0.3, into < 0.62 { hand *= 1.5 }; if i == 5, into > 0.2, into < 0.5 { hand *= 0.6 } }
            wanted = (g.flowTarget?.target ?? 5) * hand + wobble
        }
        // Without a recipe it pours in turns until the weight aimed for.
        if g.moment == .free, water + flow * 0.42 < g.target ?? 240, g.clock.truncatingRemainder(dividingBy: 40) < 14 { wanted = 5 + wobble }
        flow += (wanted - flow) * min(dt * 5.5, 1)
        if wanted == 0, flow < 0.08 { flow = 0 }
        water += max(flow, 0) * dt
        // Nothing drains while the valve is closed.
        if flow > 0.5 || g.isClosed == true { lastPourEnd = g.clock }
        // Hands on the dripper: the scale feels pulls, lifts and landings.
        var pull = 0.0
        // A valve is a small nudge. Pressing happens with the cup off the scale.
        if g.moment == .handsOn, g.action?.movesValve == true { pull = reacting < 1 ? -14 : 0 } else if g.moment == .handsOn, g.action == .press { pull = -(vessel * 0.8) } else if g.moment == .handsOn { pull = -(140 + 60 * sin(g.clock * 7)) * min(reacting * 5, 1); let left = g.left ?? 3.4 - reacting; if left < 0.35 { pull *= max(left, 0) / 0.35 } }
        if let at = habits.liftsAt, g.clock > at, g.clock < at + 2.2 { pull = -190 }
        if g.moment == .drawdown || g.moment == .free && water > (g.target ?? 240) - 4, let end = lastPourEnd, g.clock > end + habits.drains { pull = -(vessel * 0.32 + 40) }
        lifted += (pull - lifted) * min(dt * 16, 1)
        if abs(lifted) < 0.05 { lifted = 0 }
        return (vessel + water + lifted + (random() - 0.5) * 0.08, 0)
    }

    private mutating func shot(_ g: BrewRun.Guide, _ dt: Double) -> (Double, Double) {
        var wanted = 0.0
        if g.moment == .ready { wanted = reacting > 1.2 ? 1.2 : 0 }
        if g.moment == .stage || g.moment == .free { wanted = (g.pressureTarget ?? 6) * habits.hand + wobble * 0.5; if habits.drifts, g.clock > 22, g.clock < 26 { wanted += 1 } }
        if g.hasReached { wanted = 0; reachedAt = reachedAt ?? g.clock }
        bar += (max(wanted, 0) - bar) * min(dt * 3, 1)
        if bar < 0.01 { bar = 0 }
        let out = g.clock < 9 ? 0 : bar * 0.33 * min((g.clock - 9) / 10, 1)
        flow += (out - flow) * min(dt * 2, 1); beverage += flow * dt
        // Without a recipe the cup is taken away once it has stopped dripping.
        let isTaken = reachedAt.map { g.clock > $0 + 8 } ?? false
        return (isTaken ? 0 : vessel + beverage + (random() - 0.5) * 0.06, bar)
    }
}

/// A scale and a sensor that aren't there. They send the same bytes real ones would, so the whole path is used.
public enum Packets {
    public static func scale(grams: Double, flow: Double = 0, seconds: Double, battery: UInt8 = 88) -> Data {
        let g = Int((abs(grams) * 100).rounded()), f = Int((min(abs(flow), 600) * 100).rounded()), ms = Int(max(seconds, 0) * 1000) & 0xFFFFFF
        var p: [UInt8] = [0x03, 0x0B, UInt8(ms >> 16), UInt8(ms >> 8 & 255), UInt8(ms & 255), 1, grams < 0 ? UInt8(ascii: "-") : UInt8(ascii: "+"),
                          UInt8(g >> 16 & 255), UInt8(g >> 8 & 255), UInt8(g & 255), flow < 0 ? UInt8(ascii: "-") : UInt8(ascii: "+"), UInt8(f >> 8 & 255), UInt8(f & 255), battery, 0, 50, 1, 0, 0]
        p.append(p.reduce(0, ^))
        return Data(p)
    }
    public static func pressure(bar: Double, battery: UInt8 = 93) -> Data {
        let v = Int((max(bar, 0) * 100).rounded())
        return Data([0x02, 0x1B, 0, 0, UInt8(v >> 8 & 255), UInt8(v & 255), battery, 0, 0, 0])
    }
}

/// Runs a whole brew at once, as fast as the computer can.
public enum Rehearsal {
    public struct Result: Sendable {
        public var run: BrewRun
        public var cues: [(clock: Double, cue: Cue)]
        public var guides: [BrewRun.Guide]
        public var lines: [BrewLine]
    }

    /// `disturb` may drop readings (return nil) or press buttons on the run.
    public static func perform(_ recipe: Recipe?, method: BrewMethod? = nil, habits: Barista.Habits = .init(), scale: Bool = true, sensor: Bool? = nil, limit: Double = 400, seed: UInt64 = 7, auto: Automatic = .all, aim: Double? = nil, waitsForStart: Bool = false,
                               disturb: (inout BrewRun, Double, Double) -> Double? = { _, _, g in g }) -> Result {
        let how = method ?? recipe?.method ?? .pourOver
        var run = BrewRun(recipe: recipe, method: how, usesScale: scale, usesPressure: sensor ?? how.weighsBeverage, auto: auto, aim: aim)
        var barista = Barista(habits: habits, vessel: how.weighsBeverage ? 186.4 : 412.6, seed: seed)
        var cues: [(Double, Cue)] = [], guides: [BrewRun.Guide] = [], lines: [BrewLine] = []
        var scaleAdapter = BookooScaleAdapter(isUltra: true), pressureAdapter = BookooPressureAdapter()
        // Starting far from zero, as a phone that has been on for days would.
        let base = 500_000.0, dt = 0.1
        for i in 0..<Int(limit / dt) {
            let t = base + Double(i) * dt
            let world = barista.live(run.guide, method: how, dt: dt, waitsForStart: waitsForStart)
            if i == 10 { run.getReady(at: t); if !scale { run.start(at: t) } }
            if scale, let grams = disturb(&run, t, world.grams) {
                for r in scaleAdapter.receive(Packets.scale(grams: grams, seconds: Double(i) * dt), at: t) { if case .weight(let g, let f, let d) = r { run.weight(g, flow: f, deviceTime: d, at: t) } }
            }
            if sensor ?? how.weighsBeverage {
                for r in pressureAdapter.receive(Packets.pressure(bar: world.bar), at: t + 0.03) { if case .pressure(let bar) = r { run.pressure(bar, at: t + 0.03) } }
            }
            run.tick(at: t + 0.05)
            guides.append(run.guide)
            cues += run.takeCues().map { (run.clock, $0) }; lines += run.takeLines()
            if run.phase == .finished { break }
        }
        return Result(run: run, cues: cues, guides: guides, lines: lines)
    }
}
