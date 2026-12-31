import Foundation

/// Well-known ways to brew, to look through and add. None is in anyone's list until they add it.
/// The numbers are common ones; where they come from is in the project's notes. Ids never change, so adding twice can't double.
public struct Classic: Identifiable, Sendable {
    public let recipe: Recipe
    /// One sentence about why someone would make it.
    public let line: String
    /// Shown first: it answers a question many people have.
    public var isSuggested = false
    public var id: UUID { recipe.id }
    /// What it can't be made without, in a few words.
    public var needs: String? {
        if recipe.isPressed { return "for a brewer with a plunger" }
        if recipe.steps.contains(where: { $0.action == .closeValve }) { return "for a brewer with a valve" }
        if recipe.usesValve { return "for a brewer that can hold the water" }
        return nil
    }

    public static let all: [Classic] = shots + pours + ways

    public static let shots: [Classic] = {
        func shot(_ n: Int, _ name: String, _ method: BrewMethod, _ dose: Double, _ yield: Double, _ heat: Double, _ time: Span, grind: String, _ source: Source, _ line: String, _ stages: [(String, Double, Double?, Double?, Step.Advance?, String?)]) -> Classic {
            var r = Recipe(name: name, method: method, dose: dose); r.id = Seeds.id(5000 + n * 10); r.yield = yield; r.temperature = heat; r.time = time; r.intent = line; r.source = source; r.setup.grind = grind
            r.steps = stages.enumerated().map { i, s in
                var step = Step(.stage, name: s.0, duration: s.2, target: s.3); step.id = Seeds.id(5000 + n * 10 + i + 1); step.pressure = .constant(s.1); step.advance = s.4; step.note = s.5
                // Ten seconds is how long it usually takes. Drops that come a little later aren't cut short.
                if s.4 == .firstDrip { step.longest = 20 }
                return step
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

    /// Pour-overs that work differently from one another. The numbers are the middle of several published ones, and the
    /// lengths of the pours are this app's own. Nobody here has brewed them yet.
    public static let ways: [Classic] = {
        enum Do { case pour(String?, Double, to: Double, String? = nil, flow: Span? = nil, heat: Double? = nil), wait(Double, String? = nil), hands(Step.Action, Double, String? = nil), drain(String? = nil) }
        func way(_ n: Int, _ name: String, _ dose: Double, _ water: Double, _ heat: Double, _ time: Span, grind: String, brewer: String? = nil, ice: Double? = nil, added: Double? = nil, first: Bool = false, _ line: String, how: String? = nil, credit: String? = nil, link: String? = nil, _ all: [Do]) -> Classic {
            var r = Recipe(name: name, dose: dose); r.id = Seeds.id(6000 + n * 100); r.water = water; r.ice = ice; r.addedWater = added; r.temperature = heat; r.time = time; r.intent = line; r.instructions = how; r.setup.grind = grind
            r.source = Source(.community, credit: credit ?? "a common way to make it, put together from several recipes", link: link)
            if let b = brewer.flatMap({ b in Preset.brewers.first { $0.name == b } }) { r.setup.brewer = Link(id: b.id, name: b.name); r.setup.filter = (b.item as? Brewer)?.filter }
            var clock = 0.0, reached = 0.0
            for (i, one) in all.enumerated() {
                var s: Step
                switch one {
                case .pour(let name, let length, let target, let style, let range, let heat):
                    s = Step(.pour, name: name, start: clock, duration: length, target: target); s.style = style; s.temperature = heat
                    if let range { let usual = (target - reached) / length; s.flow = FlowTarget((usual * 10).rounded() / 10, range: range) }
                    reached = target; clock += length
                case .wait(let length, let note): s = Step(.wait, start: clock, duration: length); s.note = note; clock += length
                case .hands(let action, let length, let note): s = Step(.handsOn, start: clock, duration: length); s.action = action; s.note = note; if action == .swirl || action == .stir { s.strength = .gentle }; clock += length
                case .drain(let note): s = Step(.drawdown, start: clock); s.note = note
                }
                s.id = Seeds.id(6000 + n * 100 + i + 1); r.steps.append(s)
            }
            return Classic(recipe: r, line: line, isSuggested: first)
        }
        let circles = "slow circles", wet = "wet all the coffee", v60 = "Hario V60 02"
        return [
            way(12, "soak and release", 15, 250, 95, Span(195, 210), grind: "medium", first: true, "all the water stays with the coffee, then drains at once. even and round, and it doesn't matter how you pour.",
                how: "for a Clever or the larger Hario Switch. the small Switch holds 200 g: use 12 g of coffee there.",
                [.pour("pour it all", 25, to: 250, "as fast as you like"), .hands(.stir, 10, "until all the coffee is wet"), .wait(100, "with a lid, if there is one"), .hands(.openValve, 5), .drain()]),
            way(13, "on ice", 20, 180, 95, Span(120, 150), grind: "medium-fine, a little finer than for a hot cup", brewer: v60, ice: 120, first: true, "short and strong, and cold at once. for a hot day.",
                how: "the ice melts into the coffee, so it counts as water. stir at the end and serve it over fresh ice.",
                [.pour("bloom", 9, to: 45, wet, flow: Span(4, 6)), .wait(31), .pour("second pour", 14, to: 115, circles, flow: Span(4, 6)), .wait(16), .pour("last pour", 13, to: 180, circles, flow: Span(4, 6)), .drain("then stir until the ice has melted")]),
            way(14, "gentle for dark roasts", 18, 270, 85, Span(135, 165), grind: "medium-coarse", brewer: v60, first: true, "cooler, coarser and quick, for a coffee that turns bitter.", how: "no swirl and no stir.",
                [.pour("bloom", 9, to: 45, wet, flow: Span(4, 6)), .wait(31), .pour("second pour", 23, to: 160, circles, flow: Span(4, 6)), .wait(17), .pour("last pour", 22, to: 270, circles, flow: Span(4, 6)), .drain()]),
            way(15, "big pot, thick filter", 45, 720, 96, Span(270, 300), grind: "medium-coarse", brewer: "Chemex 6 cup", first: true, "for two or three people. the thick paper makes it very clean and light.",
                how: "check that your scale can carry it: glass, water and coffee come to well over a kilo.",
                [.pour("bloom", 15, to: 100, "stir if there are dry spots", flow: Span(5.5, 8)), .wait(30), .pour("second pour", 30, to: 310, circles, flow: Span(5.5, 8.5)), .wait(25), .pour("third pour", 30, to: 520, circles, flow: Span(5.5, 8.5)), .wait(25), .pour("last pour", 29, to: 720, circles, flow: Span(5.5, 8.5)), .drain()]),
            way(16, "slow center pour", 15, 250, 96, Span(165, 195), grind: "medium-fine", brewer: v60, first: true, "half the usual speed, only in the center, nothing stirred. soft and clear.",
                how: "keep the water low above the coffee. it wants a kettle with a thin spout. if the cup is thin or sour, stir more or grind finer.",
                [.pour("bloom", 10, to: 50, wet, flow: Span(4, 6)), .wait(35), .pour("circles", 10, to: 100, circles, flow: Span(4, 6)), .pour("center", 70, to: 250, "straight into the center", flow: Span(1.5, 2.7)), .drain()]),
            way(23, "soak and press", 15, 200, 93, Span(110, 135), grind: "medium-fine", brewer: "AeroPress", "one quick, full cup from an AeroPress.",
                how: "take the cup off the scale before you press. the scale would only feel your hand.",
                [.pour("pour it all", 15, to: 200, "as fast as you like"), .hands(.stir, 10), .wait(65, "put the plunger on, so nothing drips"), .hands(.press, 30, "take the cup off the scale first, then press slowly")]),
            way(17, "pour, then soak", 15, 240, 93, Span(180, 210), grind: "medium", "half runs through, half soaks. more body than a V60.", how: "for a Hario Switch, also the small one.",
                [.pour("bloom", 9, to: 45, wet, flow: Span(4, 6)), .wait(31), .pour("second pour", 15, to: 120, circles, flow: Span(4, 6)), .wait(15), .hands(.closeValve, 5), .pour("last pour", 24, to: 240, circles, flow: Span(4, 6)), .wait(36), .hands(.openValve, 5), .drain()]),
            way(19, "strong, then add water", 20, 240, 94, Span(140, 165), grind: "medium-fine", brewer: v60, added: 60, "brewed strong and thinned afterwards. for a heavy, very fruity coffee.", how: "add the water a little at a time and taste in between.",
                [.pour("bloom", 12, to: 60, wet, flow: Span(4, 6)), .wait(33), .pour("second pour", 18, to: 150, circles, flow: Span(4, 6)), .wait(17), .pour("last pour", 18, to: 240, circles, flow: Span(4, 6)), .drain()]),
            way(22, "no way around", 20, 340, 98, Span(240, 300), grind: "medium-coarse", "for a sealed brewer, where no water runs past the coffee.", how: "pour again when the water is about 1 cm above the coffee. the times are only a guide.",
                [.pour("bloom", 12, to: 60, wet, flow: Span(4, 6)), .hands(.swirl, 5), .wait(28), .hands(.openValve, 5), .pour("second pour", 18, to: 150, circles, flow: Span(4, 6)), .wait(27), .pour("third pour", 13, to: 215, circles, flow: Span(4, 6)), .wait(32), .pour("fourth pour", 13, to: 280, circles, flow: Span(4, 6)), .wait(32), .pour("last pour", 12, to: 340, circles, flow: Span(4, 6)), .drain()]),
            // The numbers are the inventor's own, so the source says whose they are.
            way(11, "sweet or bright", 20, 300, 92, Span(200, 220), grind: "coarse", brewer: v60, first: true, "five pours. the first two decide between sweet and bright, the last three how strong it gets.",
                how: "sweeter: pour less first, 50 g and then 70 g. brighter: 70 g and then 50 g. lighter: pour the last 180 g in one or two parts.",
                credit: "the 4:6 method by Tetsu Kasuya", link: "https://hario-europe.com/blogs/hario-community/v60-ambassadors-tetsu-kasuya",
                [.pour("first pour", 10, to: 50, "a small one for sweet", flow: Span(4, 6)), .wait(35), .pour("second pour", 14, to: 120, circles, flow: Span(4, 6)), .wait(31), .pour("third pour", 12, to: 180, circles, flow: Span(4, 6)), .wait(28), .pour("fourth pour", 12, to: 240, circles, flow: Span(4, 6)), .wait(18), .pour("last pour", 12, to: 300, circles, flow: Span(4, 6)), .drain()]),
            way(18, "hot start, cool finish", 15, 240, 96, Span(150, 180), grind: "medium", brewer: v60, "for a medium or darker coffee that starts nice and ends bitter.",
                how: "keep only a little more water in the kettle than the last pour needs. about 15 g of cool water in 85 g of hot brings it to 85 °C.",
                [.pour("bloom", 9, to: 45, wet, flow: Span(4, 6)), .wait(31), .pour("second pour", 19, to: 140, circles, flow: Span(4, 6)), .wait(41, "cool the kettle to 85 °C"), .pour("last pour", 20, to: 240, circles, flow: Span(4, 6), heat: 85), .drain()]),
        ]
    }()
}
