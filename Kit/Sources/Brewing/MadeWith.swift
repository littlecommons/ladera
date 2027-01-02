import Foundation
import Model

/// What a brew was made with, the way someone would tell it: the beans, the grind, the brewer. What says nothing is left out.
public struct MadeWith: Sendable, Identifiable {
    public var name: String
    public var facts: [(name: String, value: String)]
    public var id: String { name }

    public static func groups(_ b: Brew) -> [MadeWith] {
        func n(_ v: Double?, _ unit: String, _ digits: Int = 1) -> String? { v.map { Words.number($0, digits) + " " + unit } }
        func words(_ key: KeyPath<Setup, String?>) -> String? { b.setup[keyPath: key] ?? b.recipe?.setup[keyPath: key] }
        let c = b.coffee, setup = b.setup, asked = b.recipe?.setup
        func days(_ d: Int) -> String { d == 1 ? tr("one day") : tr("\(d) days") }
        let beans: [(String, String?)] = [
            (tr("coffee"), c?.name), (tr("roaster"), c?.roaster),
            (tr("roasted"), c?.daysSinceRoast.map { $0 == 0 ? tr("the same day") : tr("\(days($0)) before") }),
            (tr("in the freezer"), c?.daysFrozen.flatMap { $0 > 0 ? days($0) : nil }), (tr("beans"), c?.fromFrozen == true ? tr("straight from frozen") : nil),
            (tr("dose"), n(b.dose, "g")),
        ]
        let grinder = b.grinder?.name ?? setup.grinder?.name ?? asked?.grinder?.name, burrs = b.grinder?.burrs ?? words(\.burrs)
        let feeding = setup.slowFeeding ?? asked?.slowFeeding
        let grind: [(String, String?)] = [
            // Many people write the burrs into the name.
            (tr("grinder"), grinder), (tr("burrs"), burrs.flatMap { says(grinder, $0) ? nil : $0 }),
            (tr("grind"), words(\.grind)?.shownSetting), (tr("speed"), n(setup.speed ?? asked?.speed, "rpm", 0)),
            (tr("slow feeding"), feeding.map { f in [f.feeder, f.setting.map { tr("at \($0.shownSetting)") }, f.rate.map { Words.number($0, 2) + " g/s" }].compactMap { $0 }.joined(separator: ", ") }.map { $0.isEmpty ? tr("yes") : $0 }),
        ]
        let used = (setup.accessories.isEmpty ? asked ?? setup : setup).accessoryRows, brewer = b.brewer?.name ?? setup.brewer?.name ?? asked?.brewer?.name
        func part(_ name: String) -> String? { used.first { $0.name == name }?.value }
        let under = part(tr("under the coffee")), filter = words(\.filter) ?? b.brewer?.filter
        let brewing: [(String, String?)] = [
            (tr("brewer"), brewer), (tr("basket"), part(tr("basket"))), (tr("filter"), filter.flatMap { says(under, $0) ? nil : $0 }), (tr("under the coffee"), under), (tr("on top of the coffee"), part(tr("on top of the coffee"))),
            (tr("temperature"), n(b.temperature, "°C")), (tr("heat"), words(\.heatLevel)), (tr("pre-infusion"), n(setup.preinfusion, "s")), (tr("pressure set"), n(setup.pressure, "bar")),
            (tr("water"), b.water?.name ?? setup.water?.name ?? asked?.water?.name), (tr("also used"), part(tr("also used"))),
        ]
        func heights(_ s: Span) -> String { s.low == s.high ? Words.number(s.low) : "\(Words.number(s.low))–\(Words.number(s.high))" }
        let pours = b.recipe?.steps.filter { $0.kind == .pour } ?? [], high = pours.compactMap(\.height)
        let pouring: [(String, String?)] = [
            (tr("pour temperature"), pours.contains { $0.temperature != nil } ? pours.map { ($0.temperature ?? b.recipe?.temperature).map { Words.number($0) } ?? "?" }.joined(separator: ", ") + " °C" : nil),
            (tr("pour height"), high.isEmpty ? nil : (Set(high).count == 1 ? [high[0]] : high).map(heights).joined(separator: ", ") + " cm"),
        ]
        let measured = b.devices.map(name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return [(tr("beans"), beans), (tr("grind"), grind), (tr("brewer"), brewing + pouring), (tr("measured by"), [(tr("devices"), measured.isEmpty ? nil : measured.joined(separator: tr(" and ")))])].compactMap { name, all in
            let known = all.compactMap { f in f.1.flatMap { $0.isEmpty ? nil : (name: f.0, value: $0) } }
            return known.isEmpty ? nil : MadeWith(name: name, facts: known)
        }
    }

    /// A scale calls itself things like "TIMEMORE_Dot" or "BOOKOO_EM 123456". Then its model says it better. A name someone gave it stays.
    static func name(_ d: BrewDevice) -> String {
        let isRaw = d.name.contains("_") || d.name.contains(/\d{4,}/)
        return isRaw && !d.model.isEmpty ? d.model : d.name
    }

    /// Whether the words of `part` are all in `whole` already, whatever stands between them.
    static func says(_ whole: String?, _ part: String) -> Bool {
        func parts(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        guard let whole else { return false }
        let all = parts(whole), some = parts(part)
        return !some.isEmpty && some.allSatisfy(all.contains)
    }
}
