import Foundation

extension BrewMethod {
    public var words: String {
        switch self { case .pourOver: tr("pour-over"); case .espresso: tr("espresso"); case .lowPressure: tr("low-pressure espresso"); case .soup: tr("SOUP shot"); case .turbo: tr("turbo shot"); case .lever: tr("lever profile"); case .custom: tr("other") }
    }
}

/// What someone calls a way to brew. The method underneath says what the scale weighs.
public struct BrewKind: Codable, Hashable, Sendable {
    public var method: BrewMethod
    /// Only for a kind the person wrote themselves.
    public var name: String?
    public init(_ method: BrewMethod, name: String? = nil) { self.method = method; self.name = name }
    /// One of the person's own.
    public init(named name: String, inTheCup: Bool) { self.init(inTheCup ? .espresso : .custom, name: name) }

    public var words: String { name ?? method.words }
    /// The list everyone starts with. It can be changed in settings.
    public static let usual: [BrewKind] = [BrewKind(.pourOver), BrewKind(.espresso), BrewKind(.soup), BrewKind(.turbo)]
    /// Everything that needs no name of its own.
    public static let known: [BrewKind] = BrewMethod.allCases.filter { $0 != .custom }.map { BrewKind($0) }
}

extension [BrewKind] {
    /// Adds a kind and gives back the one to use: an existing one when the words are the same.
    public mutating func add(_ kind: BrewKind) -> BrewKind {
        func same(_ k: BrewKind) -> Bool { k.words.compare(kind.words, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        if let mine = first(where: same) { return mine }
        let new = kind.name == nil ? kind : BrewKind.known.first(where: same) ?? kind
        append(new); return new
    }
}

extension Brew { public var brewKind: BrewKind { BrewKind(method, name: methodName) } }

extension Recipe {
    public var brewKind: BrewKind { BrewKind(method, name: methodName) }

    /// Something to begin with, so a new recipe is never empty. The numbers are ordinary ones, not anyone's recipe.
    public static func starter(_ method: BrewMethod = .pourOver) -> Recipe {
        func pour(_ name: String?, _ start: Double, _ duration: Double, _ target: Double) -> Step { var s = Step(.pour, name: name, start: start, duration: duration, target: target); s.flow = FlowTarget(5); return s }
        func stage(_ name: String, _ pressure: Curve, seconds: Double? = nil, grams: Double? = nil, lever: String? = nil) -> Step { var s = Step(.stage, name: name, duration: seconds, target: grams); s.pressure = pressure; s.lever = lever; return s }
        func shot(_ dose: Double, _ yield: Double, _ heat: Double, _ time: Span, _ steps: [Step]) -> Recipe { var r = Recipe(name: "", method: method, dose: dose); r.yield = yield; r.temperature = heat; r.time = time; r.steps = steps; return r }
        switch method {
        case .pourOver, .custom:
            var r = Recipe(name: "", method: method, dose: 15); r.water = 240; r.temperature = 94
            r.steps = [pour(tr("bloom"), 0, 10, 45), Step(.wait, start: 10, duration: 30), pour(nil, 40, 39, 240), Step(.drawdown, start: 79)]
            return r
        case .espresso: return shot(18, 36, 93, Span(25, 32), [stage(tr("soak"), .constant(3), seconds: 8), stage(tr("pull"), .constant(9), grams: 36)])
        case .lowPressure: return shot(18, 40, 93, Span(25, 40), [stage(tr("soak"), .constant(2), seconds: 8), stage(tr("pull"), .constant(5), grams: 40)])
        case .turbo: return shot(15, 40, 93, Span(12, 18), [stage(tr("pull"), .constant(6), grams: 40)])
        case .soup: return shot(18, 54, 94, Span(15, 30), [stage(tr("pull"), .constant(1), grams: 54)])
        case .lever: return shot(18, 36, 93, Span(28, 38), [stage(tr("soak"), .constant(3), seconds: 8, lever: tr("hold it down")), stage(tr("pull"), Curve(along: .yield, [.init(0, 9), .init(36, 5)]), grams: 36, lever: tr("let it rise by itself"))])
        }
    }

    public static func starter(_ kind: BrewKind) -> Recipe { var r = starter(kind.method); r.methodName = kind.name; return r }

    /// The steps are for what this kind weighs: pours for water, stages for a shot.
    public var stepsFitKind: Bool { steps.isEmpty || !steps.contains { method.weighsBeverage ? $0.kind == .pour || $0.kind == .drawdown : $0.kind == .stage } }

    /// Changes the kind. Whatever is still as the app filled it in changes along; what someone wrote stays.
    public mutating func become(_ kind: BrewKind) {
        let old = Recipe.starter(method), new = Recipe.starter(kind.method), isPlain = bareSteps == old.bareSteps
        if method != kind.method {
            if dose == old.dose { dose = new.dose }
            if water == old.water { water = new.water }
            if yield == old.yield { yield = new.yield }
            if temperature == old.temperature { temperature = new.temperature }
            if time == old.time { time = new.time }
        }
        method = kind.method; methodName = kind.name
        if isPlain, old.method != method { startOver() }
    }

    /// Plain steps for this kind, fitted to the amount.
    public mutating func startOver() {
        let new = Recipe.starter(method)
        steps = (output.map { new.scaled(to: $0) } ?? new).steps
    }

    private var bareSteps: [Step] { steps.map { var s = $0; s.id = Self.nobody; return s } }
    private static let nobody = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
}
