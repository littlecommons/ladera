import Foundation

/// A recipe with small changes, for one coffee or one day of a calendar. It keeps only what differs, so it stays
/// under its recipe instead of becoming another one. What the recipe says elsewhere holds for it too, also later.
public struct Variation: Item {
    public static let kind = ItemKind.variation
    public var id = UUID()
    /// May be empty. Then the day or the coffee names it.
    public var name = ""
    /// The recipe it changes.
    public var base: Link
    public var coffee: Link?
    /// A calendar, and the day in it.
    public var collection: Link?
    public var number: Int?
    public var dose, water, yield, temperature: Double?
    /// Nought means none, where the recipe has some.
    public var ice, addedWater: Double?
    public var time: Span?
    /// Only what is different.
    public var setup = Setup()
    public var steps: [StepChange] = []
    /// All the steps, when they differ by more than their values. They replace the recipe's.
    public var ownSteps: [Step] = []
    /// What to do on its machine before the brew. An empty list means nothing, where the recipe has some.
    public var machineNotes: [String]?
    public var source: Source?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?

    public init(of recipe: Recipe) { base = Link(id: recipe.id, name: recipe.name) }
    public init(base: Link) { self.base = base }
    public var title: String { name.isEmpty ? number.map { tr("day \($0)") } ?? coffee?.name ?? tr("variation") : name }
    /// It says the same as its recipe.
    public var isPlain: Bool { dose == nil && water == nil && yield == nil && temperature == nil && ice == nil && addedWater == nil && time == nil && setup == Setup() && steps.isEmpty && ownSteps.isEmpty && machineNotes == nil }
}

/// What is different about one step of the recipe.
public struct StepChange: Codable, Hashable, Sendable {
    /// The id of the step.
    public var step: UUID
    /// The step is left out. A swirl or stir becomes a wait of the same length, so everything after it keeps its time.
    public var skip = false
    public var name: String?
    public var start, duration, target: Double?
    public var flow: FlowTarget?
    public var temperature: Double?
    public var style: String?
    public var height: Span?
    public var action: Step.Action?
    public var strength: Step.Strength?
    public var pressure, flowCurve: Curve?
    public var lever: String?
    public var advance: Step.Advance?
    public var advancePressure, longest: Double?
    /// Everything that ends the stage. An empty list goes back to the fields above.
    public var until: [Ending]?
    public var note, machineNote: String?
    public init(_ step: UUID) { self.step = step }
    var isEmpty: Bool { self == StepChange(step) }

    /// Everything but the times.
    func apply(to s: inout Step) {
        s.name = name ?? s.name; s.target = target ?? s.target; s.flow = flow ?? s.flow; s.temperature = temperature ?? s.temperature; s.style = style ?? s.style; s.height = height ?? s.height
        s.action = action ?? s.action; s.strength = strength ?? s.strength; s.pressure = pressure ?? s.pressure; s.flowCurve = flowCurve ?? s.flowCurve
        s.lever = lever ?? s.lever; s.advance = advance ?? s.advance; s.advancePressure = advancePressure ?? s.advancePressure; s.longest = longest ?? s.longest; s.note = note ?? s.note; s.machineNote = machineNote ?? s.machineNote
        s.duration = duration ?? s.duration
        // Whoever changes one of the older fields means it, also where the recipe has a whole list.
        if let until {
            // A new list says everything. What the recipe's own said is gone with it.
            if !until.isEmpty { s.target = target; s.longest = longest; s.advancePressure = advancePressure }
            s.until = until; s.settle()
        }
        else if advance != nil { s.until = [] }
        else { s.settle(changed: Set([(target != nil, Ending.When.weight), (advancePressure != nil, .pressureOver), (longest != nil || duration != nil && s.until.first?.when == .time, .time)].filter(\.0).map(\.1))) }
    }
}

private func tenth(_ v: Double) -> Double { (v * 10).rounded() / 10 }

public extension Recipe {
    /// The whole recipe with a variation's changes in it, ready to be followed. It keeps the recipe's id and name.
    func with(_ v: Variation) -> Recipe {
        var r = self
        if let c = v.coffee { r.coffee = c }
        if let out = method.weighsBeverage ? v.yield : (water == nil ? v.yield ?? v.water : v.water) { r = r.scaled(to: out) }
        if !method.weighsBeverage, water != nil, let y = v.yield { r.yield = y }
        r.dose = v.dose ?? r.dose; r.temperature = v.temperature ?? r.temperature
        if let i = v.ice { r.ice = i > 0 ? i : nil }
        if let a = v.addedWater { r.addedWater = a > 0 ? a : nil }
        r.setup = Setup(filling: v.setup, from: r.setup)
        if let own = v.machineNotes { r.machineNotes = own; if v.setup.brewer != nil { r.madeFor = nil; for i in r.steps.indices { r.steps[i].machineNote = nil } } }
        if v.machineNotes == nil || v.setup.brewer == nil { r.keepNotes(on: madeOn) }
        var late = 0.0
        if !v.ownSteps.isEmpty { r.steps = v.ownSteps }
        else if !v.steps.isEmpty {
            let changes = Dictionary(v.steps.map { ($0.step, $0) }, uniquingKeysWith: { $1 })
            r.steps = r.steps.compactMap { old in
                var s = old
                let c = changes[old.id]
                c?.apply(to: &s)
                // A longer wait moves everything after it, unless the variation says when that begins.
                if let start = c?.start { if let was = old.start { late = start - was }; s.start = start } else if let was = old.start { s.start = tenth(was + late) }
                if let length = c?.duration { if let was = old.duration { late += length - was }; s.duration = length }
                guard c?.skip == true else { return s }
                guard s.kind == .handsOn else { late -= s.duration ?? 0; return nil }
                var rest = Step(.wait, start: s.start, duration: s.duration); rest.id = s.id
                return rest
            }
        }
        if let t = v.time { r.time = t } else if abs(late) >= 0.5, let t = r.time { r.time = Span(max(t.low + late.rounded(), 0), max(t.high + late.rounded(), 0)) }
        return r
    }

    /// A recipe of its own, made from a variation. Nothing ties it to the old one but where it says it came from.
    func own(from v: Variation) -> Recipe {
        var r = with(v)
        r.id = UUID(); r.name = "\(name), \(v.title)"; r.version = 1; r.parent = nil; r.favorite = false
        r.validated = false; r.validationNote = nil; r.archived = nil; r.created = .now; r.updated = .now
        r.changes = tr("made from a variation of \(name)"); if let s = v.source { r.source = s }
        r.steps = r.steps.map { var s = $0; s.id = UUID(); return s }
        return r
    }
}

public extension Variation {
    /// Takes in a complete recipe that someone changed, and keeps only what isn't in the recipe underneath.
    mutating func take(_ new: Recipe, over base: Recipe) {
        dose = new.dose == base.dose ? nil : new.dose
        temperature = new.temperature == base.temperature ? nil : new.temperature
        water = new.water == base.water ? nil : new.water
        yield = new.yield == base.yield ? nil : new.yield
        setup = new.setup.different(from: base.setup)
        if new.coffee != base.coffee { coffee = new.coffee }
        time = nil; steps = []; ownSteps = []; ice = nil; addedWater = nil
        machineNotes = new.machineNotes == base.machineNotes ? nil : new.machineNotes
        let plain = base.with(self)
        if plain.ice != new.ice { ice = new.ice ?? 0 }
        if plain.addedWater != new.addedWater { addedWater = new.addedWater ?? 0 }
        if plain.steps != new.steps {
            if plain.steps.map(\.id) == new.steps.map(\.id), plain.steps.map(\.kind) == new.steps.map(\.kind) {
                var late = 0.0
                for (old, s) in zip(plain.steps, new.steps) {
                    var c = StepChange(old.id)
                    func own<T: Equatable>(_ a: T?, _ b: T?) -> T? { a == b ? nil : b }
                    c.name = own(old.name, s.name); c.target = own(old.target, s.target); c.flow = own(old.flow, s.flow); c.temperature = own(old.temperature, s.temperature); c.style = own(old.style, s.style); c.height = own(old.height, s.height)
                    c.action = own(old.action, s.action); c.strength = own(old.strength, s.strength); c.pressure = own(old.pressure, s.pressure); c.flowCurve = own(old.flowCurve, s.flowCurve)
                    c.lever = own(old.lever, s.lever); c.advance = own(old.advance, s.advance); c.advancePressure = own(old.advancePressure, s.advancePressure); c.longest = own(old.longest, s.longest); c.until = own(old.until, s.until); c.note = own(old.note, s.note); c.machineNote = own(old.machineNote, s.machineNote)
                    if old.start.map({ tenth($0 + late) }) != s.start { c.start = s.start; if let was = old.start, let now = s.start { late = now - was } }
                    if old.duration != s.duration { c.duration = s.duration; if let was = old.duration, let now = s.duration { late += now - was } }
                    if !c.isEmpty { steps.append(c) }
                }
            }
            // Something was added, removed, moved or emptied. Then the steps are kept whole.
            if base.with(self).steps != new.steps { steps = []; ownSteps = new.steps }
        }
        if base.with(self).time != new.time { time = new.time }
    }

    /// The same changes on a newer version of the recipe, whose steps have other ids.
    func moved(from old: Recipe, to new: Recipe) -> Variation {
        var v = self
        v.base = Link(id: new.id, name: new.name)
        guard !steps.isEmpty else { return v }
        let known = Dictionary(old.steps.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mapped = steps.compactMap { c -> StepChange? in
            guard let i = known[c.step], new.steps.indices.contains(i), new.steps[i].kind == old.steps[i].kind, new.steps.count == old.steps.count else { return nil }
            var c = c; c.step = new.steps[i].id; return c
        }
        if mapped.count == steps.count { v.steps = mapped } else { v.steps = []; v.ownSteps = old.with(self).steps }
        return v
    }
}

/// One value that isn't what the recipe says, in words. A brew keeps these, so it can say what was changed even
/// when the recipe is gone.
public struct FieldChange: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var from, to: String?
    public init(_ name: String, from: String?, to: String?) { self.name = name; self.from = from; self.to = to }
    public var id: String { name }
    /// A few words that stand on their own: "96 °C", "grind 56", "bloom to 50 g".
    public var short: String {
        guard let to else { return tr("no \(name)") }
        return switch name {
        case tr("temperature"): to
        case tr("coffee"): tr("\(to) coffee")
        case tr("water"): tr("\(to) water")
        case tr("ice"): tr("\(to) ice")
        case tr("in the cup"): tr("\(to) in the cup")
        case tr("water added after"): tr("\(to) water added after")
        default: "\(name) \(to)"
        }
    }
}

public extension Recipe {
    /// Everything someone following it would notice, value by value.
    func changes(to new: Recipe) -> [FieldChange] {
        func n(_ v: Double?, _ unit: String, _ digits: Int = 1) -> String? { v.map { Words.number($0, digits) + (unit.isEmpty ? "" : " " + unit) } }
        var out: [FieldChange] = []
        func add(_ name: String, _ a: String?, _ b: String?) { if a != b { out.append(FieldChange(name, from: a, to: b)) } }
        add(tr("coffee"), n(dose, "g"), n(new.dose, "g"))
        add(tr("water"), n(water, "g"), n(new.water, "g")); add(tr("in the cup"), n(yield, "g"), n(new.yield, "g"))
        // With another amount these change along, like the pours.
        let part = new.output.flatMap { out in output.map { $0 > 0 ? out / $0 : 1 } } ?? 1
        for (name, a, b) in [(tr("ice"), ice, new.ice), (tr("water added after"), addedWater, new.addedWater)] where a.map({ ($0 * part).rounded() }) != b { add(name, n(a, "g"), n(b, "g")) }
        add(tr("temperature"), n(temperature, "°C"), n(new.temperature, "°C"))
        out += setup.changes(to: new.setup)
        add(tr("on the machine"), machineNotes.isEmpty ? nil : machineNotes.joined(separator: ", "), new.machineNotes.isEmpty ? nil : new.machineNotes.joined(separator: ", "))
        guard steps.map(\.kind) == new.steps.map(\.kind) else { add(tr("steps"), "\(steps.count)", tr("\(new.steps.count), changed")); return out }
        var late = 0.0, pours = 0
        // With another amount every pour changes along. That is one change, not five.
        let same = new.output.map { scaled(to: $0) }.flatMap { $0.steps.count == steps.count ? $0 : nil } ?? self
        for (i, (a, b)) in zip(same.steps, new.steps).enumerated() {
            if a.kind == .pour { pours += 1 }
            let before = steps[..<i].last { $0.kind == .pour }?.name
            let label = switch a.kind {
            case .pour: a.name ?? tr("pour \(pours)")
            case .wait: (a.name ?? before).map { tr("\($0) wait") } ?? tr("wait")
            case .handsOn: a.name ?? (a.action ?? .swirl).words
            case .drawdown: tr("drawdown")
            case .stage: a.name ?? tr("stage \(i + 1)")
            }
            func step(_ x: String?, _ y: String?, _ what: String = "") { if x != y { out.append(FieldChange(what.isEmpty ? label : tr("\(label) \(what)"), from: x, to: y)) } }
            step(a.name, b.name, tr("name"))
            // A list of endings is one thing, also where it changes several fields.
            let hasList = !a.until.isEmpty || !b.until.isEmpty, plain = tr("by the recipe's clock")
            func words(_ s: Step) -> String { s.kind == .wait && s.until.isEmpty && s.advance != .manual ? plain : s.endings.words }
            if hasList { step(words(a), words(b), tr("goes on")) } else { step(n(a.target, "g"), n(b.target, "g"), tr("to")) }
            if a.kind != .drawdown, a.start.map({ tenth($0 + late) }) != b.start { step(a.start.map(Words.clock), b.start.map(Words.clock), tr("at")); if let x = a.start, let y = b.start { late = y - x } }
            step(n(a.duration, "s"), n(b.duration, "s")); if let x = a.duration, let y = b.duration { late += y - x }
            step(a.flow.map { n($0.target, "g/s")! }, b.flow.map { n($0.target, "g/s")! }, tr("flow"))
            step(n(a.temperature, "°C"), n(b.temperature, "°C"), tr("temperature"))
            step(a.height.map { "\(n($0.low, "")!)–\(n($0.high, "cm")!)" }, b.height.map { "\(n($0.low, "")!)–\(n($0.high, "cm")!)" }, tr("height"))
            func curve(_ c: Curve?, _ unit: String) -> String? { c.map { $0.points.map { n($0.value, "")! }.joined(separator: tr(" to ")) + " " + unit } }
            step(curve(a.pressure, "bar"), curve(b.pressure, "bar"), tr("pressure")); step(curve(a.flowCurve, "g/s"), curve(b.flowCurve, "g/s"), tr("flow in the cup"))
            step(a.handsWords, b.handsWords, tr("how"))
            step(a.style, b.style, tr("style")); step(a.lever, b.lever, tr("lever")); if !hasList { step(a.advance.map { tr(choice: $0.rawValue) }, b.advance.map { tr(choice: $0.rawValue) }, tr("ends")); step(n(a.longest, "s"), n(b.longest, "s"), tr("at the latest after")) }; step(a.note, b.note, tr("note")); step(a.machineNote, b.machineNote, tr("on the machine"))
        }
        return out
    }
}

public extension Setup {
    /// Only what `other` doesn't already say.
    func different(from other: Setup) -> Setup {
        var s = Setup()
        func own<T: Equatable>(_ a: T?, _ b: T?) -> T? { a == b ? nil : a }
        s.brewer = own(brewer, other.brewer); s.filter = own(filter, other.filter); s.grinder = own(grinder, other.grinder); s.burrs = own(burrs, other.burrs)
        s.grind = own(grind, other.grind); s.speed = own(speed, other.speed); s.slowFeeding = own(slowFeeding, other.slowFeeding); s.water = own(water, other.water)
        s.preinfusion = own(preinfusion, other.preinfusion); s.pressure = own(pressure, other.pressure)
        s.accessories = accessories == other.accessories ? [] : accessories; s.heatLevel = own(heatLevel, other.heatLevel)
        return s
    }

    /// The names `changes` uses for equipment and settings.
    static let changeNames: Set<String> = [tr("grind"), tr("grinder"), tr("burrs"), tr("speed"), tr("slow feeding"), tr("pre-infusion"), tr("pressure"), tr("brewer"), tr("heat"), tr("filter"), tr("water profile"), tr("basket"), tr("under the coffee"), tr("on top of the coffee"), tr("also used")]

    func changes(to new: Setup) -> [FieldChange] {
        func n(_ v: Double?, _ unit: String, _ digits: Int = 1) -> String? { v.map { Words.number($0, digits) + " " + unit } }
        let rows: [(String, String?, String?)] = [
            (tr("grind"), grind?.shownSetting, new.grind?.shownSetting), (tr("grinder"), grinder?.name, new.grinder?.name), (tr("burrs"), burrs, new.burrs), (tr("speed"), n(speed, "rpm", 0), n(new.speed, "rpm", 0)),
            (tr("slow feeding"), slowFeeding?.words, new.slowFeeding?.words), (tr("pre-infusion"), n(preinfusion, "s"), n(new.preinfusion, "s")), (tr("pressure"), n(pressure, "bar"), n(new.pressure, "bar")),
            (tr("brewer"), brewer?.name, new.brewer?.name), (tr("heat"), heatLevel, new.heatLevel),
            (tr("filter"), filter, new.filter), (tr("water profile"), water?.name, new.water?.name),
        ]
        return (rows + zip(accessoryRows, new.accessoryRows).map { ($0.name, $0.value, $1.value) }).filter { $0.1 != $0.2 }.map { FieldChange($0.0, from: $0.1, to: $0.2) }
    }
}

public extension Step.Action {
    /// What to do, in words. A brewer that opens when it stands on a cup has no lever to push.
    func words(on brewer: Brewer.Drain? = nil) -> String {
        switch self {
        case .swirl, .stir, .tap, .press: tr(choice: rawValue)
        case .openValve: brewer == .onCup ? tr("set it on the cup") : tr("open the valve")
        case .closeValve: brewer == .onCup ? tr("take it off the cup") : tr("close the valve")
        case .other: tr("hands on")
        }
    }
    var words: String { words() }
}

public extension Step {
    /// "gentle swirl". Empty for a step without hands.
    var handsWords: String { handsWords() }
    /// A brewer that holds its water until it stands on a cup has no valve to speak of.
    func handsWords(on brewer: Brewer.Drain? = nil) -> String {
        guard let action else { return "" }
        let words = action.words(on: brewer)
        return if let strength, action == .swirl || action == .stir { tr("\(tr(choice: strength.rawValue)) \(words)", "strength") } else { words }
    }
}

/// Numbers in sentences the Kit writes itself.
package enum Words {
    package static func number(_ v: Double, _ digits: Int = 1) -> String { v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Tongue.now.locale)) }
    /// Flow always has one decimal.
    package static func flow(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Tongue.now.locale)) }
    package static func clock(_ s: Double) -> String { let t = Int(s.rounded()); return "\(t / 60):\(t % 60 < 10 ? "0" : "")\(t % 60)" }
}

public extension Brew {
    /// What this brew did differently from its recipe: what a variation or another amount changed, and then what was
    /// set for this brew alone. Empty when the recipe was followed, or when there was none.
    var differences: [FieldChange] {
        guard let r = recipe else { return [] }
        var mine = changes
        func add(_ c: FieldChange) {
            // The value the recipe itself had stays the one it is compared with.
            if let i = mine.firstIndex(where: { $0.name == c.name }) { mine[i].to = c.to } else { mine.append(c) }
        }
        if let dose, abs(dose - r.dose) >= 0.25 { add(FieldChange(tr("coffee"), from: Words.number(r.dose) + " g", to: Words.number(dose) + " g")) }
        if let temperature, temperature != r.temperature { add(FieldChange(tr("temperature"), from: r.temperature.map { Words.number($0) + " °C" }, to: Words.number(temperature) + " °C")) }
        // Only settings somebody wrote down. A brew that names its equipment where the recipe names none hasn't changed it.
        for c in r.setup.changes(to: Setup(filling: setup, from: r.setup)) where c.from != nil || [tr("speed"), tr("slow feeding")].contains(c.name) { add(c) }
        return mine.filter { $0.from != $0.to }
    }
}

public extension Variation {
    /// Goes back to the recipe in one thing, and leaves everything else as it is.
    func undoing(_ change: FieldChange, over base: Recipe) -> Variation {
        let before = Set(base.changes(to: base.with(self)).map(\.name))
        var tries: [(inout Variation) -> Void] = [{ $0.dose = nil }, { $0.water = nil }, { $0.yield = nil }, { $0.temperature = nil }, { $0.ice = nil }, { $0.addedWater = nil }, { $0.time = nil }]
        tries += [{ $0.setup.brewer = nil }, { $0.setup.filter = nil }, { $0.setup.grinder = nil }, { $0.setup.burrs = nil }, { $0.setup.grind = nil }, { $0.setup.speed = nil }, { $0.setup.slowFeeding = nil },
                  { $0.setup.water = nil }, { $0.setup.preinfusion = nil }, { $0.setup.pressure = nil }, { $0.setup.heatLevel = nil }, { $0.machineNotes = nil }]
        for p in [PuckPart.basket, .under, .top, nil] { tries.append { if !$0.setup.accessories.isEmpty { $0.setup.accessories = $0.setup.accessories.filter { $0.part != p } + base.setup.accessories.filter { $0.part == p } } } }
        tries.append { $0.setup.accessories = [] }
        for i in steps.indices {
            tries += [{ $0.steps[i].name = nil }, { $0.steps[i].start = nil }, { $0.steps[i].duration = nil }, { $0.steps[i].target = nil }, { $0.steps[i].flow = nil }, { $0.steps[i].temperature = nil }, { $0.steps[i].style = nil }, { $0.steps[i].height = nil },
                      { $0.steps[i].action = nil; $0.steps[i].strength = nil }, { $0.steps[i].pressure = nil }, { $0.steps[i].flowCurve = nil }, { $0.steps[i].lever = nil }, { $0.steps[i].advance = nil }, { $0.steps[i].longest = nil }, { $0.steps[i].until = nil; $0.steps[i].target = nil; $0.steps[i].advance = nil; $0.steps[i].advancePressure = nil; $0.steps[i].longest = nil }, { $0.steps[i].note = nil }, { $0.steps[i].machineNote = nil }, { $0.steps[i].skip = false }]
        }
        tries += [{ $0.steps = [] }, { $0.ownSteps = [] }, { $0.steps = []; $0.ownSteps = [] }]
        // The try that takes away this change and the fewest others.
        var best = self, kept = -1
        for t in tries {
            var v = self; t(&v)
            let after = Set(base.changes(to: base.with(v)).map(\.name))
            guard !after.contains(change.name), after.isSubset(of: before), after.count > kept else { continue }
            best = v; kept = after.count
        }
        best.steps.removeAll(where: \.isEmpty)
        return best
    }
}
