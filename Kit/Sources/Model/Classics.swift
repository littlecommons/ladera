import Foundation

/// Well-known ways to brew, to look through and add. None is in anyone's list until they add it.
/// The numbers are common ones; where they come from is in the project's notes. Ids never change, so adding twice can't double.
public struct Classic: Identifiable, Sendable {
    public let recipe: Recipe
    /// One sentence about why someone would make it.
    public let line: String
    public var id: UUID { recipe.id }

    public static let all: [Classic] = shots + pours

    public static let shots: [Classic] = {
        func shot(_ n: Int, _ name: String, _ method: BrewMethod, _ dose: Double, _ yield: Double, _ heat: Double, _ time: Span, grind: String, _ source: Source, _ line: String, _ stages: [(String, Double, Double?, Double?, Step.Advance?, String?)]) -> Classic {
            var r = Recipe(name: name, method: method, dose: dose); r.id = Seeds.id(5000 + n * 10); r.yield = yield; r.temperature = heat; r.time = time; r.intent = line; r.source = source; r.setup.grind = grind
            r.steps = stages.enumerated().map { i, s in
                var step = Step(.stage, name: s.0, duration: s.2, target: s.3); step.id = Seeds.id(5000 + n * 10 + i + 1); step.pressure = .constant(s.1); step.advance = s.4; step.note = s.5; return step
            }
            return Classic(recipe: r, line: line)
        }
        let common = Source(.community, credit: "a common way to make it")
        return [
            shot(1, "classic 1:2", .espresso, 18, 36, 93, Span(25, 30), grind: "fine", common, "the everyday espresso: twice the coffee's weight in the cup.", [("pull", 9, nil, 36, nil, nil)]),
            shot(2, "turbo", .turbo, 15, 40, 92, Span(12, 18), grind: "coarser than for espresso", Source(.community, credit: "after a study by Cameron and others, 2020", link: "https://pages.uoregon.edu/chendon/publications/2020/74.%20Matter,%20Espresso%20extraction.pdf"), "less coffee, a coarser grind and less pressure. quick, clear and even.", [("pull", 6, nil, 40, nil, nil)]),
            shot(3, "soup", .soup, 18, 54, 94, Span(15, 30), grind: "between espresso and pour-over", Source(.community, credit: "popularized by the Espresso Aficionados Discord and Lance Hedrick"), "hardly any pressure. for light roasts, closer to a strong filter coffee. some go up to 1:4.", [("soak", 1, 10, nil, .firstDrip, "wet the coffee very gently, until the first drops"), ("let it run", 1, nil, 54, nil, "never above 1 bar")]),
        ]
    }()

    public static let pours: [Classic] = {
        func pour(_ n: Int, _ name: String, _ dose: Double, _ water: Double, _ heat: Double, _ time: Span, grind: String, brewer: Preset?, _ line: String, _ pours: [(at: Double, takes: Double, to: Double)], last: String? = nil) -> Classic {
            var r = Recipe(name: name, dose: dose); r.id = Seeds.id(6000 + n * 100); r.water = water; r.temperature = heat; r.time = time; r.intent = line; r.setup.grind = grind
            r.source = Source(.community, credit: "a common way to make it")
            if let b = brewer { r.setup.brewer = Link(id: b.id, name: b.name); r.setup.filter = (b.item as? Brewer)?.filter }
            var steps: [Step] = [], from = 0.0
            for (i, p) in pours.enumerated() {
                var s = Step(.pour, name: i == 0 ? "bloom" : i == pours.count - 1 && pours.count > 2 ? "last pour" : nil, start: p.at, duration: p.takes, target: p.to)
                s.flow = FlowTarget(((p.to - from) / p.takes * 2).rounded() / 2); s.style = i == 0 ? "wet all the coffee" : "slow circles"; from = p.to; steps.append(s)
                let over = p.at + p.takes
                if i + 1 < pours.count { steps.append(Step(.wait, start: over, duration: pours[i + 1].at - over)) } else { steps.append(Step(.drawdown, start: over)) }
            }
            for i in steps.indices { steps[i].id = Seeds.id(6000 + n * 100 + i + 1) }
            r.steps = steps
            return Classic(recipe: r, line: line)
        }
        let v60 = Preset.brewers.first { $0.name == "Hario V60 02" }, wave = Preset.brewers.first { $0.name == "Kalita Wave 185" }
        return [
            pour(1, "one long pour", 15, 250, 94, Span(150, 180), grind: "medium-fine", brewer: v60, "a bloom and one steady pour. little to do and easy to repeat.", [(0, 10, 45), (40, 50, 250)]),
            pour(2, "five even pours", 15, 250, 93, Span(165, 195), grind: "medium", brewer: v60, "50 g every half minute. hard to get wrong.", [(0, 10, 50), (30, 10, 100), (60, 10, 150), (90, 10, 200), (120, 10, 250)]),
            pour(3, "flat bottom pulses", 20, 320, 94, Span(180, 210), grind: "medium-coarse", brewer: wave, "for a flat bottom like the Kalita Wave: small pours keep the bed even.", [(0, 10, 50), (40, 24, 170), (75, 10, 220), (105, 10, 270), (135, 10, 320)]),
        ]
    }()
}
