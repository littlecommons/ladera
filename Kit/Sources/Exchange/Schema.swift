import Foundation
import Model

/// The one description of the file format. The checker, the JSON Schema and the guide for assistants are made from it.
public indirect enum Shape: Sendable {
    case text, number(ClosedRange<Double>?, String?), whole(ClosedRange<Double>?), flag, day, moment, id
    case choice([String])
    case list(Shape)
    case group([Field])

    static func number(_ range: ClosedRange<Double>? = nil) -> Shape { .number(range, nil) }
    static func amount(_ range: ClosedRange<Double>, _ unit: String) -> Shape { .number(range, unit) }
}

public struct Field: Sendable {
    public var key: String
    public var shape: Shape
    public var required: Bool
    public var note: String
    /// What to put when the file leaves it out. Only for things that aren't a guess about the coffee.
    enum Fill: Sendable { case newID, now, value(JSONValue) }
    var fill: Fill?
    /// Only found in files of an earlier version. Still read, never asked for.
    var isOld = false
    init(_ key: String, _ shape: Shape, _ note: String = "", required: Bool = false, fill: Fill? = nil, isOld: Bool = false) { self.key = key; self.shape = shape; self.note = note; self.required = required; self.fill = fill; self.isOld = isOld }
}

public enum Format {
    public static let name = "little-commons-coffee"
    public static let version = 2

    static let link: Shape = .group([Field("id", .id, "leave out unless you were given it"), Field("name", .text, required: true)])
    static func span(_ unit: String, _ range: ClosedRange<Double> = 0...100_000) -> Shape { .group([Field("low", .amount(range, unit), required: true), Field("high", .amount(range, unit), required: true)]) }
    static func curve(_ unit: String) -> Shape {
        .group([Field("along", .choice(Curve.Axis.allCases.map(\.rawValue)), "time: seconds since the stage began. yield: grams of beverage since the shot began", required: true),
                Field("points", .list(.group([Field("at", .number(0...100_000), required: true), Field("value", .amount(0...20, unit), required: true)])), "in order. straight lines between them. one point means a constant", required: true),
                Field("tolerance", .amount(0...10, unit), "how far off still counts as right")])
    }
    /// A photo of a thing. A brew's own copy of the thing never has one.
    static let photo = Field("pictures", pictures, "the person's own photo of it. the app shows the first one instead of a drawing")
    static let pictures: Shape = .list(.group([Field("id", .id, fill: .newID), Field("file", .text, "name of the picture inside the zip, such as pictures/abc.jpg"), Field("data", .text, "or the jpeg or png itself, as base64"), Field("caption", .text),
        Field("frame", .group([Field("x", .number(-20...100), required: true), Field("y", .number(-20...100), required: true), Field("side", .number(0.01...50), required: true), Field("turns", .whole(0...3), "quarter turns to the right, before anything is measured", fill: .value(.number(0)))]),
              "the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame")]))

    static let weighed: Shape = .group([Field("grams", .amount(0...5000, "g"), required: true), Field("isMeasured", .flag, "true when a scale said so, false when it is only the plan", fill: .value(.bool(false)))])

    /// A basket, and what lies under and on top of the coffee in it.
    static let puck: [Field] = [
        Field("diameter", .amount(0...200, "mm"), "of a basket, paper or screen"), Field("innerDiameter", .amount(0...200, "mm"), "of the narrower lower part of a step-down basket"),
        Field("doses", span("g", 0...100), "the coffee a basket is made for"), Field("place", .choice(Accessory.Place.allCases.map(\.rawValue)), "for a paper or a screen. usual: under for a paper, top for a screen"),
    ]

    static let setup: [Field] = [
        Field("brewer", link), Field("filter", .text, "filter paper"), Field("grinder", link), Field("burrs", .text, "the burr set. a grind setting only means something for one grinder with one burr set"),
        Field("grind", .text, "the setting on the dial, as text"), Field("speed", .amount(0...5000, "rpm")),
        Field("slowFeeding", .group([Field("feeder", .text), Field("setting", .text), Field("rate", .amount(0...100, "g/s"), "beans per second"), Field("rateIsMeasured", .flag, "true if measured, false if estimated")]), "leave out for normal feeding"),
        Field("water", link, "the water profile"),
        Field("preinfusion", .amount(0...600, "s"), "low pressure before the shot, on a machine that can set it. only without steps that say it"), Field("pressure", .amount(0...20, "bar"), "what the machine is set to. only without steps that say it"),
        Field("accessories", .list(.group([Field("id", .id), Field("name", .text, required: true), Field("use", .choice(Accessory.Use.allCases.map(\.rawValue)), fill: .value(.string("other"))), Field("setting", .text)] + puck)), "what else is used, also the basket, paper under or on top of the coffee, and screens. a slow feeder goes in slowFeeding instead"),
        Field("heatLevel", .text, "the step of heat in the machine's own words, when it has fixed steps, such as three lights. the water's temperature goes in temperature"),
    ]

    static let ending: Shape = .group([Field("when", .choice(Ending.When.allCases.map(\.rawValue)), "time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again", required: true),
                                        Field("value", .number(0...86400), "always, except with firstDrip and pour")])

    static let step: [Field] = [
        Field("id", .id, fill: .newID), Field("kind", .choice(Step.Kind.allCases.map(\.rawValue)), "pour, wait, handsOn (swirl or stir: the scale is ignored), drawdown, or stage (part of an espresso shot)", required: true),
        Field("name", .text, "short, lowercase"), Field("start", .amount(0...86400, "s"), "seconds from the start of the brew. without it, the step begins when the one before ends"),
        Field("duration", .amount(0...86400, "s"), "required for handsOn"),
        Field("target", .amount(0...5000, "g"), "TOTAL on the scale when the step is done, not what this step adds. water for pour-over, beverage for espresso"),
        Field("flow", .group([Field("target", .amount(0...50, "g/s"), required: true), Field("range", span("g/s", 0...50), "accepted range. without it, 20% either way")])),
        Field("temperature", .amount(0...100, "°C"), "for a pour, only when it wants other water than the rest of the recipe"),
        Field("style", .text, "how to move the kettle, and how much of the bed to cover"), Field("height", span("cm", 0...100), "spout above the slurry"),
        Field("action", .choice(Step.Action.allCases.map(\.rawValue)), "for handsOn. openValve and closeValve only for a brewer that can hold water back, press only for one with a plunger"), Field("strength", .choice(Step.Strength.allCases.map(\.rawValue)), "for handsOn"),
        Field("pressure", curve("bar"), "for stage: target pressure"), Field("flowCurve", curve("g/s"), "for stage: target beverage flow, never flow into the puck"),
        Field("lever", .text, "for stage: what to do with the lever"),
        Field("advance", .choice(Step.Advance.allCases.map(\.rawValue)), "what ends the step. the app goes on by itself, manual only where nothing else can say it is done. usual: weight for pour, time for wait and handsOn, manual for drawdown"),
        Field("advancePressure", .amount(0...20, "bar"), "with advance: pressure"), Field("longest", .amount(0...86400, "s"), "for a stage that waits for a pressure, a weight or the first drip: seconds after which it goes on all the same. without it duration is used, and without that 15 s for a pressure, 30 s for the first drip, 45 s for a weight"),
        Field("until", .list(ending), "for stage and wait: one to three things that end it, the main one first. the first that comes true ends it. only needed when target, advance, advancePressure and longest can't say it. where it is there, it alone counts"), Field("note", .text), Field("machineNote", .text, "only what holds for the machine the recipe is made for. hidden on any other"),
    ]

    static let common: [Field] = [Field("created", .moment, fill: .now), Field("updated", .moment, fill: .now), Field("archived", .moment, "only when put away")]

    static let recipe: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("method", .choice(BrewMethod.allCases.map(\.rawValue)), required: true), Field("methodName", .text, "the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is"), Field("coffee", link, "only if made for one coffee"),
        Field("dose", .amount(0...500, "g"), "dry coffee", required: true), Field("water", .amount(0...5000, "g"), "water poured over the coffee, without ice and without what is added afterwards. required for pourOver"), Field("ice", .amount(0...5000, "g"), "ice in the server before the brew, when it is made on ice"), Field("addedWater", .amount(0...5000, "g"), "water put into the finished coffee, never through the bed"), Field("yield", .amount(0...2000, "g"), "beverage in the cup. required for espresso methods"),
        Field("temperature", .amount(0...100, "°C")), Field("setup", .group(setup), "equipment and settings, written out in full", fill: .value(.object([:]))), Field("time", span("s", 0...86400), "expected total time"),
        Field("steps", .list(.group(step)), "every step in order", required: true),
        Field("source", .group([Field("kind", .choice(Source.Kind.allCases.map(\.rawValue)), "ai when you made it, adaptation when it changes someone else's recipe", required: true), Field("credit", .text), Field("link", .text)]), fill: .value(.object(["kind": .string("community"), "credit": .string("imported. it didn't say where it came from")]))),
        Field("version", .whole(1...100_000), "goes up by one with each revision", fill: .value(.number(1))), Field("parent", link, "the recipe this one changes"), Field("changes", .text, "what changed and why"), Field("intent", .text, "what it should taste like"), Field("instructions", .text, "general guidance, including drawdown, that holds on every machine"),
        Field("machineNotes", .list(.text), "what to do before the brew on the brewer or machine in setup, and on no other, one thing each: turn it up to three lights"),
        Field("madeFor", link, "leave it out. only when machineNotes are for another machine than the one in setup"),
        Field("validated", .flag, "only the person can say so. always false in what an assistant writes"), Field("validationNote", .text), Field("tags", .list(.text)), Field("favorite", .flag),
        Field("sharedFrom", .group([Field("id", .text, required: true), Field("revision", .whole(1...1_000_000), required: true)]), "written by the app: the link it was kept from"),
    ] + common

    private static let changeable = step.filter { !["id", "kind"].contains($0.key) }
    static let variation: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, "short. leave out when the day or the coffee says enough", fill: .value(.string(""))),
        Field("base", link, "the recipe it changes, by its exact name. add the id when you were given it", required: true), Field("coffee", link, "the coffee it is for"),
        Field("collection", link, "the calendar it belongs to"), Field("number", .whole(0...10_000), "the day in that calendar"),
        Field("dose", .amount(0...500, "g")), Field("water", .amount(0...5000, "g"), "water poured. the pours change along in proportion"), Field("ice", .amount(0...5000, "g"), "0 for none"), Field("addedWater", .amount(0...5000, "g"), "0 for none"), Field("yield", .amount(0...2000, "g"), "beverage in the cup"), Field("temperature", .amount(0...100, "°C")), Field("time", span("s", 0...86400)),
        Field("setup", .group(setup), "only what is different, such as the grind", fill: .value(.object([:]))),
        Field("steps", .list(.group([Field("step", .text, "which step of the recipe: its id, its number counted from 1, or its name", required: true), Field("skip", .flag, "true to leave it out")] + changeable)), "only the steps that differ, and only what differs in them. a longer wait moves the steps after it by itself"),
        Field("ownSteps", .list(.group(step)), "only when steps are added or moved: all of them, in full. they replace the recipe's"),
        Field("machineNotes", .list(.text), "what to do on its machine before the brew, when that differs"),
        Field("source", .group([Field("kind", .choice(Source.Kind.allCases.map(\.rawValue)), "ai when you made it", required: true), Field("credit", .text), Field("link", .text)])), Field("notes", .text, "why it differs"),
    ] + common

    static let freeze: Shape = .list(.group([Field("from", .day, required: true), Field("to", .day, "leave out while it is still frozen")]))
    static let coffee: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("roaster", .text), Field("country", .text), Field("region", .text), Field("farm", .text, "farm or washing station"), Field("producer", .text), Field("variety", .text), Field("process", .text),
        Field("altitude", span("m", 0...9000)), Field("harvest", .text),
        Field("decaf", .flag, "only when the bag says so"), Field("roast", .choice(Roast.allCases.map(\.rawValue)), "how dark, as the bag says. a measured color goes in the bag's color"), Field("meant", .choice(Meant.allCases.map(\.rawValue)), "what the roaster meant it for"),
        Field("parts", .list(.group([Field("id", .id, fill: .newID), Field("country", .text), Field("region", .text), Field("variety", .text), Field("process", .text), Field("share", .amount(0...100, "%"), "percent of the blend")])), "for a blend only: the coffees in it. leave country, variety and process above empty then"),
        Field("roasterNotes", .list(.text), "tasting notes on the bag, one each"), Field("notes", .text, "the person's own notes"), Field("link", .text), Field("tags", .list(.text)), Field("favorite", .flag), Field("pictures", pictures),
        Field("bags", .list(.group([
            Field("id", .id, fill: .newID), Field("roasted", .day), Field("opened", .day), Field("purchased", .day), Field("grams", .amount(0...100_000, "g"), "when new"), Field("price", .number(0...1_000_000)), Field("currency", .text, "three letters, such as USD"), Field("storage", .text), Field("color", .group([Field("value", .number(-1000...1000), required: true), Field("scale", .text, "what the number means, such as Agtron Gourmet"), Field("isGround", .flag, "true when measured on ground coffee, not on whole beans"), Field("meter", link)]), "how dark the roast is, as a color meter showed it"), Field("notes", .text),
            Field("frozen", freeze, "times the bag itself was in the freezer"),
            Field("containers", .list(.group([Field("id", .id, fill: .newID), Field("name", .text), Field("style", .choice(Container.Style.allCases.map(\.rawValue)), required: true), Field("grams", .amount(0...100_000, "g"), "put in it", required: true), Field("filled", .day), Field("frozen", freeze, "includes time frozen in the bag before"), Field("archived", .moment)])), "coffee taken out of the bag, such as single frozen doses"),
            Field("uses", .list(.group([Field("id", .id, fill: .newID), Field("day", .day, required: true), Field("grams", .amount(-100_000...100_000, "g"), "taken out. negative means put back", required: true), Field("reason", .choice(Use.Reason.allCases.map(\.rawValue)), required: true), Field("container", .id), Field("brew", .id)]))),
            Field("finished", .day),
        ])), "one for each purchase"),
    ] + common

    static let grinder: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("model", .text), Field("burrs", .text), Field("burrGeometry", .text), Field("burrDiameter", .amount(0...300, "mm")), Field("settingReference", .text, "where zero is, and what a step means"),
        Field("adjustableSpeed", .flag), Field("speedRange", span("rpm", 0...5000)), Field("slowFeeder", .text, "from version 1. now an accessory", isOld: true), Field("notes", .text),
    ] + [photo] + common
    static let brewer: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("use", .choice(Brewer.Use.allCases.map(\.rawValue)), required: true), Field("model", .text), Field("material", .text), Field("size", .text), Field("filter", .text), Field("basket", .text), Field("holds", .amount(0...5000, "g"), "grams of water it takes while nothing runs out, for one that can hold it back"), Field("drain", .choice(Brewer.Drain.allCases.map(\.rawValue)), "for filter brewers. open: drains by itself. valve: opens and closes. onCup: holds water until it stands on a cup. plunger: pressed"),
        Field("abilities", .group([
            Field("setsTemperature", .flag), Field("temperature", span("°C", 0...150)), Field("setsPressure", .flag), Field("pressure", span("bar", 0...20)), Field("isLever", .flag, "the pressure is made by hand"), Field("setsFlow", .flag),
            Field("setsPreinfusion", .flag), Field("preinfusion", span("s", 0...600)), Field("takesSensor", .flag, "a wireless pressure sensor can be put on it"), Field("hasGauge", .flag), Field("most", .amount(0...2000, "ml"), "the most it can make in one shot"),
            Field("levels", .list(.group([Field("name", .text, required: true), Field("celsius", .amount(0...150, "°C"), required: true)])), "its steps of heat, when it can't be set to a number"), Field("takesKettle", .flag, "the water comes from a kettle"),
        ]), "what an espresso machine can do. leave it out when you don't know"),
        Field("accessories", .list(.text), "from version 1. now things of their own", isOld: true), Field("notes", .text),
    ] + [photo] + common
    static let accessory: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("use", .choice(Accessory.Use.allCases.map(\.rawValue)), fill: .value(.string("other"))), Field("model", .text), Field("setting", .text, "what its dial is usually set to"),
        Field("rate", .amount(0...100, "g/s"), "beans per second, for a slow feeder"), Field("rateIsMeasured", .flag), Field("scale", .text, "what a color meter's numbers mean, such as Agtron Gourmet"), Field("goesWith", .list(link), "the grinder or brewer it belongs to"), Field("isUsual", .flag, "used for every brew with those"), Field("notes", .text),
    ] + puck + [photo] + common
    static let vessel: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("use", .choice(Vessel.Use.allCases.map(\.rawValue)), fill: .value(.string("other"))), Field("grams", .amount(0...10_000, "g"), "empty and dry", required: true), Field("isWeighed", .flag, "read from a scale by the app"), Field("notes", .text),
    ] + [photo] + common
    static let water: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("hardness", .number(0...2000)), Field("alkalinity", .number(0...2000)), Field("basis", .text, "unit of hardness and alkalinity, such as ppm as CaCO3"),
    ] + ["calcium", "magnesium", "bicarbonate", "sodium", "potassium", "chloride", "sulfate", "dissolvedSolids"].map { Field($0, .amount(0...5000, "mg/L")) } + [Field("recipe", .text, "how to mix it"), Field("notes", .text)] + common
    static let collection: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("numbered", .flag, "for calendars"), Field("notes", .text),
        Field("entries", .list(.group([Field("id", .id, fill: .newID), Field("number", .whole(0...10_000)), Field("coffee", link), Field("note", .text), Field("opened", .day)]))),
    ] + common
    static let device: [Field] = [
        Field("id", .id, fill: .newID), Field("name", .text, required: true), Field("model", .choice(Device.Model.allCases.map(\.rawValue)), required: true), Field("firmware", .text), Field("lastSeen", .moment), Field("notes", .text),
    ] + common

    static let rating: ClosedRange<Double> = 0...10
    static let tasting: [Field] = [
        Field("ratings", .list(.group([Field("quality", .choice(Tasting.Quality.allCases.map(\.rawValue)), required: true), Field("value", .number(rating), required: true)])), "0 to 10. leave out what wasn't rated"),
        Field("enjoyment", .number(rating), "how much it was liked, apart from how well it seems extracted"), Field("extractionQuality", .number(rating)), Field("words", .list(.text)), Field("hot", .text), Field("warm", .text), Field("cool", .text), Field("notes", .text),
    ]
    static let brew: [Field] = [
        Field("id", .id, fill: .newID),
        Field("coffee", .group([Field("id", .id), Field("name", .text, required: true), Field("roaster", .text), Field("bag", .id), Field("container", .id), Field("roasted", .day), Field("daysSinceRoast", .whole(0...100_000)), Field("daysFrozen", .whole(0...100_000)), Field("fromFrozen", .flag)])),
        Field("method", .choice(BrewMethod.allCases.map(\.rawValue)), required: true), Field("methodName", .text, "the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is"), Field("recipe", .group(recipe), "the whole recipe as it was followed that day, with the changes of a variation in it"), Field("variation", link, "the variation that was followed"), Field("changes", .list(.group([Field("name", .text, required: true), Field("from", .text), Field("to", .text)])), "what the variation, or another amount, changed in the recipe"), Field("targetRatio", .number(0...1000), "without a recipe: grams of water, or of beverage for espresso, aimed for with each gram of coffee"), Field("grinder", .group(grinder.filter { $0.key != photo.key })), Field("brewer", .group(brewer.filter { $0.key != photo.key })), Field("water", .group(water)), Field("setup", .group(setup), "settings really used", fill: .value(.object([:]))),
        Field("dose", .amount(0...500, "g")), Field("temperature", .amount(0...100, "°C")), Field("started", .moment, required: true), Field("duration", .amount(0...86400, "s"), required: true), Field("simulated", .flag, "true when readings came from the simulator. never treat it as a real brew"), Field("recordedIn", .text, "the app it was written down in, when that wasn't this one"), Field("followed", link, "an earlier brew whose line stood behind the graph, only to look at"),
        Field("devices", .list(.group([Field("name", .text, required: true), Field("model", .text, required: true), Field("firmware", .text)]))),
        Field("finalWeight", .amount(-1000...10_000, "g"), "pour-over: water poured. espresso: beverage in the cup"), Field("ice", weighed, "in the server before the brew"), Field("addedWater", weighed, "put into the finished coffee"), Field("beverage", .amount(0...10_000, "g"), "beverage weighed by hand"), Field("cupWeight", .group([Field("vessel", link), Field("full", .amount(0...20_000, "g"), required: true), Field("empty", .amount(0...20_000, "g"), required: true)]), "how it was weighed"), Field("tds", .amount(0...40, "%"), "measured with a refractometer"), Field("tdsMeter", link),
        Field("events", .list(.group([Field("id", .id, fill: .newID), Field("at", .amount(-10...86400, "s"), required: true), Field("kind", .choice(BrewEvent.Kind.allCases.map(\.rawValue)), required: true), Field("step", .whole(0...1000), "counted from 0"), Field("text", .text), Field("value", .number()), Field("ended", ending, "for a step: what ended the one before it, when nobody went on by hand")]))),
        Field("excluded", .list(.group([Field("from", .amount(-10...86400, "s"), required: true), Field("to", .amount(-10...86400, "s"), required: true), Field("reason", .choice(Exclusion.Reason.allCases.map(\.rawValue)), required: true)])), "stretches that don't count, because someone was holding the dripper"),
        Field("marks", .group([Field("firstPressure", .number(0...86400), "when pressure began to build"), Field("flowEnd", .number(0...86400), "when coffee stopped running into the cup"), Field("begin", .number(0...86400), "where the person says it began. duration and finalWeight already follow it"), Field("end", .number(0...86400), "where the person says it ended"),
            Field("measured", .group([Field("duration", .amount(0...86400, "s"), required: true), Field("finalWeight", .amount(-1000...10_000, "g"))]), "what was measured before the person moved anything")]), "seconds of the recording. everything else in a brew counts from the start of the recording too"),
        Field("pours", .list(.group([Field("id", .id, fill: .newID), Field("from", .number(0...86400), required: true), Field("to", .number(0...86400), required: true)])), "corrected by the person"),
        Field("tasting", .group(tasting)), Field("notes", .text), Field("pictures", pictures), Field("favorite", .flag),
        Field("recording", .group([
            Field("weight", .list(.group([Field("t", .number(), required: true), Field("grams", .number(), required: true), Field("flow", .number()), Field("deviceTime", .number())])), "raw, as the scale sent it"),
            Field("pressure", .list(.group([Field("t", .number(), required: true), Field("bar", .number(), required: true)]))),
            Field("offsets", .list(.group([Field("at", .number(), required: true), Field("value", .number(), required: true)])), "from time `at`, subtract `value` from the raw grams"),
        ])),
        Field("analysis", .group([]), "made by the app for reading. ignored when importing"),
    ] + common

    public static func fields(of kind: ItemKind) -> [Field] {
        switch kind { case .coffee: coffee; case .recipe: recipe; case .variation: variation; case .accessory: accessory; case .vessel: vessel; case .brew: brew; case .grinder: grinder; case .brewer: brewer; case .water: water; case .collection: collection; case .device: device }
    }

    // MARK: JSON Schema

    public static func jsonSchema() -> JSONValue {
        var lists: [String: JSONValue] = ["format": .object(["const": .string(name)]), "version": .object(["const": .number(Double(version))]), "exported": .object(["type": .string("string"), "format": .string("date-time")]), "conventions": .object(["type": .string("object")])]
        for kind in ItemKind.allCases { lists[kind.plural] = .object(["type": .string("array"), "items": schema(.group(fields(of: kind)))]) }
        return .object(["$schema": .string("https://json-schema.org/draft/2020-12/schema"), "title": .string("little commons coffee file, version \(version)"), "type": .string("object"),
                        "required": .array([.string("format"), .string("version")]), "properties": .object(lists)])
    }

    private static func schema(_ shape: Shape, note: String = "") -> JSONValue {
        var o: [String: JSONValue] = [:]
        func limits(_ r: ClosedRange<Double>?) { if let r { o["minimum"] = .number(r.lowerBound); o["maximum"] = .number(r.upperBound) } }
        var note = note
        switch shape {
        case .text: o["type"] = .string("string")
        case .number(let r, let unit): o["type"] = .string("number"); limits(r); if let unit { note = note.isEmpty ? unit : "\(unit). \(note)" }
        case .whole(let r): o["type"] = .string("integer"); limits(r)
        case .flag: o["type"] = .string("boolean")
        case .day: o["type"] = .string("string"); o["format"] = .string("date")
        case .moment: o["type"] = .string("string"); o["format"] = .string("date-time")
        case .id: o["type"] = .string("string")
        case .choice(let all): o["enum"] = .array(all.map { .string($0) })
        case .list(let inner): o["type"] = .string("array"); o["items"] = schema(inner)
        case .group(let fields):
            o["type"] = .string("object")
            o["properties"] = .object(Dictionary(uniqueKeysWithValues: fields.map { ($0.key, schema($0.shape, note: $0.note)) }))
            let needed = fields.filter(\.required).map { JSONValue.string($0.key) }
            if !needed.isEmpty { o["required"] = .array(needed) }
        }
        if !note.isEmpty { o["description"] = .string(note) }
        return .object(o)
    }
}
