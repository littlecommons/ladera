import Foundation
import Testing
@testable import Brewing
import Model
import Simulation

/// What ends a stage. Every reading here is made up.
struct EndingTests {
    static func stage(_ name: String, _ bar: Double, usual: Double? = nil, _ until: Ending...) -> Step {
        var s = Step(.stage, name: name, duration: usual); s.pressure = .constant(bar); s.end(when: until); if until.first?.when != .time { s.duration = usual }; return s
    }
    static func recipe(_ yield: Double? = 40, time: Span? = Span(25, 40), _ steps: Step...) -> Recipe { var r = Recipe(name: "test", method: .lever, dose: 18); r.yield = yield; r.time = time; r.steps = steps; return r }
    static let last = stage("ease off", 5, Ending(.weight, 40))
    /// Four stages, every one with more than one way on.
    static let soft = recipe(40,
        stage("fill", 2, usual: 5, Ending(.pressureOver, 1.5), Ending(.time, 10)), stage("soak", 2, usual: 8, Ending(.firstDrip), Ending(.time, 15)),
        stage("press", 8, usual: 6, Ending(.pressureOver, 7.5), Ending(.weight, 12), Ending(.time, 10)), last)

    /// Pressure begins at the start, so times are those of the brew.
    static func pull(_ r: Recipe, for seconds: Double = 60, rate: Double = 10, scale: Bool = true, sensor: Bool = true, auto: Automatic = .none, touch: (inout BrewRun, Double) -> Void = { _, _ in },
                     bar: (Double) -> Double?, cup: (Double) -> Double? = { _ in 0 }) -> (run: BrewRun, cues: [(t: Double, cue: Cue)], guides: [BrewRun.Guide]) {
        var run = BrewRun(recipe: r, usesScale: scale, usesPressure: sensor, auto: auto), cues: [(t: Double, cue: Cue)] = [], guides: [BrewRun.Guide] = []
        run.getReady(at: 0); if scale { for i in 0..<10 { run.weight(0, at: Double(i) * 0.1) } }
        run.start(at: 1); let every = max(Int((10 / rate).rounded()), 1)
        for i in 1...Int(seconds * 10) {
            let t = Double(i) / 10
            if scale, let g = cup(t) { run.weight(g, at: 1 + t) }
            if sensor, i % every == 0, let b = bar(t) { run.pressure(b, at: 1.02 + t) }
            run.tick(at: 1.05 + t); touch(&run, 1.05 + t)
            cues += run.takeCues().map { (t, $0) }; guides.append(run.guide)
            if run.phase == .finished { break }
        }
        return (run, cues, guides)
    }
    static func began(_ run: BrewRun) -> [Double] { run.events.filter { $0.kind == .step }.map(\.at) }

    @Test func `a pressure that never comes goes on by its time, and the brew says why`() throws {
        let r = Self.recipe(40, Self.stage("press", 4.2, Ending(.pressureOver, 4.2), Ending(.time, 12)), Self.last)
        let shot = Self.pull(r, bar: { min($0, 3.5) }, cup: { max($0 - 6, 0) })
        let at = Self.began(shot.run); #expect(at.count == 2 && abs(at[1] - at[0] - 12) < 0.2, "\(at)")
        #expect(shot.run.events.last { $0.kind == .step }?.ended == Ending(.time, 12))
        #expect(shot.guides.contains { $0.missed == Ending(.pressureOver, 4.2) } && shot.guides.last?.missed == nil)
        var b = Brew(); b.recipe = r; b = shot.run.result(into: b)
        #expect(Analysis(brew: b, recording: shot.run.recording).stages.first?.why == "went on after 12 s. 4.2 bar didn't come, the most was 3.5")
        // And it is in the file.
        #expect(try JSON.decoder().decode(Brew.self, from: JSON.encoder().encode(b)).events == b.events)
    }

    @Test func `a short peak is nothing, and a pressure that holds counts once`() {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.pressureOver, 4.2), Ending(.time, 30)), Self.last)
        #expect(Self.began(Self.pull(r, for: 20, bar: { $0 > 5 && $0 < 5.25 ? 5 : 3 }).run).count == 1)
        // It gets there at 5 s, and trembles.
        let at = Self.began(Self.pull(r, for: 20, bar: { t in t < 5 ? 3 : 4.25 + 0.12 * sin(t * 40) }).run)
        #expect(at.count == 2 && (5.3...6.5).contains(at[1]), "\(at)")
    }

    @Test func `falling under a pressure counts only after it was above`() throws {
        let r = Self.recipe(40, Self.stage("let it fall", 6, Ending(.pressureUnder, 5), Ending(.time, 40)), Self.last)
        let at = Self.began(Self.pull(r, for: 39, bar: { t in t < 12 ? min(0.3 + t * 0.7, 8) : 8 - (t - 12) * 0.5 }).run)
        #expect(at.count == 2 && (18...19).contains(at[1]), "\(at)")
        // One that never gets above it goes by the time.
        #expect(Self.began(Self.pull(r, for: 39, bar: { _ in 3 }).run).count == 1)
    }

    @Test(arguments: [2.0, 5.2, 5.9]) func `a sensor that goes silent leaves the time, before, during and after it got there`(_ gone: Double) {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.pressureOver, 4), Ending(.time, 14)), Self.last)
        let at = Self.began(Self.pull(r, for: 20, bar: { t in t > gone ? nil : t < 5 ? 3 : 4.5 }).run)
        #expect(at.count == 2 && abs(at[1] - (gone > 5.5 ? 5.5 : 14.1)) < 0.5, "\(at)")
    }

    @Test func `a pressure has to hold again after a gap`() {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.pressureOver, 4), Ending(.time, 30)), Self.last)
        let at = Self.began(Self.pull(r, for: 20, bar: { t in t < 5 ? 3 : t < 5.25 ? 4.5 : t < 9 ? nil : 4.5 }).run)
        #expect(at.count == 2 && (9.35...9.8).contains(at[1]), "\(at)")
    }

    @Test func `a scale that comes back finds the coffee that is there`() {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.weight, 12), Ending(.time, 40)), Self.last)
        let at = Self.began(Self.pull(r, for: 30, bar: { _ in 4 }, cup: { t in t > 5 && t < 16 ? nil : t }).run)
        #expect(at.count == 2 && (16...18.5).contains(at[1]), "\(at)")
    }

    @Test func `two readings a second are enough, only later`() {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.pressureOver, 4), Ending(.time, 30)), Self.last)
        let at = Self.began(Self.pull(r, for: 20, rate: 2, bar: { $0 < 5 ? 3 : 4.5 }).run)
        #expect(at.count == 2 && (5.9...6.6).contains(at[1]), "\(at)")
    }

    @Test func `a bumped cup isn't the weight a stage waits for`() {
        let r = Self.recipe(40, Self.stage("press", 4, Ending(.weight, 12), Ending(.time, 40)), Self.last)
        // At 8 s the cup is touched, at 10 g.
        let at = Self.began(Self.pull(r, for: 30, bar: { _ in 4 }, cup: { t in t > 8 && t < 8.6 ? t + 30 : t }).run)
        #expect(at.count == 2 && (11.5...13).contains(at[1]), "\(at)")
        let lifted = Self.began(Self.pull(r, for: 30, bar: { _ in 4 }, cup: { t in t > 8 && t < 10 ? -90 : t }).run)
        #expect(lifted.count == 2 && lifted[1] > 11.5, "\(lifted)")
    }

    @Test func `a very fast shot goes through, and nobody hears of a stage that is over already`() {
        // 12 g are there while it still fills.
        let r = Self.soft, shot = Self.pull(r, for: 30, bar: { min($0 * 0.4, 1.4) }, cup: { t in max(t - 2, 0) * 2.2 })
        #expect(shot.run.events.compactMap { $0.kind == .step ? $0.step : nil } == [0, 1, 2, 3])
        // The soak was over when it began, and so was the press.
        #expect(shot.cues.compactMap { if case .stage(let n) = $0.cue { n } else { nil } } == ["fill", "ease off"], "\(shot.cues)")
        #expect(shot.cues.contains { $0.cue == .yieldReached })
    }

    @Test func `a choked shot reaches its last stage and is said to take longer`() {
        let shot = Self.pull(Self.soft, for: 90, bar: { min(1 + $0, 9) })
        #expect(shot.guides.last?.index == 3 && shot.guides.last?.isLong == true && shot.guides.last?.left == nil && shot.run.phase == .running)
        #expect(shot.cues.filter { $0.cue == .longer }.map(\.t).allSatisfy { (40...41).contains($0) } && shot.cues.filter { $0.cue == .longer }.count == 1)
        #expect(!shot.cues.contains { $0.cue == .yieldReached || $0.cue == .seemsOver })
    }

    @Test func `the time ends the last stage only where nothing names a weight`() {
        func shot(_ yield: Double?) -> BrewRun.Guide.Moment? { Self.pull(Self.recipe(yield, time: nil, Self.stage("pull", 6, Ending(.time, 20))), for: 30, bar: { _ in 6 }, cup: { $0 * 0.5 }).guides.last?.moment }
        #expect(shot(nil) == .stop && shot(36) == .stage)
        // Without a scale the time is all there is.
        #expect(Self.pull(Self.recipe(36, time: nil, Self.stage("pull", 6, Ending(.time, 20))), for: 30, scale: false, bar: { _ in 6 }).guides.last?.moment == .stop)
    }

    @Test func `the time left is the time it really ends at`() throws {
        var s = Self.stage("press", 6, Ending(.pressureOver, 9), Ending(.time, 12)); s.duration = 8
        let shot = Self.pull(Self.recipe(40, s, Self.last), for: 20, bar: { _ in 6 })
        let at = try #require(shot.guides.first { $0.index == 0 && $0.clock > 9 && $0.clock < 9.5 }); #expect(abs(at.left! - (12 - at.clock + Self.began(shot.run)[0])) < 0.15)
        #expect(shot.cues.compactMap { if case .soon(let n) = $0.cue { n } else { nil } } == [3, 2, 1])
    }

    @Test func `it is said once a moment before`() throws {
        let r = Self.recipe(40, Self.stage("press", 8, Ending(.pressureOver, 7.5), Ending(.time, 30)), Self.last)
        let shot = Self.pull(r, for: 14, bar: { 1 + $0 * 0.7 }), said = shot.cues.filter { $0.cue == .almost }.map(\.t), at = Self.began(shot.run)
        #expect(said.count == 1 && (0.8...2.4).contains(at[1] - said[0]), "\(said) \(at)")
    }

    @Test func `going back stays there, also for a pressure that is there already`() {
        let r = Self.recipe(40, Self.stage("fill", 2, Ending(.pressureOver, 1.5), Ending(.time, 10)), Self.stage("press", 8, Ending(.pressureOver, 7.5), Ending(.time, 25)), Self.last)
        var went = false
        let shot = Self.pull(r, for: 18, rate: 2, touch: { run, t in if !went, run.guide.index == 1, t > 6 { went = true; run.back(at: t) } }, bar: { min(1 + $0, 5) })
        #expect(went && shot.guides.last?.index == 0 && shot.guides.last?.isDue == true)
    }

    @Test func `nobody is corrected right after a change`() {
        let r = Self.recipe(40, Self.stage("soak", 2, Ending(.time, 6)), Self.stage("press", 9, Ending(.weight, 20), Ending(.time, 20)), Self.last)
        let shot = Self.pull(r, for: 12, bar: { _ in 2 }), at = Self.began(shot.run)[1]
        #expect(shot.guides.allSatisfy { $0.index != 1 || $0.clock - at > 1.45 || $0.pressurePace != .slow } && shot.cues.contains { $0.cue == .tooSlow && $0.t > at + 1.5 })
    }

    @Test(arguments: 1...60) func `whatever the devices do, the last stage comes within the sum of the times`(_ n: Int) {
        var seed = UInt64(n) &* 0x9E37_79B9_7F4A_7C15 | 1
        func random() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 100_000) / 100_000 }
        func ending() -> Ending { let w = Ending.When.allCases[Int(random() * 4.99)]; return Ending(w, w == .time ? 3 + random() * 12 : w == .weight ? 5 + random() * 30 : 1 + random() * 8) }
        var steps: [Step] = []
        for i in 0..<(2 + Int(random() * 3)) { var s = Step(.stage, name: "\(i)"); s.pressure = .constant(1 + random() * 8); s.end(when: (0..<(1 + Int(random() * 2.99))).map { _ in ending() }); steps.append(s) }
        var r = Self.recipe(40); r.steps = steps + [Self.last]
        let most = steps.compactMap(\.limit).reduce(0, +), lost = random(), force = random() * 9, runs = random() * 2
        #expect(steps.allSatisfy { $0.limit != nil })
        let shot = Self.pull(r, for: most + 25, scale: random() > 0.3, sensor: random() > 0.2, bar: { _ in random() < lost ? nil : max(force + random() - 0.5, 0) }, cup: { t in random() < lost * 0.7 ? nil : t * runs })
        // Without any pressure the first stage begins twenty seconds in.
        #expect(Self.began(shot.run).count == steps.count + 1 || shot.guides.last?.moment == .stop, "\(steps.map(\.endings.words)) \(Self.began(shot.run)) \(most)")
        #expect(Self.began(shot.run).last! <= most + 21)
    }
}
