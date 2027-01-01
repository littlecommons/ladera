import Foundation

/// One of a machine's own fixed steps of heat, as somebody standing in front of it would say it: "three lights".
public struct HeatLevel: Codable, Hashable, Sendable {
    public var name: String
    /// About what it reaches.
    public var celsius: Double
    public init(_ name: String, _ celsius: Double) { self.name = name; self.celsius = celsius }
}

/// Where something sits in a portafilter.
public enum PuckPart: CaseIterable, Hashable, Sendable { case basket, under, top }

/// A basket, a paper or a screen, whether it is somebody's own or only named by a recipe.
public protocol PuckThing {
    var name: String { get }
    var use: Accessory.Use { get }
    /// Millimetres.
    var diameter: Double? { get }
    /// The narrower lower part of a step-down basket, where the coffee is.
    var innerDiameter: Double? { get }
    /// Grams of coffee it is made for.
    var doses: Span? { get }
    var place: Accessory.Place? { get }
}

public extension PuckThing {
    /// Papers go under the coffee and screens on top, unless somebody says otherwise.
    var part: PuckPart? {
        switch use {
        case .basket: .basket
        case .paperFilter: place == .top ? .top : .under
        case .puckScreen: place == .under ? .under : .top
        default: nil
        }
    }
    /// How wide the coffee is in it.
    var bed: Double? { innerDiameter ?? diameter }
    /// "58 to 49 mm". Nil when nobody said, or when its name says it already.
    var sizeWords: String? {
        let all = [diameter, innerDiameter].compactMap { $0 }.map { Words.number($0) }
        return all.isEmpty || all.allSatisfy(name.contains) ? nil : all.joined(separator: tr(" to ")) + " mm"
    }
}
extension Accessory: PuckThing {}
extension UsedAccessory: PuckThing {}

public extension Setup {
    func parts(_ p: PuckPart) -> [UsedAccessory] { accessories.filter { $0.part == p } }
    var basket: UsedAccessory? { parts(.basket).first }
    /// What is in the basket in words, one row for each place, and everything else together. Nil keeps a row empty.
    var accessoryRows: [(name: String, value: String?)] {
        func words(_ p: PuckPart?) -> String? {
            let all = accessories.filter { $0.part == p }.map { u in u.words + (u.sizeWords.map { ", \($0)" } ?? "") }
            return all.isEmpty ? nil : all.joined(separator: ", ")
        }
        return [(tr("basket"), words(.basket)), (tr("under the coffee"), words(.under)), (tr("on top of the coffee"), words(.top)), (tr("also used"), words(nil))]
    }
    /// Puts something in its place. There is only one basket.
    mutating func put(_ a: Accessory, _ p: PuckPart) {
        var u = UsedAccessory(a)
        if p == .basket { accessories.removeAll { $0.part == .basket } } else { u.place = p == .top ? .top : .under }
        if !accessories.contains(where: { $0.id == u.id && $0.part == p }) { accessories.append(u) }
    }
    mutating func takeOut(_ u: UsedAccessory) { if let i = accessories.firstIndex(of: u) { accessories.remove(at: i) } }
    /// Why this much coffee doesn't suit the basket.
    func doubt(dose: Double?) -> String? {
        guard let dose, let b = basket, let fits = b.doses, !fits.contains(dose) else { return nil }
        return tr("\(Words.number(dose)) g is \(dose > fits.high ? tr("more") : tr("less")) than \(b.name) is made for, \(Words.number(fits.low)) to \(Words.number(fits.high)) g")
    }
}

public extension Brewer {
    /// The same one, by its id, or by the name or model somebody wrote.
    func isSame(as l: Link?) -> Bool {
        guard let l else { return false }
        return l.id == id || [name, model].contains { $0?.compare(l.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }
    /// The same one in the list of common machines. It fills in what nobody has said about this one.
    private var listed: Brewer? { isMachine ? (Preset.machines.first { $0.id == id } ?? Preset.machines.first { [name, model].contains($0.name) })?.item as? Brewer : nil }
    /// Its own steps of heat, from cool to hot.
    var heatLevels: [HeatLevel] { (abilities?.levels ?? listed?.abilities?.levels ?? []).sorted { $0.celsius < $1.celsius } }
    /// The water comes from a kettle, so the machine's heat isn't the water's.
    var takesKettle: Bool { abilities?.takesKettle ?? listed?.abilities?.takesKettle ?? false }
    /// How wide the coffee is in the basket it comes with, when that is said in millimetres.
    var basketSize: Double? { basket.flatMap { t in t.matches(of: /\d+([.,]\d+)?/).compactMap { Double($0.0.replacing(",", with: ".")) }.last { (30...75).contains($0) } } }
}

public extension Setup {
    /// A basket of another width than the machine takes can't go in.
    func tooWide(for machine: Brewer) -> UsedAccessory? {
        guard let b = basket, let d = b.diameter, let own = machine.basketSize, abs(d - own) >= 1.5 else { return nil }
        return b
    }
    /// What can really be used in this machine.
    func fitted(to machine: Brewer) -> Setup { var s = self; if let b = tooWide(for: machine) { s.takeOut(b) }; return s }
}

// MARK: - Get ready

/// One thing to do before the brew.
public struct ReadyLine: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable { case heat, kettle, basket, under, top, note }
    public var kind: Kind
    public var text: String
    /// The number behind it, or how sure it is.
    public var detail: String?
    public var id: String { "\(kind) \(text)" }
    public init(_ kind: Kind, _ text: String, _ detail: String? = nil) { self.kind = kind; self.text = text; self.detail = detail }
}

public extension Recipe {
    /// What it was made on. Everything written only for that machine belongs to this one.
    var madeOn: Link? { madeFor ?? setup.brewer }
    var hasMachineNotes: Bool { !machineNotes.isEmpty || steps.contains { $0.machineNote != nil } }
    /// Whether what is written for one machine holds on this one.
    func notesHold(on machine: Brewer?) -> Bool { machine?.isSame(as: madeOn) ?? false }
    /// It says more about its equipment than a name.
    var isParticular: Bool { hasMachineNotes || setup.heatLevel != nil || setup.accessories.contains { $0.part != nil } }

    /// When a recipe moves to another machine, what was written for the old one stays with the old one.
    mutating func keepNotes(on old: Link?) {
        guard hasMachineNotes else { madeFor = nil; return }
        let was = madeFor ?? old
        madeFor = was == nil || was == setup.brewer || was?.id != nil && was?.id == setup.brewer?.id ? nil : was
    }

    /// What to have ready, in the order it is done. `now` is what is really used, which may not be what the recipe names.
    func ready(on machine: Brewer?, with now: Setup? = nil, temperature heat: Double? = nil) -> [ReadyLine] {
        // On another machine what doesn't go in is said among the differences. On its own it stays here, with a word about it.
        let isOwn = machine?.isSame(as: madeOn) ?? true, given = now ?? setup, now = isOwn ? given : machine.map { given.fitted(to: $0) } ?? given, wants = heat ?? temperature
        var out: [ReadyLine] = [], notes = notesHold(on: machine) ? machineNotes : []
        let isShot = method.weighsBeverage, levels = isShot ? machine?.heatLevels ?? [] : []
        // Somebody's own words about a step of heat only need the number beside them.
        let own = notes.firstIndex { n in levels.contains { n.localizedStandardContains($0.name) } }
        if let own, let l = levels.last(where: { notes[own].localizedStandardContains($0.name) }) { out.append(ReadyLine(.heat, notes.remove(at: own), tr("about \(Words.number(l.celsius)) °C"))) }
        else if isShot, let machine {
            if let l = levels.first(where: { $0.name == now.heatLevel }) { out.append(ReadyLine(.heat, tr("heat it to \(l.name)"), tr("about \(Words.number(l.celsius)) °C"))) }
            else if !levels.isEmpty { if let wants, let l = Self.nearest(levels, to: wants) { out.append(ReadyLine(.heat, tr("heat it to \(l.name)"), tr("about \(Words.number(l.celsius)) °C") + (l.celsius == wants ? "" : tr(", its nearest to \(Words.number(wants)) °C")))) } }
            else if let wants, !machine.takesKettle {
                if let a = machine.abilities {
                    if a.setsTemperature {
                        let to = a.temperature.map { min(max(wants, $0.low), $0.high) } ?? wants
                        out.append(ReadyLine(.heat, tr("set it to \(Words.number(to)) °C"), to == wants ? nil : tr("its nearest to \(Words.number(wants)) °C")))
                    }
                } else { out.append(ReadyLine(.heat, tr("set it to \(Words.number(wants)) °C"), tr("if this machine can be set"))) }
            }
        }
        if isShot, let machine, machine.takesKettle, let wants { out.append(ReadyLine(.kettle, tr("water from the kettle at \(Words.number(wants)) °C"))) }
        out += notes.map { ReadyLine(.note, $0) }
        if isShot {
            if let b = now.basket {
                let misfit = machine.flatMap { now.tooWide(for: $0) == nil ? nil : $0.basketSize }.map { tr("may not go in, this machine takes \(Words.number($0)) mm") }
                out.append(ReadyLine(.basket, b.name, [b.sizeWords, misfit].compactMap { $0 }.joined(separator: ", ").nonEmptyLine))
            }
            out += now.parts(.under).map { ReadyLine(.under, $0.name, tr("under the coffee") + ($0.sizeWords.map { ", \($0)" } ?? "")) }
            out += now.parts(.top).map { ReadyLine(.top, $0.name, tr("on top of the coffee") + ($0.sizeWords.map { ", \($0)" } ?? "")) }
        }
        return out
    }
    private static func nearest(_ levels: [HeatLevel], to t: Double) -> HeatLevel? { levels.min { abs($0.celsius - t) < abs($1.celsius - t) } }
}

// MARK: - On another machine

/// Something that isn't as it was where the recipe was made.
public struct MachineDifference: Hashable, Identifiable, Sendable {
    /// Where it comes from. A guess never looks like more than that.
    public enum Basis: String, Sendable { case known, calculated, guess }
    public var text: String
    public var basis: Basis
    public var id: String { text }
    public init(_ basis: Basis, _ text: String) { self.basis = basis; self.text = text }
}

public extension Recipe {
    private func beds(on machine: Brewer, with now: Setup, made: Brewer?) -> (was: Double, now: Double)? {
        guard method.weighsBeverage, let a = setup.basket?.bed ?? made?.basketSize, let b = now.basket?.bed ?? machine.basketSize else { return nil }
        // 58 and 58.5 are the same basket to anybody.
        return abs(a - b) >= 1.5 ? (a, b) : nil
    }

    /// What is different for someone who follows it on this machine, with this basket. `made` is the machine it was made on.
    func differences(on machine: Brewer, with now: Setup, made: Brewer?) -> [MachineDifference] {
        guard method.weighsBeverage else { return [] }
        var out: [MachineDifference] = []
        if let b = now.tooWide(for: machine), let own = machine.basketSize { out.append(.init(.known, tr("the \(b.name) doesn't go in. this machine takes \(Words.number(own)) mm"))) }
        let now = now.fitted(to: machine)
        if let b = beds(on: machine, with: now, made: made) {
            out.append(.init(.known, tr("the coffee is \(Words.number(b.now)) mm wide here, not \(Words.number(b.was)) mm")))
            let deep = (b.was / b.now) * (b.was / b.now)
            out.append(.init(.calculated, tr("the same coffee lies about \(Words.number(abs(1 - deep) * 100, 0))% \(deep < 1 ? tr("less deep") : tr("deeper"))")))
            out.append(.init(.guess, tr("so the grind and the flow won't carry over exactly. it probably wants a \(deep < 1 ? tr("finer") : tr("coarser")) grind")))
        }
        for p in PuckPart.allCases where p != .basket || beds(on: machine, with: now, made: made) == nil {
            for u in setup.parts(p) where !now.parts(p).contains(where: { $0.id != nil && $0.id == u.id || $0.name == u.name }) && (p != .basket || now.basket == nil) {
                out.append(.init(.known, tr("it was made with \(u.name)") + (p == .under ? tr(" under the coffee") : p == .top ? tr(" on top") : "")))
            }
        }
        if !machine.isSame(as: madeOn) {
            if let t = temperature, let a = machine.abilities, !a.setsTemperature, !machine.takesKettle { out.append(.init(.known, tr("it wants \(Words.number(t)) °C, and this machine has no temperature to set"))) }
            if steps.contains(where: { $0.pressure != nil }), let a = machine.abilities, !a.hasGauge, !a.takesSensor, a.setsPressure { out.append(.init(.known, tr("nothing on this machine shows the pressure"))) }
        }
        return out + machine.misfits(self).map { .init(.known, $0) }
    }

    /// The recipe changed so that it can be followed on another machine, and what was changed. This one stays as it is.
    /// `keepsDepth` changes the coffee so that it lies as deep as it did.
    func adapted(to machine: Brewer, with now: Setup, made: Brewer?, keepsDepth: Bool) -> (recipe: Recipe, lines: [MachineDifference]) {
        var r = self, lines: [MachineDifference] = []
        func g(_ v: Double) -> String { Words.number(v) + " g" }
        func tenth(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        r.setup.brewer = Link(id: machine.id, name: machine.name); r.setup.heatLevel = nil
        var now = now.fitted(to: machine)
        // Said out loud, because a variation that leaves the basket out would keep the recipe's.
        if setup.basket != nil, now.basket == nil {
            var own = UsedAccessory(name: machine.basketSize.map { tr("\(Words.number($0)) mm basket") } ?? tr("its own basket"), use: .basket); own.diameter = machine.basketSize
            now.accessories.insert(own, at: 0)
        }
        let beds = beds(on: machine, with: now, made: made)
        // What sits in the basket has to be as wide as it.
        let bed = now.basket?.bed ?? machine.basketSize, wide = now.basket?.diameter ?? bed
        r.setup.accessories = now.accessories.map { u in
            guard let p = u.part, p != .basket, let d = u.diameter, let bed, abs(d - bed) > 1.5, wide.map({ abs(d - $0) > 1.5 }) ?? true else { return u }
            var n = UsedAccessory(name: u.use == .paperFilter ? tr("paper filter") : tr("puck screen"), use: u.use); n.place = u.place; n.diameter = bed
            lines.append(.init(.known, tr("the \(u.name) doesn't fit. it takes one of \(Words.number(bed)) mm")))
            return n
        }
        // The coffee, with the cup at the same ratio.
        var dose = r.dose
        if keepsDepth, let beds { dose = tenth(dose * (beds.now / beds.was) * (beds.now / beds.was)) }
        if let fits = now.basket?.doses, !fits.contains(dose) { dose = min(max(dose, fits.low), fits.high); lines.append(.init(.known, tr("\(g(dose)) of coffee, because the basket takes \(Words.number(fits.low)) to \(g(fits.high))"))) }
        else if dose != r.dose { lines.append(.init(.calculated, tr("\(g(dose)) of coffee instead of \(g(r.dose)), so it lies as deep"))) }
        if let cup = r.yield, cup > 0 {
            var out = tenth(cup * dose / r.dose)
            if let most = machine.abilities?.most, out > most { let part = most / out; out = most; dose = tenth(dose * part); lines.append(.init(.known, tr("\(g(out)) in the cup from \(g(dose)), because it makes \(Words.number(most)) ml at most"))) }
            else if out != cup { lines.append(.init(.calculated, tr("\(g(out)) in the cup instead of \(g(cup)), the same ratio"))) }
            r = r.scaled(to: out)
        }
        r.dose = dose
        if dose > self.dose, now.basket?.doses == nil { lines.append(.init(.guess, tr("check that \(g(dose)) fits in its basket"))) }
        if let a = machine.abilities {
            let bars = r.steps.compactMap(\.pressure).flatMap(\.points).map(\.value).max()
            if a.setsPressure, let high = a.pressure?.high, let bars, bars > high {
                r.steps = r.steps.map { old in
                    var s = old
                    if let c = old.pressure { s.pressure?.points = c.points.map { .init($0.at, min($0.value, high)) } }
                    s.advancePressure = old.advancePressure.map { min($0, high) }
                    s.until = old.until.map { $0.when.needsPressure ? Ending($0.when, $0.value.map { min($0, high) }) : $0 }
                    return s
                }
                lines.append(.init(.known, tr("no more than \(Words.number(high)) bar, the most it goes to")))
            } else if !a.setsPressure, bars != nil {
                for i in r.steps.indices {
                    r.steps[i].pressure = nil
                    if r.steps[i].until.contains(where: { $0.when.needsPressure }) { let rest = r.steps[i].endings.filter { !$0.when.needsPressure }; r.steps[i].end(when: rest); continue }
                    if r.steps[i].advance == .pressure { r.steps[i].duration = r.steps[i].target == nil ? r.steps[i].limit : r.steps[i].duration; r.steps[i].advance = nil; r.steps[i].advancePressure = nil; r.steps[i].longest = nil }
                }
                lines.append(.init(.known, tr("no pressure to follow, because this machine can't set it")))
            }
            if a.setsTemperature, !machine.takesKettle, let t = r.temperature, let range = a.temperature, !range.contains(t) { let to = min(max(t, range.low), range.high); r.temperature = to; lines.append(.init(.known, tr("\(Words.number(to)) °C, its nearest to \(Words.number(t)) °C"))) }
        }
        if let beds, !keepsDepth || abs(dose / self.dose - (beds.now / beds.was) * (beds.now / beds.was)) > 0.05 { lines.append(.init(.guess, tr("the grind stays as it was for now. it probably wants to be \(beds.now > beds.was ? tr("finer") : tr("coarser"))"))) }
        else { lines.append(.init(.guess, tr("the grind stays as it was. try it, and change it by taste"))) }
        r.keepNotes(on: madeOn)
        return (r, lines)
    }
}

private extension String { var nonEmptyLine: String? { isEmpty ? nil : self } }
