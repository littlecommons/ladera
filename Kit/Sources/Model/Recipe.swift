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
    /// Grams of water poured, for pour-over.
    public var water: Double?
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
    /// The person brewed it and approved it themselves.
    public var validated = false
    public var validationNote: String?
    public var tags: [String] = []
    public var favorite = false
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?

    public init(name: String, method: BrewMethod = .pourOver, dose: Double) { self.name = name; self.method = method; self.dose = dose }
    public var title: String { name }
    /// Water or beverage for each gram of coffee.
    public var ratio: Double? {
        guard let out = method.weighsBeverage ? yield : (water ?? yield), dose > 0 else { return nil }
        return out / dose
    }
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
    public enum Action: String, Codable, CaseIterable, Sendable { case swirl, stir, tap, other }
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
    public var note: String?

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

public extension Recipe {
    /// Steps with every start worked out: a step without one begins when the step before it is planned to end.
    func plan() -> [PlannedStep] {
        var clock = 0.0, reached = 0.0
        return steps.enumerated().map { i, step in
            let start = step.start ?? clock
            var length = step.duration
            if length == nil, step.kind == .pour, let target = step.target, let flow = step.flow, flow.target > 0 { length = max(target - reached, 0) / flow.target }
            if length == nil, let next = steps.dropFirst(i + 1).first?.start { length = max(next - start, 0) }
            if length == nil, step.kind == .drawdown, let time { length = max(time.middle - start, 0) }
            let end = start + (length ?? 0)
            clock = end
            let from = reached
            if let target = step.target { reached = target }
            return PlannedStep(step: step, start: start, end: end, from: from, to: reached)
        }
    }

    /// Everything that would stop this recipe from being followed, in plain words.
    func problems() -> [String] {
        var found: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { found.append("it needs a name") }
        if !(dose > 0 && dose <= 500) { found.append("the dose must be between 0 and 500 g") }
        if let temperature, !(0...100).contains(temperature) { found.append("the temperature must be between 0 and 100 °C") }
        var clock = -Double.infinity, reached = 0.0
        for (i, step) in steps.enumerated() {
            let label = "step \(i + 1)"
            if let start = step.start { if start < clock { found.append("\(label) starts before the step before it") }; clock = start }
            if let d = step.duration, !(d >= 0 && d <= 86400) { found.append("\(label) has a length that can't be right") }
            if let target = step.target {
                if target < reached - 0.01 { found.append("\(label) goes to \(target.formatted()) g, less than the step before it") }
                reached = max(reached, target)
            }
            if step.kind == .pour, step.target == nil, step.duration == nil { found.append("\(label) is a pour without a weight or a length") }
            if step.kind == .handsOn, step.duration == nil { found.append("\(label) needs a length in seconds") }
            if let flow = step.flow, !(flow.target > 0 && flow.target <= 50) { found.append("\(label) has a flow that can't be right") }
            for curve in [step.pressure, step.flowCurve].compactMap({ $0 }) {
                if curve.points.isEmpty { found.append("\(label) has an empty target curve") }
                if zip(curve.points, curve.points.dropFirst()).contains(where: { $0.at > $1.at }) { found.append("\(label) has target points out of order") }
            }
            if let p = step.pressure?.points.map(\.value).max(), p > 20 { found.append("\(label) asks for more than 20 bar") }
        }
        if method == .pourOver, let water, reached > 0, abs(reached - water) > 1 { found.append("the pours add up to \(reached.formatted()) g, but the recipe says \(water.formatted()) g") }
        return found
    }

    /// A new version to change. The old one stays as it is.
    func nextVersion() -> Recipe {
        var copy = self
        copy.id = UUID(); copy.version = version + 1; copy.parent = Link(id: id, name: "\(name), version \(version)")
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
    public init(step: Step, start: Double, end: Double, from: Double, to: Double) {
        self.step = step; self.start = start; self.end = end; self.from = from; self.to = to
    }
}
