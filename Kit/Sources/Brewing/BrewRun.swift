import Foundation
import Model

/// Sounds, taps and spoken words are made from these.
public enum Cue: Equatable, Sendable {
    case ready
    case pour(to: Double?)
    /// Say it a moment early, so the hand can stop in time.
    case stopPouring
    case soon(Int)
    case handsOn(Step.Action, Step.Strength?)
    case handsOff
    case wait
    case drawdown
    case stage(String?)
    case tooFast, tooSlow
    case yieldReached
    case lifted, returned
    case scaleLost, scaleBack, pressureLost, pressureBack
    /// What this stage waits for is about to come.
    case almost
    /// The shot takes longer than the recipe says. Nothing ends because of it.
    case longer
    /// The app leaves these to the person: water before the start, a step only they can say is done, a brew that looks over.
    case arriving, due(Step.Kind), seemsOver
    case finished
}

/// What the app does by itself. Whatever is off, it says when it is time and waits for a touch.
/// Going from step to step isn't among them: every step goes on by itself, and a touch is only ever quicker.
public struct Automatic: Codable, Hashable, Sendable {
    /// At the first water or pressure.
    public var starts: Bool
    /// When the brewer or the cup is taken away, or a shot has run out.
    public var ends: Bool
    public init(starts: Bool = false, ends: Bool = false) { self.starts = starts; self.ends = ends }
    public static let all = Automatic(starts: true, ends: true), none = Automatic()
}

/// Follows a recipe, or nothing at all, from readings and a clock. It has no screen, no Bluetooth and no timers of
/// its own, so a whole brew can be run in a test. Times passed in are seconds on one steady clock.
public struct BrewRun: Sendable {
    public enum Phase: Equatable, Sendable { case preparing, ready, running, finished }

    /// Everything a brew screen needs, at one moment.
    public struct Guide: Equatable, Sendable {
        public enum Moment: Equatable, Sendable { case ready, pour, wait, handsOn, drawdown, stage, free, stop, finished }
        public enum Pace: Equatable, Sendable { case right, fast, slow }
        public var moment = Moment.ready
        public var index: Int?
        public var step: Step?
        /// Seconds since the brew began.
        public var clock = 0.0
        /// Seconds until this step is planned to end.
        public var left: Double?
        /// How far through the step the clock is, 0 to 1.
        public var progress: Double?
        /// Water poured or beverage out, never both. Nil without a scale.
        public var total: Double?
        public var from = 0.0
        public var target: Double?
        /// Where the total would be if the recipe were followed exactly.
        public var planned: Double?
        public var flow: Double?
        public var flowTarget: FlowTarget?
        /// Celsius: what this pour or the next one wants, when that isn't the same for the whole recipe.
        public var heat: Double?
        /// What the pour after that wants, when it is another temperature. Said early, because water cools slowly.
        public var heatAfter: Double?
        /// Whether the brewer holds the water back. Nil in a recipe without a valve.
        public var isClosed: Bool?
        /// How the brewer lets go of its water, for the words.
        public var drain: Brewer.Drain?
        public var pace: Pace?
        public var pressure: Double?
        public var pressureTarget: Double?
        public var pressureTolerance = 0.5
        public var pressurePace: Pace?
        public var action: Step.Action?
        public var strength: Step.Strength?
        public var next: PlannedStep?
        /// When the recipe expects the whole brew to be over.
        public var window: Span?
        public var weight = WeightTracker.State.waiting
        public var scaleIsFresh = false
        public var pressureIsFresh = false
        /// The dripper is off the scale and should come back.
        public var isOff = false
        /// Water or pressure came before the start was touched. Nothing of it is lost.
        public var isArriving = false
        /// Nothing the app can see says when this step is done, so it waits for a touch.
        public var isDue = false
        /// The sensor is there and the first stage begins with its first pressure.
        public var awaitsPressure = false
        public var canGoBack = false
        /// When the brew looked over, while the app waits for a touch to end it.
        public var ended: Double?
        /// Everything a device or the clock can end this stage by right now, the main one first.
        public var endings: [Ending] = []
        /// What the stage before waited for in vain, for a moment after it went on by its time.
        public var missed: Ending?
        /// The last stage takes longer than the recipe says.
        public var isLong = false
        /// The weight aimed for without a recipe is there.
        public var hasReached = false
        /// Grams still to come in this step, never less than none.
        public var remaining: Double? { target.flatMap { t in total.map { max(t - $0, 0) } } }
        public init() {}
    }

    public let recipe: Recipe?
    public let method: BrewMethod
    public let auto: Automatic
    /// Grams to aim for without a recipe. Reaching them is said and changes nothing else.
    public let aim: Double?
    public let plan: [PlannedStep]
    public private(set) var phase = Phase.preparing
    public private(set) var recording = Recording()
    public private(set) var events: [BrewEvent] = []
    public private(set) var tracker: WeightTracker
    public private(set) var usesScale: Bool
    public private(set) var usesPressure: Bool
    public private(set) var duration = 0.0

    /// What counts as nothing on the screen before the start: what the scale calls so, until the person says otherwise.
    /// The brew itself finds its own empty weight.
    private var idleZero = 0.0, lastGrams: Double?
    /// Ice is going into the server. It lands on the scale like water, and nothing may start from it.
    public var takesIce = false
    public var drain: Brewer.Drain?
    private var zeroTime = 0.0
    private var now = 0.0
    private var index = 0
    private var stepBegan = 0.0
    private var pressure: (bar: Double, t: Double)?, lastBar: (bar: Double, t: Double)?
    /// Since when the pressure has been somewhere it can't have got to.
    private var doubted: Double?
    private var pourBegan: Double?
    private var quietSince: Double?
    private var stopSaid = false
    private var soonSaid = 0
    private var paceSince: (pace: Guide.Pace, t: Double)?
    private var saidPace: Guide.Pace?
    private var ownHandsOn: (action: Step.Action, began: Double, until: Double?)?
    private var liftedSaid = false
    private var scaleAway = false, pressureAway = false
    private var sawDrip = false
    private var stopping: Double?
    private var stepWeight = 0.0
    private var arrival: (t: Double, offset: Double?)?, arrivalGone: Double?
    private var isDue = false, aimSaid = false
    /// Somebody came back to this step, and what ends it is there already. It stays until they go on.
    private var isRevisited = false, isKept = false
    /// The last seconds of believed pressure, and of flow into the cup once it has settled after the first drops.
    private var bars = Held(seconds: 0.4), flows = Held(seconds: 1), dripAt: Double?
    private var almostSaid = false, isLong = false, missed: (what: Ending, t: Double)?
    /// Where the cue of the stage that just began is, so it can be taken back when it is over in the same moment.
    private var entryCue: Int?
    /// A sensor was chosen, but nothing has been pressed yet. Until then the first stage hasn't begun.
    private let expectsPressure: Bool
    private var awaitsPressure = false
    private var ending: (t: Double, total: Double?)?, wentOnAt: Double?, endTotal: Double?
    private var exclusionsSent = 0, offsetsSent = 0
    private var cues: [Cue] = []
    private var lines: [BrewLine] = []
    private var before: [(weight: Recording.Weight?, pressure: Recording.Pressure?)] = []

    /// Older than this and a reading is no longer shown as live.
    public static let stale = 1.5

    public init(recipe: Recipe?, method: BrewMethod? = nil, usesScale: Bool, usesPressure: Bool, auto: Automatic = .all, aim: Double? = nil) {
        self.auto = auto; self.aim = recipe == nil ? aim.flatMap { $0 > 0 ? $0 : nil } : nil
        self.recipe = recipe; self.method = method ?? recipe?.method ?? .pourOver
        var plan = recipe?.plan() ?? []
        // A pour-over always ends by draining, even when a recipe forgets to say so.
        if let last = plan.last, !self.method.weighsBeverage, last.step.kind != .drawdown, last.step.action != .press {
            let end = max(recipe?.time?.middle ?? last.end, last.end)
            plan.append(PlannedStep(step: Step(.drawdown), start: last.end, end: end, from: last.to, to: last.to))
        }
        expectsPressure = usesPressure && self.method.weighsBeverage
        self.plan = plan; self.usesScale = usesScale; self.usesPressure = usesPressure; tracker = WeightTracker(shot: self.method.weighsBeverage)
    }

    public mutating func takeCues() -> [Cue] { defer { cues = []; entryCue = nil }; return cues }
    public mutating func takeLines() -> [BrewLine] { defer { lines = [] }; return lines }

    // MARK: - Hands

    /// The dripper and coffee are in place. From here the brew starts by itself at the first water or pressure.
    public mutating func getReady(at t: Double) {
        guard phase == .preparing || phase == .ready else { return }
        now = t; phase = .ready; tracker.zero(at: t); idleZero = 0; arrival = nil; cues.append(.ready)
    }

    /// Takes what is on the scale now as nothing. It never starts a brew.
    public mutating func tare(at t: Double) {
        guard phase == .ready, let last = lastGrams else { return }
        now = max(now, t); idleZero = last; tracker.zero(at: t); arrival = nil
        // What came before can't look like the first water any more.
        before.removeAll { ($0.weight?.t ?? t) < t }
    }

    public mutating func start(at t: Double) {
        guard phase == .preparing || phase == .ready else { return }
        // Water that came before the touch belongs to the brew, so it counts from there.
        if let a = arrival { now = max(now, t); begin(at: a.t, offset: a.offset) } else { begin(at: t, offset: nil) }
    }

    /// Pressing is the last thing that happens, and the scale can't see it.
    private var isPressingLast: Bool { index == plan.count - 1 && current?.step.action == .press }

    /// Skips to the next step.
    public mutating func next(at t: Double) {
        guard phase == .running else { return }
        advance(to: t)
        if ownHandsOn != nil { return endHandsOn(at: t) }
        if isPressingLast { return finish(at: t) }
        guard index < plan.count else { return }
        beginFirstStage(at: 0)
        if !isDue, !isNearlyDone { log(.skipped, step: index) }
        goOn()
    }

    /// Returns to the step before, which starts over. What was poured stays poured.
    public mutating func back(at t: Double) {
        guard canGoBack else { return }
        advance(to: t)
        if ownHandsOn != nil { endHandsOn(at: t) }
        if current?.step.kind == .handsOn, !isDue { tracker.endHandsOn(at: clock); cues.append(.handsOff) }
        index = min(index, plan.count) - 1; enter(); isRevisited = true
        // What ends it is there already, so it would be gone again at once.
        isKept = endings.contains { $0.when != .time && isMet($0, isSure: scaleIsFresh && tracker.isMeasuring && !tracker.isSudden) }
    }
    private var canGoBack: Bool { phase == .running && stopping == nil && index > 0 && !plan.isEmpty }
    /// Close enough to the end of the step that going on isn't leaving anything out.
    private var isNearlyDone: Bool {
        guard let current else { return true }
        switch current.step.kind {
        case .pour: return current.step.target.map { (tracker.total ?? 0) >= current.from + 0.8 * ($0 - current.from) } ?? true
        case .wait: return stepEnd - clock < 3
        case .handsOn: return elapsed >= 0.7 * (current.step.duration ?? 5)
        case .drawdown: return true
        case .stage: return endings.contains { $0.when != .time } || endings.first?.value.map { elapsed >= 0.8 * $0 } ?? true
        }
    }

    /// Hands on the dripper outside the recipe. Without a length it ends when the weight is back and calm, or by hand.
    public mutating func beginHandsOn(_ action: Step.Action = .swirl, seconds: Double? = nil, at t: Double) {
        guard phase == .running, ownHandsOn == nil else { return }
        advance(to: t)
        ownHandsOn = (action, clock, seconds.map { clock + $0 })
        tracker.beginHandsOn(at: clock); log(.handsOnStart, text: action.rawValue); cues.append(.handsOn(action, nil))
    }

    public mutating func endHandsOn(at t: Double) {
        guard phase == .running, ownHandsOn != nil else { return }
        now = max(now, t); ownHandsOn = nil
        // A step of the recipe that is hands-on goes on being so.
        if current?.step.kind != .handsOn { tracker.endHandsOn(at: clock) }
        log(.handsOnEnd); cues.append(.handsOff)
    }

    public mutating func note(_ kind: BrewEvent.Kind = .note, _ text: String? = nil, at t: Double) {
        guard phase == .running else { return }
        now = max(now, t); log(kind, text: text)
    }

    public mutating func finish(at t: Double) {
        guard phase == .running else { return }
        now = max(now, t)
        // Forgotten for a while, or pressed just after the dripper was lifted: it was over before that.
        if let e = ending { end(at: e.t, total: e.total) }
        else if !auto.ends, isEnding, ownHandsOn == nil, case .disturbed(lifted: true) = tracker.state { end(at: tracker.since) }
        else { end(at: clock) }
    }

    /// It looked over but isn't.
    public mutating func stillGoing(at t: Double) {
        guard phase == .running, ending != nil else { return }
        now = max(now, t); ending = nil; wentOnAt = clock
    }

    /// The brew ended by itself but wasn't over.
    public mutating func keepGoing() {
        guard phase == .finished else { return }
        phase = .running; stopping = nil; ending = nil; endTotal = nil; wentOnAt = clock
        events.removeAll { $0.kind == .finished }
        log(.note, text: tr("went on after stopping by itself"))
    }

    // MARK: - Readings

    public mutating func weight(_ grams: Double, flow: Double? = nil, deviceTime: Double? = nil, at t: Double) {
        guard phase != .finished else { return }
        now = max(now, t)
        guard tracker.receive(grams, deviceTime: deviceTime, at: phase == .running ? clock(of: t) : t) else { return }
        usesScale = true
        if phase == .preparing || phase == .ready { lastGrams = grams }
        let reading = Recording.Weight(t: phase == .running ? clock(of: t) : t, grams: grams, flow: flow, deviceTime: deviceTime)
        if phase == .running {
            if scaleAway { scaleAway = false; log(.scaleBack); cues.append(.scaleBack) }
            recording.weight.append(reading); lines.append(.weight(reading))
        } else { keepBefore((reading, nil), at: t); lookForStart(at: t) }
        tick(at: t)
    }

    public mutating func pressure(_ bar: Double, at t: Double) {
        guard phase != .finished, bar.isFinite else { return }
        now = max(now, t); usesPressure = true
        if let old = lastBar, t <= old.t { return }
        lastBar = (bar, t)
        let isBelieved = believe(bar, at: t)
        if isBelieved { pressure = (bar, t); bars.add(bar, at: t) }
        let reading = Recording.Pressure(t: phase == .running ? clock(of: t) : t, bar: bar)
        if phase == .running {
            if pressureAway { pressureAway = false; log(.pressureBack); cues.append(.pressureBack) }
            recording.pressure.append(reading); lines.append(.pressure(reading))
        } else {
            keepBefore((nil, reading), at: t)
            if phase == .ready, method.weighsBeverage, isBelieved, bar >= 0.4 { if auto.starts { begin(at: max(t - 0.2, 0), offset: nil) } else { arrive(at: max(t - 0.2, 0), offset: nil) } }
            if arrival != nil, method.weighsBeverage { watchArrival(isThere: bar >= 0.3, at: t) }
        }
        tick(at: t)
    }

    /// Pressure can rise fast, but a broken packet is gone again at once. A jump is believed when it has lasted.
    private mutating func believe(_ bar: Double, at t: Double) -> Bool {
        guard Recording.isPossible(bar) else { return false }
        guard abs(bar - (pressure.flatMap { t - $0.t < Self.stale ? $0.bar : nil } ?? (phase == .running ? bar : 0))) > Touch.Limits.pressure.least else { doubted = nil; return true }
        guard let old = doubted, t - old < Self.stale else { doubted = t; return false }
        if t - old >= 0.25 { doubted = nil; return true }
        return false
    }

    private mutating func keepBefore(_ reading: (weight: Recording.Weight?, pressure: Recording.Pressure?), at t: Double) {
        before.append(reading)
        let since = arrival.map { min($0.t, t - 3) } ?? t - 3
        before.removeAll { ($0.weight?.t ?? $0.pressure?.t ?? t) < since }
    }

    private mutating func arrive(at t: Double, offset: Double?) {
        guard arrival == nil else { return }
        arrival = (t, offset); arrivalGone = nil; cues.append(.arriving)
    }
    /// It was nothing when it goes away again, or when nobody starts for minutes.
    private mutating func watchArrival(isThere: Bool, at t: Double) {
        guard let a = arrival else { return }
        arrivalGone = isThere ? nil : arrivalGone ?? t
        if t - (arrivalGone ?? t) > 1.5 || t - a.t > 240 { arrival = nil; arrivalGone = nil }
    }

    /// Water arriving steadily for half a second is a pour. A dripper being put down is a jump, and is not.
    private mutating func lookForStart(at t: Double) {
        guard phase == .ready else { return }
        if takesIce { return settleNewWeight(at: t) }
        let recent = before.compactMap(\.weight).filter { t - $0.t <= 1.6 }
        if method.weighsBeverage {
            // A shot starts with pressure or by hand. Until then whatever stands still on the scale is the empty cup.
            return settleNewWeight(at: t)
        }
        if let a = arrival, let last = recent.last { return watchArrival(isThere: last.grams - (a.offset ?? 0) > 1, at: t) }
        guard let last = recent.last, let low = recent.last(where: { r in last.grams - r.grams >= 1.8 }), last.t - low.t >= 0.25, last.t - low.t <= 1.6 else {
            // Until then the empty weight follows small drifts.
            if let first = recent.first, let last = recent.last, last.t - first.t > 1, let hi = recent.map(\.grams).max(), let lo = recent.map(\.grams).min(), hi - lo < 0.5 { tracker.zero(at: t) }
            return
        }
        let climb = recent.filter { $0.t >= low.t }
        let smooth = zip(climb, climb.dropFirst()).allSatisfy { b, a in a.grams - b.grams > -0.4 && a.grams - b.grams <= WeightTracker.fastest * 1.6 * max(a.t - b.t, 0.05) + 0.5 }
        guard smooth, climb.count >= 3 else {
            if tracker.isMeasuring == false || abs(last.grams - tracker.offset) > 9 { settleNewWeight(at: t) }
            return
        }
        let empty = WeightTracker.middle(recent.filter { $0.t <= low.t }.map(\.grams))
        guard auto.starts else { return arrive(at: max(low.t - 0.15, 0), offset: empty) }
        begin(at: max(low.t - 0.15, 0), offset: empty)
        now = t
    }

    private mutating func settleNewWeight(at t: Double) {
        let few = before.compactMap(\.weight).filter { t - $0.t <= 0.6 }
        if few.count >= 3, let hi = few.map(\.grams).max(), let lo = few.map(\.grams).min(), hi - lo < 0.5 { tracker.zero(at: t); before = before.filter { t - ($0.weight?.t ?? $0.pressure?.t ?? 0) <= 0.6 } }
    }

    private mutating func begin(at t: Double, offset: Double?) {
        zeroTime = t; phase = .running; now = max(now, t)
        // With no calm moment before the start, the last weight seen is the best there is.
        let known = offset ?? (tracker.hasOffset ? tracker.offset : before.last { $0.weight != nil }?.weight?.grams)
        var fresh = WeightTracker(shot: method.weighsBeverage)
        fresh.begin(offset: known, at: 0)
        tracker = fresh
        for r in before where (r.weight?.t ?? r.pressure?.t ?? 0) >= t {
            if var w = r.weight { w.t -= t; if tracker.receive(w.grams, deviceTime: w.deviceTime, at: w.t) { recording.weight.append(w); lines.append(.weight(w)) } }
            if var p = r.pressure { p.t -= t; recording.pressure.append(p); lines.append(.pressure(p)) }
        }
        bars.start(at: t)
        before = []; arrival = nil
        if let known { log(.tare, value: known, at: 0) }
        index = 0
        if expectsPressure, plan.first?.step.kind == .stage, recording.firstPressure == nil { awaitsPressure = true }
        enter(at: 0)
        if usesPressure, pressure == nil { usesPressure = false }
    }

    // MARK: - The recipe

    public var clock: Double { phase == .finished ? duration : phase == .running ? max(now - zeroTime, 0) : 0 }
    private func clock(of t: Double) -> Double { max(t - zeroTime, 0) }
    private var current: PlannedStep? { index < plan.count ? plan[index] : nil }
    private var scaleIsFresh: Bool { tracker.lastReading.map { (phase == .running ? clock : now) - $0 <= Self.stale } ?? false }
    private var pressureIsFresh: Bool { pressure.map { now - $0.t <= Self.stale } ?? false }

    private mutating func log(_ kind: BrewEvent.Kind, step: Int? = nil, text: String? = nil, value: Double? = nil, ended: Ending? = nil, at: Double? = nil) {
        var e = BrewEvent(kind, at: at ?? clock, step: step, text: text, value: value); e.ended = ended
        events.append(e); lines.append(.event(e))
    }

    /// Seconds in this step. The first stage of a shot has none before there is pressure.
    private var elapsed: Double { awaitsPressure ? 0 : clock - stepBegan }
    /// When this step is planned to end. What began late ends late. A wait makes up for it, down to half its length.
    private var stepEnd: Double {
        guard let current else { return clock }
        let length = current.end - current.start
        // A wait with a list counts from the end of the pour, however late that was.
        if current.step.kind == .wait, !current.step.until.isEmpty { return stepBegan + (current.step.limit ?? length) }
        if isRevisited { return stepBegan + length }
        return current.step.kind == .wait ? max(current.end, stepBegan + length / 2) : current.end + max(stepBegan - current.start, 0)
    }

    /// Somebody who starts by hand presses a moment later. The first stage counts from the first pressure,
    /// or from the start when coffee comes or time goes by and the sensor says nothing.
    private mutating func watchFirstPressure() {
        guard awaitsPressure else { return }
        if let t = recording.firstPressure { beginFirstStage(at: t) } else if sawDrip || clock > 20 { beginFirstStage(at: 0) }
    }
    private mutating func beginFirstStage(at t: Double) {
        guard awaitsPressure else { return }
        awaitsPressure = false; stepBegan = t; log(.step, step: index, text: current?.step.name, at: t)
    }

    private mutating func enter(at t: Double? = nil, after ended: Ending? = nil) {
        isRevisited = false; isKept = false; almostSaid = false; isLong = false
        stepBegan = t ?? clock; isDue = false; pourBegan = nil; quietSince = nil; stopSaid = false; soonSaid = 0; paceSince = nil; saidPace = nil
        stepWeight = tracker.total ?? current?.from ?? 0
        guard let current else { return }
        if !awaitsPressure { log(.step, step: index, text: current.step.name, ended: ended, at: stepBegan) }
        switch current.step.kind {
        case .pour: cues.append(.pour(to: current.step.target))
        case .wait: cues.append(.wait)
        case .handsOn: tracker.beginHandsOn(at: clock); cues.append(.handsOn(current.step.action ?? .swirl, current.step.strength))
        case .drawdown: cues.append(.drawdown)
        case .stage: entryCue = cues.count; cues.append(.stage(current.step.name))
        }
    }

    private mutating func goOn(_ ended: Ending? = nil) {
        if current?.step.kind == .handsOn, ownHandsOn == nil, !isDue { tracker.endHandsOn(at: clock); cues.append(.handsOff) }
        index += 1
        if index < plan.count { enter(after: ended) } else if method.weighsBeverage { stopping = stopping ?? clock }
    }

    /// The step is done, and the next one begins. The last one belongs to the end.
    private mutating func pass(_ ended: Ending? = nil) {
        if isPressingLast { if auto.ends { end(at: clock) } else if wentOnAt == nil { offerEnd(at: clock) }; return }
        // Somebody came back to a step that was done already. They'll say when to go on.
        if isRevisited, clock - stepBegan < 1 { isKept = true }
        if isKept { return ask() }
        // It was done before it began, so nobody needs to hear of it.
        if current?.step.kind == .stage, let i = entryCue, clock == stepBegan, cues.indices.contains(i) { cues.remove(at: i) }
        entryCue = nil
        if ended?.when == .time, let main = endings.first, main.when != .time, main.when != .pour, !isBlind(main.when) { missed = (main, clock) }
        goOn(ended)
    }
    /// Only the person can know when this is done.
    private mutating func ask() {
        guard !isDue, let kind = current?.step.kind else { return }
        if kind == .handsOn, ownHandsOn == nil { tracker.endHandsOn(at: clock) }
        isDue = true; cues.append(.due(kind))
    }

    private mutating func advance(to t: Double) { now = max(now, t) }

    /// Call it often: every reading does, and the app does several times a second in between.
    public mutating func tick(at t: Double) {
        now = max(now, t)
        guard phase == .running else { return }
        defer { sendTrackerLines() }
        watchDevices()
        if let own = ownHandsOn {
            if let until = own.until, clock >= until { endHandsOn(at: now) }
            else if own.until == nil, clock - own.began > 2.5, scaleIsFresh, tracker.looksReturned { endHandsOn(at: now) }
        }
        watchLifting()
        guard phase == .running else { return }
        if method.weighsBeverage { watchShot(); watchFirstPressure() }
        watchAim()
        for _ in 0..<max(plan.count, 1) { let was = index; followStep(); if index == was || phase != .running { break } }
        judgePace()
    }

    private mutating func watchDevices() {
        if usesScale, tracker.lastReading != nil, !scaleIsFresh, !scaleAway { scaleAway = true; log(.scaleLost); cues.append(.scaleLost) }
        if usesPressure, pressure != nil, !pressureIsFresh, !pressureAway { pressureAway = true; log(.pressureLost); cues.append(.pressureLost) }
    }

    private var isEnding: Bool {
        if method.weighsBeverage { return stopping != nil || (tracker.total ?? 0) >= 0.6 * (recipe?.yield ?? recipe?.steps.compactMap(\.target).last ?? aim ?? 20) }
        // Someone may forget to go on to the draining, and lift the dripper all the same.
        if let all = plan.compactMap(\.step.target).last, (tracker.total ?? 0) >= 0.95 * all, current?.step.kind != .handsOn, !plan.dropFirst(index + 1).contains(where: { $0.step.action.map { $0.movesValve || $0 == .press } ?? false }) { return true }
        return plan.isEmpty ? (tracker.total ?? 0) > (aim.map { $0 * 0.6 } ?? 60) : current?.step.kind == .drawdown || index >= plan.count
    }

    private mutating func watchLifting() {
        if case .disturbed(lifted: true) = tracker.state {
            let away = clock - tracker.since
            if !liftedSaid, away > 0.6 { liftedSaid = true; log(.lifted, at: tracker.since); if !isEnding { cues.append(.lifted) } }
            // Taking the dripper or cup away at the end is how a brew ends without touching the phone.
            if isEnding, ownHandsOn == nil, away > (method.weighsBeverage ? 1.5 : 3), tracker.since > wentOnAt ?? -1 { if auto.ends { end(at: tracker.since) } else { offerEnd(at: tracker.since) } }
        } else if liftedSaid, tracker.isMeasuring { liftedSaid = false; log(.returned); cues.append(.returned) }
    }

    /// It looks over. Without the app ending it, the moment is kept until someone says so.
    private mutating func offerEnd(at t: Double) {
        guard ending == nil else { return }
        ending = (t, tracker.total); cues.append(.seemsOver)
    }

    private mutating func watchAim() {
        // More water means it wasn't over.
        if let e = ending, let was = e.total, tracker.isMeasuring, !tracker.isSudden, let total = tracker.total, total > was + 5 { ending = nil }
        guard let aim, !aimSaid, scaleIsFresh, tracker.isMeasuring, !tracker.isSudden, let total = tracker.total, total + max(tracker.flow ?? 0, 0) * (method.weighsBeverage ? 0.8 : 0.45) >= aim else { return }
        aimSaid = true; cues.append(method.weighsBeverage ? .yieldReached : .stopPouring)
    }

    private mutating func watchShot() {
        guard let total = tracker.total, tracker.isMeasuring, !tracker.isSudden else { return }
        if !sawDrip, total >= 0.4, (tracker.flow ?? 0) > 0.05 { sawDrip = true; dripAt = clock; log(.firstDrip) }
        // The first drops come all at once and say nothing about the flow. One reading counts once, however often the clock ticks.
        if let dripAt, clock - dripAt >= 2, scaleIsFresh, let flow = tracker.flow, let t = recording.weight.last?.t { flows.add(flow, at: t) }
        let goal = recipe?.yield ?? plan.compactMap(\.step.target).last
        if stopping == nil, let goal, total + max(tracker.flow ?? 0, 0) * 0.8 >= goal { stopping = clock; cues.append(.yieldReached) }
        // Also a shot that ran out before its weight is over, once the last stage has nothing more to give.
        let mayBeOver = stopping.map { clock - $0 > 1.5 } ?? (isEnding && sawDrip && index >= plan.count - 1)
        guard mayBeOver, (tracker.flow ?? 0) < Analysis.Rule.stillFlowing, !pressureIsFresh || (pressure?.bar ?? 0) < 0.7 else { quietSince = nil; return }
        quietSince = quietSince ?? clock
        guard clock - (quietSince ?? clock) > (stopping == nil ? 4 : 2) else { return }
        // It ended when nothing flowed any more, not when that was certain. The last drops are in the cup all the same.
        let over = Analysis.flowEnd(in: Analysis.curve(recording, excluded: tracker.excluded, shot: true)) ?? quietSince ?? clock
        if auto.ends { end(at: over, total: total) } else if wentOnAt == nil { offerEnd(at: over) }
    }

    private mutating func followStep() {
        guard let current, stopping == nil else { return }
        let step = current.step, following = index + 1 < plan.count ? plan[index + 1] : nil
        let isTrusted = scaleIsFresh && tracker.isMeasuring
        // One moment, until it's clear whether that was a touch. The clock goes on.
        let isSure = isTrusted && !tracker.isSudden
        let flow = tracker.flow ?? 0
        if let following, following.step.kind == .pour, [.wait, .handsOn].contains(step.kind) {
            let end = step.kind == .wait ? stepEnd : stepBegan + (step.duration ?? 5), left = Int((end - clock).rounded(.up))
            if (1...3).contains(left), soonSaid != left, end - stepBegan > 3 { soonSaid = left; cues.append(.soon(left)) }
        }
        switch step.kind {
        case .pour:
            guard isTrusted, let target = step.target else {
                // Without a scale the clock leads. While the dripper is off, nothing moves.
                guard !scaleIsFresh || step.target == nil else { return }
                if clock >= max(stepEnd, stepBegan + min(current.end - current.start, 3)) { if step.ends == .manual || current.end <= current.start { ask() } else { pass() } }
                return
            }
            let total = tracker.total ?? 0
            if flow > 0.6 { if pourBegan == nil { pourBegan = clock }; quietSince = nil } else if pourBegan != nil { quietSince = quietSince ?? clock }
            guard isSure else { return }
            if !stopSaid, total + max(flow, 0) * 0.45 >= target { stopSaid = true; cues.append(.stopPouring) }
            let quiet = quietSince.map { clock - $0 } ?? 0
            let nearlyAll = total >= current.from + 0.9 * (target - current.from)
            if total >= target - 0.5, flow < 1 || total > target + 4 { step.ends == .manual ? ask() : pass() }
            else if nearlyAll, quiet > 1 { step.ends == .manual ? ask() : pass() }
            // Stopped well short: what's missing stays on the screen, and no pour is left out because its time is over.
            // Only someone who hasn't poured for long after it has clearly finished with it.
            else if step.ends != .manual, quiet > 20, clock >= stepEnd { pass() }
        case .wait:
            // Someone who pours early is followed, not corrected.
            if isSure, following?.step.kind == .pour, flow > 1.5, (tracker.total ?? 0) > stepWeight + 2.5, elapsed > 1 { return pass(Ending(.pour)) }
            if clock >= stepEnd { if step.until.isEmpty, step.ends == .manual || current.end <= current.start { ask() } else { pass() } }
        case .handsOn:
            if elapsed >= (step.duration ?? 5) { step.ends == .manual ? ask() : pass() }
        case .drawdown:
            // The last one belongs to the end of the brew. One in between goes by its time, because no scale sees coffee leave the bed.
            if following != nil, clock >= stepEnd { if current.end > current.start { pass() } else { ask() } }
        case .stage: followStage(isLast: following == nil, isSure: isSure)
        }
    }

    // MARK: - What ends a stage

    /// Whatever comes first: what it waits for, its weight, or its time.
    private mutating func followStage(isLast: Bool, isSure: Bool) {
        guard !awaitsPressure, let step = current?.step else { return }
        let all = endings
        guard !all.isEmpty else { if elapsed >= step.duration ?? 0 { ask() }; return }
        if let met = all.first(where: { $0.when != .time && isMet($0, isSure: isSure) }) { return pass(met) }
        // Nothing can say when the last stage is over: no scale, and no time in the recipe.
        if isLast, isBlind(.weight), all.first?.when != .time, step.usualTime != nil { return ask() }
        if isLast, runsToWeight {
            if !isLong, let time = recipe?.time.map({ clock > $0.high }) ?? step.limit.map({ elapsed > $0 }), time { isLong = true; cues.append(.longer) }
            return
        }
        guard let time = all.first(where: { $0.when == .time })?.value else { return }
        if elapsed >= time { return pass(Ending(.time, time)) }
        guard !isLast else { return }
        let left = Int((time - elapsed).rounded(.up))
        if time > 5, (1...3).contains(left), soonSaid != left { soonSaid = left; cues.append(.soon(left)) }
        else if !almostSaid, soonSaid == 0, elapsed > 1, all.contains(where: { isAlmostMet($0, isSure: isSure) }) { almostSaid = true; cues.append(.almost) }
    }

    /// What ends this stage, the main one first. Without a list in the recipe, the weight where the next stage's
    /// curve takes over is one of them too.
    private var endings: [Ending] {
        guard let step = current?.step, step.kind == .stage else { return [] }
        var all = step.endings
        guard step.until.isEmpty, step.ends != .manual else { return all }
        if all.isEmpty, step.ends == .time, let c = step.pressure, c.along == .time, let last = c.points.last?.at { all.append(Ending(.time, last)) }
        if step.target == nil, index + 1 < plan.count, let c = plan[index + 1].step.pressure ?? plan[index + 1].step.flowCurve, c.along == .yield, let first = c.points.first?.at, first > stepWeight + 1 { all.insert(Ending(.weight, first), at: min(all.count, 1)) }
        return all
    }

    /// No device is there to see it. A reading that is only late doesn't count as gone yet.
    private func isBlind(_ when: Ending.When) -> Bool {
        when.needsPressure ? !pressureIsFresh && (pressureAway || !usesPressure) : when.needsScale ? !scaleIsFresh && (scaleAway || !usesScale) : false
    }

    /// The last stage goes on to its weight, however long that takes. Only without a weight, or without a scale, its time ends it.
    private var runsToWeight: Bool { (recipe?.yield != nil || endings.contains { $0.when == .weight }) && !isBlind(.weight) }

    private func isMet(_ e: Ending, isSure: Bool) -> Bool {
        switch e.when {
        case .time: elapsed >= e.value ?? .infinity
        case .weight: isSure && (tracker.total ?? 0) >= e.value ?? .infinity
        case .firstDrip: sawDrip
        case .pressureOver: pressureIsFresh && e.value.map(bars.isOver) ?? false
        case .pressureUnder: pressureIsFresh && e.value.map(bars.isUnder) ?? false
        case .flowOver: isSure && e.value.map(flows.isOver) ?? false
        case .flowUnder: isSure && e.value.map(flows.isUnder) ?? false
        case .pour: false
        }
    }

    /// It would be there in a second and a half if things go on as they do, so a hand can get ready.
    private func isAlmostMet(_ e: Ending, isSure: Bool) -> Bool {
        let ahead = 1.5
        guard let v = e.value else { return false }
        switch e.when {
        case .weight: return isSure && sawDrip && (tracker.total ?? 0) + max(tracker.flow ?? 0, 0) * ahead >= v
        case .pressureOver, .pressureUnder:
            guard pressureIsFresh, let new = bars.all.last, let old = bars.all.last(where: { new.t - $0.t >= 0.5 }), new.t - old.t < Held.gap else { return false }
            let climb = (new.v - old.v) / (new.t - old.t)
            return e.when == .pressureOver ? climb > 0.3 && new.v + climb * ahead >= v : climb < -0.3 && bars.peak > v && new.v + climb * ahead <= v
        case .time, .firstDrip, .flowOver, .flowUnder, .pour: return false
        }
    }

    private mutating func judgePace() {
        let judged = paceNow()
        guard let judged else { paceSince = nil; return }
        if paceSince?.pace != judged { paceSince = (judged, clock) }
        // It has to last, so one bad reading says nothing.
        if judged == .right { saidPace = nil } else if saidPace != judged, let since = paceSince?.t, clock - since > 0.6 { saidPace = judged; cues.append(judged == .fast ? .tooFast : .tooSlow) }
    }

    private func paceNow() -> Guide.Pace? {
        guard phase == .running, let current, ownHandsOn == nil, !isDue || current.step.kind == .stage else { return nil }
        if current.step.kind == .pour {
            guard let wanted = current.step.flow, scaleIsFresh, tracker.isMeasuring, let flow = tracker.flow, let total = tracker.total,
                  let began = pourBegan, clock - began > 1.2, quietSince == nil else { return nil }
            if let target = current.step.target, target - total < max(flow, 1) * 1.2 { return nil }
            return flow > wanted.accepted.high ? .fast : flow < wanted.accepted.low ? .slow : .right
        }
        // Somebody has just been told to do something else. They hear it, understand it, and then move.
        guard current.step.kind == .stage, stopping == nil, elapsed >= 1.5 else { return nil }
        if current.step.pressure == nil {
            // A stage led by flow: it is judged once the first drops have come.
            guard let wanted = stageFlow, scaleIsFresh, tracker.isMeasuring, sawDrip, let flow = tracker.flow else { return nil }
            return flow > wanted.accepted.high ? .fast : flow < wanted.accepted.low ? .slow : .right
        }
        guard pressureIsFresh, let bar = pressure?.bar, let target = pressureTarget(ahead: 0) else { return nil }
        let slack = current.step.pressure?.tolerance ?? 0.5
        return bar > target + slack ? .fast : bar < target - slack ? .slow : .right
    }

    /// The beverage flow this stage asks for now, with how far off still counts as right.
    private var stageFlow: FlowTarget? {
        guard let step = current?.step, step.kind == .stage else { return nil }
        guard let c = step.flowCurve else { return step.flow }
        guard let v = c.value(at: c.along == .time ? elapsed : tracker.total ?? 0) else { return nil }
        return FlowTarget(v, range: c.tolerance.map { Span(max(v - $0, 0), v + $0) })
    }

    /// The pressure the recipe wants, some seconds from now. Later stages are placed by their planned lengths.
    public func pressureTarget(ahead: Double) -> Double? { target(ahead: ahead) { $0.pressure } }
    public func flowTarget(ahead: Double) -> Double? { target(ahead: ahead) { $0.flowCurve ?? $0.flow.map { .constant($0.target) } } }

    private func target(ahead: Double, _ curve: (Step) -> Curve?) -> Double? {
        guard method.weighsBeverage else { return nil }
        var i = index, inStage = phase == .running ? elapsed + ahead : ahead, last: Double?
        let flow = max(tracker.flow ?? 0, 0), total = tracker.total ?? 0
        while i < plan.count {
            let step = plan[i].step, length = max(plan[i].end - plan[i].start, 0)
            // A stage that takes longer holds its last value, and the next one begins from now.
            if phase == .running, i == index, length > 0 { inStage = min(elapsed, length) + ahead }
            let isLast = i == plan.count - 1
            if inStage <= length || isLast || length == 0 {
                guard let c = curve(step) else { return last }
                return c.value(at: c.along == .time ? inStage : total + flow * ahead)
            }
            if let c = curve(step) { last = c.points.last?.value }
            inStage -= length; i += 1
        }
        return last
    }

    private mutating func end(at t: Double, total: Double? = nil) {
        guard phase == .running else { return }
        endTotal = total; beginFirstStage(at: 0)
        if clock - t > 5 {
            // A minute more is kept, to move the end later if it was wrong. After that somebody just forgot about it.
            recording.weight.removeAll { $0.t > t + 60 }; recording.pressure.removeAll { $0.t > t + 60 }; events.removeAll { $0.at > t + 0.1 }
        }
        if let own = ownHandsOn { ownHandsOn = nil; tracker.endHandsOn(at: max(t, own.began)) }
        duration = t; phase = .finished
        var copy = tracker; copy.finish(at: t); finalExclusions = copy.excluded
        sendTrackerLines()
        let e = BrewEvent(.finished, at: t); events.append(e); lines.append(.event(e)); cues.append(.finished)
    }
    private var finalExclusions: [Exclusion]?
    /// Also what is going on right now, so a graph drawn during a swirl doesn't show the swirl.
    public var excludedSoFar: [Exclusion] {
        guard phase == .running else { return excluded }
        var copy = tracker; copy.finish(at: clock + 0.1); return copy.excluded
    }
    public var excluded: [Exclusion] { phase == .finished ? finalExclusions ?? tracker.excluded : tracker.excluded }

    private mutating func sendTrackerLines() {
        for x in excluded.dropFirst(exclusionsSent) { lines.append(.exclusion(x)) }
        exclusionsSent = max(exclusionsSent, excluded.count)
        for o in tracker.offsets.dropFirst(offsetsSent) { recording.offsets.append(o); lines.append(.offset(o)) }
        offsetsSent = tracker.offsets.count
    }

    // MARK: - What to show

    /// The recording for a graph while it grows: without the last moment, when it may still turn out to be a jump.
    public var steadyRecording: Recording {
        var r = recording
        if let doubted { let from = clock(of: doubted); r.pressure.removeAll { $0.t >= from } }
        return r
    }

    public var guide: Guide {
        var g = Guide()
        g.clock = clock; g.weight = tracker.state; g.scaleIsFresh = scaleIsFresh; g.pressureIsFresh = pressureIsFresh
        g.total = tracker.lastReading == nil ? nil : tracker.total
        // Before the start this is what the scale really says since it was last set to zero.
        if phase == .ready { g.total = lastGrams.map { $0 - idleZero } } else if phase == .preparing { g.total = nil }
        // Before the start a dripper being put down looks like a flood, so there is no flow yet.
        g.flow = scaleIsFresh && phase != .ready && phase != .preparing ? tracker.flow : nil
        g.pressure = pressureIsFresh ? pressure?.bar : nil
        if phase == .finished { g.moment = .finished; if let endTotal { g.total = endTotal }; return g }
        g.isArriving = arrival != nil; g.isDue = isDue; g.ended = ending?.t; g.hasReached = aimSaid
        let shown = current
        g.index = shown == nil ? nil : index; g.step = shown?.step
        g.from = shown?.from ?? 0; g.target = shown?.step.target ?? (method.weighsBeverage ? recipe?.yield : nil) ?? aim
        g.flowTarget = shown?.step.kind == .stage ? stageFlow : shown?.step.flow
        if phase == .running, let current, index + 1 < plan.count {
            // Later times move along with a step that takes longer.
            var next = plan[index + 1]; let late = max(stepEnd - current.end, 0)
            next.start += late; next.end += late; g.next = next
        }
        g.awaitsPressure = awaitsPressure; g.canGoBack = canGoBack
        g.window = recipe?.time
        g.isClosed = plan.map(\.step).isClosed(at: phase == .running ? index : -1)
        g.drain = drain
        if let usual = recipe?.temperature, plan.contains(where: { ($0.step.temperature ?? usual) != usual }) {
            let heats = plan.dropFirst(index).filter { $0.step.kind == .pour }.prefix(2).map { $0.step.temperature ?? usual }
            g.heat = heats.first; if heats.count == 2, heats[0] != heats[1] { g.heatAfter = heats[1] }
        }
        g.pressureTarget = pressureTarget(ahead: 0); g.pressureTolerance = shown?.step.pressure?.tolerance ?? 0.5
        guard phase == .running else { g.moment = .ready; return g }
        if case .disturbed(lifted: true) = tracker.state { g.isOff = clock - tracker.since > 0.6 }
        if tracker.state == .settling { g.isOff = clock - tracker.since > 3 }
        if let own = ownHandsOn {
            g.moment = .handsOn; g.action = own.action; g.left = own.until.map { max($0 - clock, 0) }; return g
        }
        if stopping != nil { g.moment = .stop; return g }
        guard let shown else { g.moment = .free; return g }
        switch shown.step.kind {
        case .pour:
            g.moment = .pour
            if shown.end > shown.start { let begins = stepEnd - (shown.end - shown.start), u = min(max((clock - begins) / (shown.end - shown.start), 0), 1); g.progress = u; g.planned = shown.from + u * (shown.to - shown.from); g.left = max(stepEnd - clock, 0) }
        case .wait:
            g.moment = .wait; g.left = max(stepEnd - clock, 0); g.endings = shown.step.endings.filter { !isBlind($0.when) }
            let whole = stepEnd - stepBegan; g.progress = whole > 0 ? min(elapsed / whole, 1) : 1
        case .handsOn:
            // Once it's over the numbers count again, also while the app waits.
            g.moment = isDue ? .wait : .handsOn; g.action = shown.step.action ?? .swirl; g.strength = shown.step.strength
            let length = shown.step.duration ?? 5; g.left = max(length - elapsed, 0); g.progress = min(elapsed / max(length, 0.1), 1)
        case .drawdown: g.moment = .drawdown; g.progress = recipe?.time.map { min(clock / $0.low, 1) }
        case .stage:
            g.moment = .stage
            g.endings = endings.filter { !isBlind($0.when) && ($0.when != .time || g.next != nil || !runsToWeight) }; g.isLong = isLong
            if let m = missed, clock - m.t < 3 { g.missed = m.what }
            if let d = g.endings.first(where: { $0.when == .time })?.value { g.left = max(d - elapsed, 0); g.progress = min(elapsed / max(d, 0.1), 1) }
        }
        let pace = paceNow()
        let settled = pace != .right && (paceSince.map { clock - $0.t < 0.4 } ?? true) ? (pace == nil ? nil : .right) : pace
        if shown.step.kind == .stage, shown.step.pressure != nil { g.pressurePace = settled } else { g.pace = settled }
        return g
    }

    /// The finished brew. The caller adds what only it knows: coffee, equipment and devices.
    public func result(into brew: Brew) -> Brew {
        var b = brew
        b.method = method; b.duration = clock; b.events = events; b.excluded = excluded
        b.marks = b.marks(in: recording)
        b.finalWeight = recording.weight.isEmpty ? nil : (endTotal ?? tracker.total).map { ($0 * 100).rounded() / 100 }
        return b
    }
}

/// Readings that have to stay somewhere for a moment. A hand trembles, and a single number says nothing.
private struct Held: Sendable {
    let seconds: Double
    static let readings = 3, slack = 0.2, gap = 1.5, kept = 5.0
    private(set) var all: [(t: Double, v: Double)] = []
    /// The most that ever held.
    private(set) var peak = 0.0
    init(seconds: Double) { self.seconds = seconds }

    mutating func add(_ v: Double, at t: Double) {
        guard all.last.map({ t > $0.t }) ?? true else { return }
        all.append((t, v)); all.removeAll { t - $0.t > Self.kept }
        var low = v, seen = 0, last = t
        for r in all.reversed() {
            guard last - r.t <= Self.gap else { return }
            low = min(low, r.v); seen += 1; last = r.t
            if seen >= Self.readings, t - r.t >= seconds - 0.001 { peak = max(peak, low); return }
        }
    }
    /// What came before the brew doesn't count.
    mutating func start(at t: Double) { all.removeAll { $0.t < t }; peak = 0 }

    func isOver(_ v: Double) -> Bool { holds({ $0 >= v }, while: { $0 >= v - Self.slack }) }
    /// Everything is under it before it was ever above. Clearly above, or a slow rise past the value would count as a fall.
    func isUnder(_ v: Double) -> Bool { peak > v + Self.slack && holds({ $0 <= v }, while: { $0 <= v + Self.slack }) }
    /// The latest readings got there and stayed. They may slip a little on the way, but a gap begins it again.
    private func holds(_ isThere: (Double) -> Bool, while stays: (Double) -> Bool) -> Bool {
        guard let newest = all.last else { return false }
        var last = newest.t, seen = 0, since = (t: newest.t, count: 0)
        for r in all.reversed() {
            guard last - r.t <= Self.gap, stays(r.v) else { break }
            seen += 1; last = r.t
            if isThere(r.v) { since = (r.t, seen) }
        }
        return since.count >= Self.readings && newest.t - since.t >= seconds - 0.001
    }
}
