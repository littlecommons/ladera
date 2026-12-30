import Foundation
import Model

/// Puts brews side by side. It says what was different, and leaves why to the person.
public enum Comparison {
    public enum Alignment: String, CaseIterable, Sendable { case start, firstDrip, secondPour, end }

    /// Seconds to take off a brew's clock, or nil when it doesn't have that moment.
    public static func shift(_ brew: Brew, _ analysis: Analysis, to alignment: Alignment) -> Double? {
        switch alignment {
        case .start: brew.from
        case .firstDrip: brew.events.first { $0.kind == .firstDrip }?.at ?? analysis["firstDrip"].map { $0.value + (analysis.marks?.begin ?? analysis.marks?.firstPressure ?? brew.from) }
        case .secondPour: analysis.pours.count > 1 ? analysis.pours[1].from : nil
        case .end: brew.method.weighsBeverage ? analysis.marks?.end ?? analysis.marks?.flowEnd ?? brew.to : brew.to
        }
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public var name: String
        public var values: [String?]
        public var id: String { name }
        public init(name: String, values: [String?]) { self.name = name; self.values = values }
        public var differs: Bool { Set(values).count > 1 }
    }

    public static func rows(_ brews: [Brew]) -> [Row] {
        func n(_ v: Double?, _ unit: String, _ digits: Int = 1) -> String? { v.map { $0.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "en_US_POSIX"))) + (unit.isEmpty ? "" : " " + unit) } }
        func row(_ name: String, _ value: (Brew) -> String?) -> Row { Row(name: name, values: brews.map(value)) }
        func setup(_ b: Brew, _ key: KeyPath<Setup, String?>) -> String? { b.setup[keyPath: key] ?? b.recipe?.setup[keyPath: key] }
        func used(_ name: String) -> Row { row(name) { b in (b.setup.accessories.isEmpty ? b.recipe?.setup ?? b.setup : b.setup).accessoryRows.first { $0.name == name }?.value } }
        return [
            row("coffee") { $0.coffee?.name }, row("days since roast") { b in b.coffee?.daysSinceRoast.map { "\($0)" } }, row("days in the freezer") { b in b.coffee?.daysFrozen.map { "\($0)" } },
            row("recipe") { b in b.recipe.map { "\($0.name), version \($0.version)" + (b.variation.map { ", \($0.name)" } ?? "") } }, row("dose") { n($0.dose, "g") },
            row("water") { $0.method.weighsBeverage ? nil : n($0.recipe?.water, "g") }, row("ice") { n($0.ice?.grams ?? $0.recipe?.ice, "g") }, row("water added after") { n($0.addedWater?.grams ?? $0.recipe?.addedWater, "g") }, row("ratio") { n($0.ratio, "").map { "1:" + $0 } },
            row("aimed for") { n($0.targetRatio, "").map { "1:" + $0 } }, row("temperature") { n($0.temperature, "°C") }, row("pre-infusion") { n($0.setup.preinfusion, "s") }, row("pressure set") { n($0.setup.pressure, "bar") }, row("grinder") { $0.grinder?.name ?? $0.setup.grinder?.name ?? $0.recipe?.setup.grinder?.name },
            row("burrs") { $0.grinder?.burrs ?? setup($0, \.burrs) }, row("grind") { setup($0, \.grind) }, row("speed") { n($0.setup.speed ?? $0.recipe?.setup.speed, "rpm", 0) },
            row("slow feeding") { b in (b.setup.slowFeeding ?? b.recipe?.setup.slowFeeding).map { [$0.feeder, $0.setting].compactMap { $0 }.joined(separator: ", ") }.map { $0.isEmpty ? "yes" : $0 } ?? "no" },
            row("water profile") { $0.water?.name ?? $0.setup.water?.name ?? $0.recipe?.setup.water?.name }, row("brewer") { $0.brewer?.name ?? $0.setup.brewer?.name ?? $0.recipe?.setup.brewer?.name }, row("filter") { setup($0, \.filter) ?? $0.brewer?.filter },
            row("heat") { setup($0, \.heatLevel) }, used("basket"), used("under the coffee"), used("on top of the coffee"), used("also used"),
            row("pour flow") { b in let f = b.recipe?.steps.compactMap(\.flow?.target) ?? []; return f.isEmpty ? nil : f.map { $0.formatted(.number.precision(.fractionLength(1))) }.joined(separator: ", ") + " g/s" },
            row("pour temperature") { b in let own = b.recipe?.steps.filter { $0.kind == .pour } ?? []; return own.contains { $0.temperature != nil } ? own.map { n($0.temperature ?? b.recipe?.temperature, "") ?? "?" }.joined(separator: ", ") + " °C" : nil },
            row("pour height") { b in let h = b.recipe?.steps.compactMap(\.height) ?? []; return h.isEmpty ? nil : h.map { "\(n($0.low, "")!)–\(n($0.high, "")!)" }.joined(separator: ", ") + " cm" },
        ].filter { $0.values.contains { $0 != nil } }
    }

    /// Pour by pour, or stage by stage, as they really went.
    public static func parts(_ all: [Analysis]) -> [Row] {
        func n(_ v: Double, _ digits: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_US_POSIX"))) }
        func clock(_ s: Double) -> String { let t = Int(max(s, 0)); return "\(t / 60):\(t % 60 < 10 ? "0" : "")\(t % 60)" }
        let pours = (0..<(all.map(\.pours.count).max() ?? 0)).map { i in
            Row(name: "pour \(i + 1)", values: all.map { a in a.pours.indices.contains(i) ? { p in "\(clock(p.from)), to \(n(p.total)) g at \(n(p.averageFlow, 1)) g/s" }(a.pours[i]) : nil })
        }
        let stages = (0..<(all.compactMap { $0.stages.last.map { $0.id + 1 } }.max() ?? 0)).map { i in
            Row(name: "stage \(i + 1)", values: all.map { a in a.stages.first { $0.id == i }.map { s in [s.name, "\(n(s.duration)) s", s.averagePressure.map { "\(n($0, 1)) bar" }, s.gained.map { "\(n($0)) g" }].compactMap { $0 }.joined(separator: ", ") } })
        }
        return pours + stages.filter { $0.values.contains { $0 != nil } }
    }

    /// What changed between two recipes, field by field.
    public static func changes(from old: Recipe, to new: Recipe) -> [Row] {
        func brew(_ r: Recipe) -> Brew { var b = Brew(); b.recipe = r; b.dose = r.dose; b.temperature = r.temperature; b.method = r.method; b.setup = r.setup; return b }
        var rows = rows([brew(old), brew(new)]).filter { $0.differs && $0.name != "recipe" }
        rows.removeAll { $0.name == "ratio" }
        if old.brewKind != new.brewKind { rows.insert(Row(name: "kind", values: [old.brewKind.words, new.brewKind.words]), at: 0) }
        if old.ratio != new.ratio { rows.append(Row(name: "ratio", values: [old, new].map { $0.ratio.map { "1:" + $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US_POSIX"))) } })) }
        func bare(_ r: Recipe) -> [Step] { r.steps.map { var s = $0; s.id = Seeds.zero; return s } }
        if bare(old) != bare(new), !rows.contains(where: { $0.name.hasPrefix("pour") }) { rows.append(Row(name: "steps", values: ["\(old.steps.count)", "\(new.steps.count), changed"])) }
        return rows
    }
}
