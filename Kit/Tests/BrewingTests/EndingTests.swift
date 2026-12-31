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

    @Test(arguments: [2.0, 3, 4, 5]) func `a slow rise past the value is no fall`(_ v: Double) {
        // Up by 0.3 bar a second with a tremble, to 6 bar at 20 s, and down again from 25 s.
        let r = Self.recipe(40, Self.stage("let it fall", 6, Ending(.pressureUnder, v), Ending(.time, 60)), Self.last)
        let at = Self.began(Self.pull(r, for: 45, bar: { t in (t < 20 ? t * 0.3 : t < 25 ? 6 : max(6 - (t - 25) * 0.4, 0)) + 0.06 * sin(t * 31) }).run)
        #expect(at.count == 2 && at[1] > 25 + (6 - v) / 0.4 - 0.3 && at[1] < 25 + (6 - v) / 0.4 + 1.5, "\(at)")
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

    // MARK: - Flow in the cup

    /// Drops at 5 s, then the flow climbs by 0.25 g/s each second.
    static func climbing(_ t: Double) -> Double { t < 5 ? 0 : 0.125 * (t - 5) * (t - 5) + 0.5 }

    @Test func `flow ends a stage once it stays there`() {
        let r = Self.recipe(60, Self.stage("hold", 8, Ending(.flowOver, 2.2), Ending(.weight, 50), Ending(.time, 40)), Self.stage("ease off", 5, Ending(.weight, 60)))
        let shot = Self.pull(r, for: 30, bar: { _ in 8 }, cup: Self.climbing), at = Self.began(shot.run)
        // 2.2 g/s are there at 13.8 s, seen half a second late and held for one.
        #expect(at.count == 2 && (14.3...16.5).contains(at[1]), "\(at)")
        #expect(shot.run.events.last { $0.kind == .step }?.ended?.when == .flowOver)
    }

    @Test func `the gush of the first drops is no flow`() {
        let r = Self.recipe(60, Self.stage("hold", 8, Ending(.flowOver, 2), Ending(.time, 25)), Self.last)
        // Three grams fall at once at 6 s, then it only drips.
        let at = Self.began(Self.pull(r, for: 24, bar: { _ in 8 }, cup: { t in t < 6 ? 0 : t < 6.8 ? (t - 6) * 4 : 3.2 + (t - 6.8) * 0.6 }).run)
        #expect(at.count == 1, "\(at)")
    }

    @Test func `flow under a value counts only after it was above, and not while the cup is away`() {
        let r = Self.recipe(60, Self.stage("run out", 8, Ending(.flowUnder, 1), Ending(.time, 60)), Self.last)
        func cup(_ t: Double) -> Double { t < 5 ? 0 : t < 15 ? (t - 5) * 2 : 20 + (t - 15) * 0.5 }
        let at = Self.began(Self.pull(r, for: 40, bar: { _ in 8 }, cup: cup).run); #expect(at.count == 2 && (15.5...18).contains(at[1]), "\(at)")
        #expect(Self.began(Self.pull(r, for: 40, bar: { _ in 8 }, cup: { max($0 - 5, 0) * 0.6 }).run).count == 1)
        let lifted = Self.began(Self.pull(r, for: 14, bar: { _ in 8 }, cup: { t in t > 9 && t < 12 ? -90 : cup(t) }).run); #expect(lifted.count == 1, "\(lifted)")
    }

    // MARK: - Pour-over

    static func pours(_ first: Step, _ second: Step) -> Recipe {
        var r = Recipe(name: "watch the bed", method: .pourOver, dose: 15); r.water = 150; r.time = Span(120, 160)
        func pour(_ to: Double, _ s: Double) -> Step { var p = Step(.pour, duration: s, target: to); p.flow = FlowTarget(4.5); return p }
        r.steps = [pour(45, 10), first, pour(100, 12), second, pour(150, 11), Step(.drawdown)]; return r
    }
    static func wait(_ usual: Double? = nil, _ until: Ending...) -> Step { var s = Step(.wait, duration: usual); s.end(when: until); return s }
    /// Pours at these seconds, five grams a second, to these totals.
    static func water(_ pours: [(at: Double, to: Double)]) -> (Double) -> Double {
        { t in pours.reduce(into: 0.0) { sum, p in if t > p.at { sum = max(sum, min(sum + (t - p.at) * 5, p.to)) } } }
    }
    static func brew(_ r: Recipe, for seconds: Double, scale: Bool = true, water: (Double) -> Double) -> BrewRun {
        var run = BrewRun(recipe: r, usesScale: scale, usesPressure: false, auto: .none); run.getReady(at: 0)
        if scale { for i in 0..<10 { run.weight(0, at: Double(i) * 0.1) } }
        run.start(at: 1)
        for i in 1...Int(seconds * 10) { let t = Double(i) / 10; if scale { run.weight(water(t), at: 1 + t) }; run.tick(at: 1.05 + t) }
        return run
    }

    @Test func `a wait with a list counts from the end of the pour, an older one by the clock`() throws {
        // The first pour takes ten seconds longer than planned.
        let slow = Self.water([(10.5, 45)])
        let late = Self.began(Self.brew(Self.pours(Self.wait(nil, Ending(.time, 30)), Self.wait(nil, Ending(.time, 30))), for: 60, water: slow))
        #expect(late.count == 3 && abs(late[2] - late[1] - 30) < 0.3, "\(late)")
        let old = Self.began(Self.brew(Self.pours(Step(.wait, duration: 30), Step(.wait, duration: 30)), for: 60, water: slow))
        #expect(old.count == 3 && old[2] - old[1] < 25, "\(old)")
    }

    @Test func `pouring again ends the wait, or its time does`() throws {
        let r = Self.pours(Self.wait(30, Ending(.pour), Ending(.time, 40)), Self.wait(25, Ending(.pour), Ending(.time, 32)))
        #expect(r.problems().isEmpty && r.plan().map(\.start)[2] == 40)
        let run = Self.brew(r, for: 46, water: Self.water([(0, 45), (29, 100)])), at = Self.began(run)
        #expect(at.count >= 3 && (29.3...31.5).contains(at[2]) && run.events.filter { $0.kind == .step }[2].ended == Ending(.pour), "\(at)")
        // Nobody pours: the time says so. Also without a scale.
        let idle = Self.began(Self.brew(r, for: 60, water: Self.water([(0, 45)]))), blind = Self.began(Self.brew(r, for: 60, scale: false, water: { _ in 0 }))
        #expect(idle.count == 3 && blind.count == 3 && abs(idle[2] - 50) < 1.5 && abs(blind[2] - 50) < 0.5, "\(idle) \(blind)")
    }

    @Test func `the time left and the pour after it move along with a late wait`() throws {
        var run = BrewRun(recipe: Self.pours(Self.wait(nil, Ending(.time, 30)), Self.wait(nil, Ending(.time, 30))), usesScale: true, usesPressure: false, auto: .none)
        run.getReady(at: 0); for i in 0..<10 { run.weight(0, at: Double(i) * 0.1) }; run.start(at: 1)
        let water = Self.water([(10.5, 45)]); for i in 1...300 { let t = Double(i) / 10; run.weight(water(t), at: 1 + t) }
        let g = run.guide, began = Self.began(run)[1]
        let next = try #require(g.next), left = try #require(g.left)
        #expect(g.moment == .wait && abs(left - (began + 30 - g.clock)) < 0.1 && abs(next.start - (began + 30)) < 0.2)
    }
}
