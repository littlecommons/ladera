import Foundation

public enum BrewMethod: String, Codable, CaseIterable, Sendable {
    case pourOver, espresso, lowPressure, soup, turbo, lever, custom
    /// With the cup on the scale the weight is beverage. With the whole brewer on it, the weight is water poured.
    public var weighsBeverage: Bool { ![.pourOver, .custom].contains(self) }
}

public struct Recipe: Item {
    public static let kind = ItemKind.recipe
    public var id = UUID()
    public var name: String
    public var method: BrewMethod = .pourOver
    /// The person's own name for this kind of brew.
    public var methodName: String?
    public var coffee: Link?
    /// Grams of dry coffee.
    public var dose: Double
    /// Grams of water poured over the coffee, for pour-over.
    public var water: Double?
    /// Grams of ice waiting in the server. It melts into the coffee, so it counts as water, but nobody pours it.
    public var ice: Double?
    /// Grams of water that go into the finished coffee and never touch the bed.
    public var addedWater: Double?
    /// Grams of beverage in the cup, for espresso.
    public var yield: Double?
    /// Celsius.
    public var temperature: Double?
    public var setup = Setup()
    /// Expected total time in seconds.
    public var time: Span?
    public var steps: [Step] = []
    public var source = Source()
    public var version = 1
    public var parent: Link?
    public var changes: String?
    public var intent: String?
    public var instructions: String?
    /// The machine or brewer it was made on, when `setup` names another one by now.
    public var madeFor: Link?
    /// What to do before the brew on that one, and on no other: "turn it up to three lights".
    public var machineNotes: [String] = []
    /// The person brewed it and approved it themselves.
    public var validated = false
    public var validationNote: String?
    public var tags: [String] = []
    public var favorite = false
    /// The link it was kept from, to look for a newer version of it by hand.
    public var sharedFrom: Shared?
    public struct Shared: Codable, Hashable, Sendable {
        /// The last part of the link.
        public var id: String
        /// How often it had been changed behind the link when it was kept.
        public var revision: Int
        public init(id: String, revision: Int) { self.id = id; self.revision = revision }
    }
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?

    public init(name: String, method: BrewMethod = .pourOver, dose: Double) { self.name = name; self.method = method; self.dose = dose }
    public var title: String { name }
    /// Everything that ends up as drink for each gram of coffee: all the water, with ice and what is added afterwards.
    /// For espresso, the beverage.
    public var ratio: Double? {
        guard let out = method.weighsBeverage ? yield : (water ?? yield), dose > 0 else { return nil }
        return (out + besides) / dose
    }
    /// What hands can do in a step: a valve or a plunger only where there is one, or where the recipe has such a step already.
    public func hands(on drain: Brewer.Drain?) -> [Step.Action] {
        Step.Action.allCases.filter { a in
            if steps.contains(where: { $0.action == a }) { return true }
            return switch a {
            case .openValve: drain == .valve || drain == .onCup
            case .closeValve: drain == .valve
            case .press: drain == .plunger
            default: true
            }
        }
    }
    /// Only what runs through the coffee.
    public var pouredRatio: Double? { output.flatMap { dose > 0 ? $0 / dose : nil } }
    /// What to pour so that everything together comes to this ratio, with ice and later water growing along.
    public func poured(forRatio r: Double) -> Double? { output.flatMap { out in out > 0 ? r * dose * out / (out + besides) : nil } }
    /// Grams of ice and of water added afterwards.
    public var besides: Double { method.weighsBeverage ? 0 : (ice ?? 0) + (addedWater ?? 0) }
}

public struct Source: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case roaster, community, personal, ai, adaptation }
    public var kind: Kind
    public var credit: String?
    public var link: String?
    public init(_ kind: Kind = .personal, credit: String? = nil, link: String? = nil) { self.kind = kind; self.credit = credit; self.link = link }
}

/// Equipment and settings. Names are always written out, so a recipe can be followed on its own.
public struct Setup: Codable, Hashable, Sendable {
    public var brewer: Link?
    public var filter: String?
    public var grinder: Link?
    public var burrs: String?
    /// Text, because dials say things like "58" or "3 turns + 4".
    public var grind: String?
    /// Revolutions per minute.
    public var speed: Double?
    public var slowFeeding: SlowFeeding?
    public var water: Link?
    /// Seconds of low pressure before the shot, on a machine that can set it.
    public var preinfusion: Double?
    /// Bar the machine was set to.
    public var pressure: Double?
    /// The machine's own step of heat, in its own words.
    public var heatLevel: String?
    /// Everything else that was used. The slow feeder has its own place.
    public var accessories: [UsedAccessory] = []
    public init() {}
}

public struct SlowFeeding: Codable, Hashable, Sendable {
    public var feeder: String?
    public var setting: String?
    /// Grams of beans each second.
    public var rate: Double?
    public var rateIsMeasured = false
    public init(feeder: String? = nil, setting: String? = nil, rate: Double? = nil) { self.feeder = feeder; self.setting = setting; self.rate = rate }
}

public struct Step: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case pour, wait
        /// A swirl or stir. The scale isn't measured or judged, because someone is probably holding the dripper.
        case handsOn
        case drawdown
        /// Part of an espresso shot.
        case stage
    }
    public enum Action: String, Codable, CaseIterable, Sendable {
        case swirl, stir, tap
        /// For a brewer that can hold the water back.
        case openValve, closeValve
        /// Pushes the water through with a plunger. The cup is off the scale meanwhile, which would only feel the hand.
        case press
        case other
        public var movesValve: Bool { self == .openValve || self == .closeValve }
    }
    public enum Strength: String, Codable, CaseIterable, Sendable { case gentle, moderate, strong }
    public enum Advance: String, Codable, CaseIterable, Sendable { case time, weight, pressure, firstDrip, manual }

    public var id = UUID()
    public var kind: Kind
    public var name: String?
    /// Seconds from the start of the brew.
    public var start: Double?
    /// Seconds.
    public var duration: Double?
    /// Total grams on the scale when this step is done: water poured, or beverage for espresso.
    public var target: Double?
    /// Grams each second.
    public var flow: FlowTarget?
    /// Celsius, when this pour wants other water than the rest of the recipe.
    public var temperature: Double?
    public var style: String?
    /// Centimetres above the slurry.
    public var height: Span?
    public var action: Action?
    public var strength: Strength?
    /// Bar, against time in the stage or beverage weight.
    public var pressure: Curve?
    public var flowCurve: Curve?
    public var lever: String?
    public var advance: Advance?
    /// Bar, when the step ends at a pressure.
    public var advancePressure: Double?
    /// Seconds after which it goes on all the same, when what it waits for doesn't come.
    public var longest: Double?
    /// For a stage or a wait: everything that ends it, when the fields above can't say it. The first is the main one, any is enough.
    /// Where it is there, it alone counts. The fields above then hold the nearest thing they can.
    public var until: [Ending] = []
    public var note: String?
    /// Only for the machine the recipe was made on.
    public var machineNote: String?

    public init(_ kind: Kind, name: String? = nil, start: Double? = nil, duration: Double? = nil, target: Double? = nil) {
        self.kind = kind; self.name = name; self.start = start; self.duration = duration; self.target = target
    }

    /// How it ends when the recipe doesn't say.
    public var ends: Advance {
        if let advance { return advance }
        switch kind {
        case .pour: return target != nil ? .weight : .time
        case .wait, .handsOn: return .time
        case .drawdown: return .manual
        case .stage: return duration != nil ? .time : target != nil ? .weight : .manual
        }
    }
}

public struct FlowTarget: Codable, Hashable, Sendable {
    public var target: Double
    public var range: Span?
    public init(_ target: Double, range: Span? = nil) { self.target = target; self.range = range }
    /// Without a stated range, a fifth either way counts as right.
    public var accepted: Span { range ?? Span(target * 0.8, target * 1.2) }
}

/// A target that changes along the way. Between points it goes in a straight line.
public struct Curve: Codable, Hashable, Sendable {
    public enum Axis: String, Codable, CaseIterable, Sendable {
        /// Seconds since the stage began.
        case time
        /// Grams of beverage since the shot began.
        case yield
    }
    public struct Point: Codable, Hashable, Sendable {
        public var at, value: Double
        public init(_ at: Double, _ value: Double) { self.at = at; self.value = value }
    }
    public var along: Axis
    public var points: [Point]
    /// How far off still counts as right.
    public var tolerance: Double?
    public init(along: Axis = .time, _ points: [Point], tolerance: Double? = nil) { self.along = along; self.points = points; self.tolerance = tolerance }
    public static func constant(_ value: Double) -> Curve { Curve([Point(0, value)]) }

    public func value(at x: Double) -> Double? {
        guard let first = points.first, let last = points.last else { return nil }
        if x <= first.at { return first.value }
        if x >= last.at { return last.value }
        let i = points.firstIndex { $0.at > x } ?? points.count - 1
        let a = points[i - 1], b = points[i]
        return b.at > a.at ? a.value + (b.value - a.value) * (x - a.at) / (b.at - a.at) : b.value
    }
}

public extension [Step] {
    /// Whether the brewer holds the water back during a step. Before the first valve step it is the other way round
    /// from what that step does. Nil in a recipe that never touches a valve.
    func isClosed(at index: Int) -> Bool? {
        if let last = prefix(index + 1).last(where: { $0.action?.movesValve == true }) { return last.action == .closeValve }
        return first { $0.action?.movesValve == true }.map { $0.action == .openValve }
    }
}

public extension Recipe {
    var usesValve: Bool { steps.contains { $0.action?.movesValve == true } }
    var isPressed: Bool { steps.contains { $0.action == .press } }
    /// The most water that stands in the brewer at once because nothing lets it out. What runs through an open one isn't counted.
    var mostHeld: Double? {
        if isPressed { return output }
        guard usesValve else { return nil }
        var held = 0.0, most = 0.0
        for (i, p) in plan().enumerated() {
            held = steps.isClosed(at: i) == true ? held + max(p.to - p.from, 0) : 0
            most = max(most, held)
        }
        return most > 0 ? most : nil
    }

    /// Steps with every start worked out: a step without one begins when the step before it is planned to end.
    func plan() -> [PlannedStep] {
        var clock = 0.0, reached = 0.0, isKnown = true
        return steps.enumerated().map { i, step in
            let start = step.start ?? clock
            if step.start != nil { isKnown = true }
            var length = step.duration ?? (step.kind == .wait && !step.until.isEmpty ? step.limit : nil)
            if length == nil, step.kind == .pour, let target = step.target, let flow = step.flow, flow.target > 0 { length = max(target - reached, 0) / flow.target }
            if length == nil, let next = steps.dropFirst(i + 1).first?.start { length = max(next - start, 0) }
            if length == nil, step.kind == .drawdown, let time { length = max(time.middle - start, 0) }
            let end = start + (length ?? 0)
            clock = end
            let from = reached
            if let target = step.target { reached = target }
            var planned = PlannedStep(step: step, start: start, end: end, from: from, to: reached); planned.isLast = i == steps.count - 1; planned.knowsStart = isKnown
            // A stage that only says what it waits for can take any time.
            if length == nil, step.kind == .stage { isKnown = false }
            return planned
        }
    }

    /// Everything that would stop this recipe from being followed, in plain words.
    func problems() -> [String] {
        var found: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { found.append(tr("it needs a name")) }
        if !(dose > 0 && dose <= 500) { found.append(tr("the dose must be between 0 and 500 g")) }
        if let temperature, !(0...100).contains(temperature) { found.append(tr("the temperature must be between 0 and 100 °C")) }
        for (name, grams) in [(tr("ice"), ice), (tr("water to add"), addedWater)] { if let grams, !(grams >= 0 && grams <= 5000) { found.append(tr("the \(name) must be between 0 and 5000 g")) } }
        var clock = -Double.infinity, reached = 0.0, valve: Step.Action?
        for (i, step) in steps.enumerated() {
            let label = tr("step \(i + 1)")
            if let start = step.start { if start < clock { found.append(tr("\(label) starts before the step before it")) }; clock = start }
            if let d = step.duration, !(d >= 0 && d <= 86400) { found.append(tr("\(label) has a length that can't be right")) }
            if let target = step.target {
                if target < reached - 0.01 { found.append(tr("\(label) goes to \(target.formatted()) g, less than the step before it")) }
                reached = max(reached, target)
            }
            if step.kind == .pour, step.target == nil, step.duration == nil { found.append(tr("\(label) is a pour without a weight or a length")) }
            if step.kind == .handsOn, step.duration == nil { found.append(tr("\(label) needs a length in seconds")) }
            if !step.until.isEmpty {
                if step.kind != .stage, step.kind != .wait { found.append(tr("\(label) isn't a stage or a wait, and only those can have a list of what ends them")) }
                else if let odd = step.until.first(where: { !$0.when.fits(step.kind) }) { found.append(tr("\(label) can't end by “\(tr(choice: odd.when.rawValue))”, because it is a \(tr(choice: step.kind.rawValue))")) }
                if step.until.count > Ending.most { found.append(tr("\(label) has more than \(Ending.most) things that end it")) }
                if Set(step.until.map(\.when)).count < step.until.count { found.append(tr("\(label) says the same kind of ending twice")) }
                if step.until.contains(where: { $0.when.hasValue && $0.value == nil }) { found.append(tr("\(label) waits for something without saying how much")) }
            }
            if let t = step.temperature, !(0...100).contains(t) { found.append(tr("\(label) has a temperature that can't be right")) }
            if let action = step.action, action.movesValve {
                if action == valve { found.append(tr("\(label) \(action == .openValve ? tr("opens") : tr("closes")) the valve, but it is \(action == .openValve ? tr("open") : tr("closed")) already")) }
                valve = action
            }
            if let flow = step.flow, !(flow.target > 0 && flow.target <= 50) { found.append(tr("\(label) has a flow that can't be right")) }
            for curve in [step.pressure, step.flowCurve].compactMap({ $0 }) {
                if curve.points.isEmpty { found.append(tr("\(label) has an empty target curve")) }
                if zip(curve.points, curve.points.dropFirst()).contains(where: { $0.at > $1.at }) { found.append(tr("\(label) has target points out of order")) }
            }
            if let p = step.pressure?.points.map(\.value).max(), p > 20 { found.append(tr("\(label) asks for more than 20 bar")) }
        }
        if method == .pourOver, let water, reached > 0, abs(reached - water) > 1 { found.append(tr("the pours add up to \(reached.formatted()) g, but the recipe says \(water.formatted()) g")) }
        return found
    }

    /// A new version to change. The old one stays as it is.
    func nextVersion() -> Recipe {
        var copy = self
        copy.id = UUID(); copy.version = version + 1; copy.parent = Link(id: id, name: tr("\(name), version \(version)"))
        copy.changes = nil; copy.validated = false; copy.validationNote = nil; copy.archived = nil
        copy.created = .now; copy.updated = .now
        copy.steps = steps.map { var s = $0; s.id = UUID(); return s }
        return copy
    }
}

public struct PlannedStep: Hashable, Sendable {
    public var step: Step
    public var start, end: Double
    /// Grams before and after.
    public var from, to: Double
    /// Nothing comes after it.
    public var isLast = false
    /// False when a stage before it doesn't say how long it usually lasts. Then the start is no time to show.
    public var knowsStart = true
    /// What ends a stage, in one sentence.
    public var ending: String { step.endingWords(isLast: isLast) }
    public init(step: Step, start: Double, end: Double, from: Double, to: Double) {
        self.step = step; self.start = start; self.end = end; self.from = from; self.to = to
    }
}
