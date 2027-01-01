import Foundation

/// A new install starts with the two recipes. They name no company and no coffee. The equipment they name and the
/// made-up coffees are only for tests: a recipe says the names of its equipment by itself.
/// The ids are fixed, so seeding twice can't make copies, and never change: people's brews and files point to them.
public enum Seeds {
    public static let zero = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-C0FF-4EE0-8000-" + String(format: "%012d", n))! }

    #if DEBUG
    public static var grinders: [Grinder] {
        func df83v(_ n: Int, _ burrs: String) -> Grinder {
            var g = Grinder(name: "DF83V, \(burrs)"); g.id = id(n); g.model = "DF83V"; g.burrs = burrs
            g.burrDiameter = 83; g.adjustableSpeed = true; return g
        }
        var zp6 = Grinder(name: "1Zpresso ZP6 Special"); zp6.id = id(12); zp6.model = "1Zpresso ZP6 Special"
        return [df83v(10, "SSP MP"), df83v(11, "SSP Labcast V3"), zp6]
    }

    public static var brewers: [Brewer] {
        var v60 = Brewer(name: "Hario V60, plastic", use: .filter); v60.id = id(20); v60.model = "Hario V60"; v60.material = "plastic"
        var flair = Brewer(name: "Flair 58 Plus 2", use: .espresso); flair.id = id(21); flair.model = "Flair 58 Plus 2"
        var can = Abilities(); can.setsTemperature = true; can.temperature = Span(85, 95); can.setsPressure = true; can.isLever = true; can.setsPreinfusion = true; can.takesSensor = true; can.hasGauge = true; can.most = 120; flair.abilities = can
        return [v60, flair]
    }

    public static var accessories: [Accessory] {
        var feeder = Accessory(name: "CremaLoop", use: .slowFeeder); feeder.id = id(50); feeder.model = "Slow Feeder Pro V1"; feeder.setting = "4"; feeder.goesWith = [Link(id: id(10), name: "DF83V, SSP MP")]
        var screen = Accessory(name: "puck screen", use: .puckScreen); screen.id = id(51); screen.goesWith = [Link(id: id(21), name: "Flair 58 Plus 2")]; screen.isUsual = true
        var meter = Accessory(name: "strength meter", use: .tdsMeter); meter.id = id(52)
        return [feeder, screen, meter]
    }
    public static var vessels: [Vessel] {
        var server = Vessel(name: "glass server", grams: 402); server.id = id(60)
        var cup = Vessel(name: "blue cup", use: .cup, grams: 311.5); cup.id = id(61)
        return [server, cup]
    }

    public static var waters: [Water] {
        var w = Water(name: "5/40"); w.id = id(30)
        w.notes = "only the name is known so far. fill in hardness, alkalinity and minerals when you have them."
        return [w]
    }

    public static var coffees: [Coffee] {
        var first = Coffee(name: "Example Lot 1"); first.id = id(1); first.roaster = "Test Roastery"; first.country = "Ethiopia"
        first.variety = "landrace"; first.process = "washed"; first.roasterNotes = ["lemon", "melon", "peach"]
        var second = Coffee(name: "Example Lot 2"); second.id = id(2); second.roaster = "Another Test Roastery"; second.country = "Colombia"
        second.region = "a región"; second.producer = "Sample Farm"; second.variety = "caturra"; second.process = "washed"
        second.roasterNotes = ["blackberry", "cocoa", "rose"]
        return [first, second]
    }

    public static var collections: [Collection] {
        var c = Collection(name: "example calendar"); c.id = id(40); c.numbered = true
        var e = Collection.Entry(number: 1, coffee: Link(id: id(2), name: "Example Lot 2")); e.id = id(41)
        c.entries = [e]
        return [c]
    }
    #endif

    /// The starting recipes in every language, this one first.
    public static var everywhere: [Recipe] { recipes + Tongue.all.flatMap { t in Tongue.$chosen.withValue(t) { recipes } } }

    public static var recipes: [Recipe] {
        var a = base(tr("three clear pours"), 100, degrees: 98, grind: "58")
        a.source = Source(.personal); a.validated = true
        a.validationNote = tr("a real, successful brew: a favorite washed coffee and one of the best pour-overs ever. it was not recorded.")
        a.steps = steps(200, bloomEnd: 40, cover: tr("circular pour covering 70–80% of the slurry"))
        var b = base(tr("sweet and slow"), 101, degrees: 92, grind: "57")
        b.source = Source(.ai, credit: tr("adapted with AI from someone else's recommendations for a washed coffee."))
        b.steps = steps(300, bloomEnd: 45, cover: tr("circular pour covering 75–80% of the slurry"))
        return [a, b]
    }

    private static func base(_ name: String, _ n: Int, degrees: Double, grind: String) -> Recipe {
        var r = Recipe(name: name, dose: 15); r.id = id(n); r.water = 240; r.temperature = degrees; r.time = Span(150, 195)
        r.setup.brewer = Link(id: id(20), name: tr("Hario V60, plastic")); r.setup.grinder = Link(id: id(10), name: "DF83V, SSP MP")
        r.setup.burrs = "SSP MP"; r.setup.grind = grind; r.setup.water = Link(id: id(30), name: "5/40")
        return r
    }

    private static func steps(_ n: Int, bloomEnd: Double, cover: String) -> [Step] {
        func s(_ i: Int, _ step: Step, _ change: (inout Step) -> Void) -> Step { var s = step; s.id = id(n + i); change(&s); return s }
        let second = bloomEnd, third = bloomEnd + 30
        return [
            s(0, Step(.pour, name: tr("bloom"), start: 0, duration: 10, target: 50)) { $0.flow = FlowTarget(5); $0.style = tr("small concentric circles"); $0.height = Span(3, 4) },
            s(1, Step(.handsOn, name: tr("swirl"), start: 10, duration: 5)) { $0.action = .swirl; $0.strength = .moderate },
            s(2, Step(.wait, name: tr("bloom"), start: 15, duration: bloomEnd - 15)) { _ in },
            s(3, Step(.pour, name: tr("second pour"), start: second, duration: 20, target: 150)) { $0.flow = FlowTarget(5); $0.style = cover; $0.height = Span(4, 5); $0.note = tr("no swirl after this pour") },
            s(4, Step(.wait, start: second + 20, duration: 10)) { _ in },
            s(5, Step(.pour, name: tr("last pour"), start: third, duration: 18, target: 240)) { $0.flow = FlowTarget(5); $0.style = tr("smaller circles"); $0.height = Span(3, 4) },
            s(6, Step(.handsOn, name: tr("swirl"), start: third + 18, duration: 5)) { $0.action = .swirl; $0.strength = .gentle; $0.note = tr("one leveling swirl") },
            s(7, Step(.drawdown, start: third + 23)) { $0.note = tr("no more agitation") },
        ]
    }
}
