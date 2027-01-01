import Foundation
import Model

/// What of a recipe or a brew may go online with a link. It is a list of what is allowed, and nothing else ever gets out: a field that
/// somebody adds to the app later stays on the phone until it is written down here too. The server keeps the same list.
indirect enum Online: Sendable {
    /// Text up to this many characters.
    case text(Int)
    case number(ClosedRange<Double>)
    case span(ClosedRange<Double>)
    case flag, id
    /// An address on the web.
    case web
    case choice([String])
    case list(Online, most: Int)
    case group([String: Online], must: [String] = [])
    /// Points as `[seconds, value]`, where the time only goes forward. Null is a gap.
    case line(ClosedRange<Double>)
    /// A group with a `from` and a `to`, the right way round.
    case stretch([String: Online], must: [String] = [])

    // MARK: The list

    static let short = text(120), note = text(1000), long = text(4000)
    static let named = group(["id": id, "name": short], must: ["name"])
    static let curve = group(["along": choice(["time", "yield"]), "tolerance": number(0...10), "points": list(group(["at": number(0...100_000), "value": number(0...20)], must: ["at", "value"]), most: 64)], must: ["along", "points"])

    static let step = group([
        "name": short, "note": note, "machineNote": note, "style": short, "lever": short, "kind": choice(["pour", "wait", "handsOn", "drawdown", "stage"]),
        "start": number(0...86400), "duration": number(0...86400), "longest": number(0...86400), "target": number(0...5000),
        "flow": group(["target": number(0...50), "range": span(0...50)], must: ["target"]), "temperature": number(0...100), "height": span(0...100),
        "action": choice(["swirl", "stir", "tap", "openValve", "closeValve", "press", "other"]), "strength": choice(["gentle", "moderate", "strong"]), "pressure": curve, "flowCurve": curve,
        "advance": choice(["time", "weight", "pressure", "firstDrip", "manual"]), "advancePressure": number(0...20),
        "until": list(group(["when": choice(["time", "weight", "pressureOver", "pressureUnder", "firstDrip", "flowOver", "flowUnder", "pour"]), "value": number(0...86400)], must: ["when"]), most: 8),
    ], must: ["kind"])

    static let setup = group([
        "brewer": named, "filter": short, "grinder": named, "burrs": short, "grind": short, "speed": number(0...5000), "water": named,
        "slowFeeding": group(["feeder": short, "setting": short, "rate": number(0...100), "rateIsMeasured": flag]), "preinfusion": number(0...600), "pressure": number(0...20), "heatLevel": short,
        "accessories": list(group(["name": short, "use": choice(["slowFeeder", "basket", "paperFilter", "puckScreen", "distributor", "tamper", "kettle", "tdsMeter", "colorMeter", "other"]), "setting": short,
                                   "diameter": number(0...200), "innerDiameter": number(0...200), "doses": span(0...100), "place": choice(["under", "top"])], must: ["name"]), most: 20),
    ])

    static let recipe = group([
        "id": id, "name": short, "method": choice(["pourOver", "espresso", "lowPressure", "soup", "turbo", "lever", "custom"]), "methodName": short, "coffee": named,
        "dose": number(0.1...500), "water": number(0...5000), "ice": number(0...5000), "addedWater": number(0...5000), "yield": number(0...2000), "temperature": number(0...100),
        "setup": setup, "time": span(0...86400), "steps": list(step, most: 60), "source": group(["kind": choice(["roaster", "community", "personal", "ai", "adaptation"]), "credit": short, "link": web], must: ["kind"]),
        "intent": long, "instructions": long, "madeFor": named, "machineNotes": list(note, most: 20), "tags": list(text(40), most: 20),
    ], must: ["name", "method", "dose"])

    static let coffee = group([
        "id": id, "name": short, "roaster": short, "country": short, "region": short, "farm": short, "producer": short, "variety": short, "process": short, "altitude": span(0...9000), "harvest": short,
        "decaf": flag, "roast": choice(["light", "mediumLight", "medium", "mediumDark", "dark"]), "meant": choice(["filter", "espresso", "both"]), "roasterNotes": list(text(60), most: 12),
        "parts": list(group(["country": short, "region": short, "variety": short, "process": short, "share": number(0...100)]), most: 12),
    ], must: ["name"])

    static let brewer = group([
        "id": id, "name": short, "use": choice(["filter", "espresso", "other"]), "model": short, "material": short, "size": short, "filter": short, "basket": short, "drain": choice(["open", "valve", "onCup", "plunger"]), "holds": number(0...5000),
        "abilities": group(["hasGauge": flag, "isLever": flag, "setsFlow": flag, "setsPreinfusion": flag, "setsPressure": flag, "setsTemperature": flag, "takesKettle": flag, "takesSensor": flag,
                            "most": number(0...2000), "preinfusion": span(0...600), "pressure": span(0...20), "temperature": span(0...150), "levels": list(group(["name": short, "celsius": number(0...150)], must: ["name", "celsius"]), most: 20)]),
    ], must: ["name", "use"])

    static let grinder = group(["id": id, "name": short, "model": short, "burrs": short, "burrGeometry": short, "burrDiameter": number(0...300), "settingReference": short, "adjustableSpeed": flag, "speedRange": span(0...5000)], must: ["name"])

    static let water = group(["id": id, "name": short, "hardness": number(0...2000), "alkalinity": number(0...2000), "basis": short].merging(
        ["calcium", "magnesium", "bicarbonate", "sodium", "potassium", "chloride", "sulfate", "dissolvedSolids"].map { ($0, number(0...5000)) }, uniquingKeysWith: { a, _ in a }), must: ["name"])

    /// How a brew went. All times count from its start, and there is no place for a date, a bag, a device or where it was.
    static let brew = group([
        "method": choice(["pourOver", "espresso", "lowPressure", "soup", "turbo", "lever", "custom"]), "methodName": short, "duration": seconds, "dose": number(0.1...500), "temperature": number(0...100), "finalWeight": grams,
        "ice": number(0...5000), "addedWater": number(0...5000), "beverage": grams, "tds": number(0...40), "targetRatio": number(0...1000), "setup": setup,
        "daysSinceRoast": number(0...100_000), "daysFrozen": number(0...100_000), "fromFrozen": flag,
        "changes": list(group(["name": short, "from": short, "to": short], must: ["name"]), most: 20), "firstDrip": seconds, "drawdownEnd": seconds,
        "pours": list(stretch(["total": grams, "added": grams, "flow": number(0...100), "planned": group(["start": seconds, "total": grams, "flow": number(0...100)])], must: ["total"]), most: 60),
        "stages": list(stretch(["name": short, "total": grams, "gained": grams, "pressure": number(0...20), "flow": number(0...100), "planned": group(["duration": seconds, "total": grams])]), most: 60),
        "curve": group(["weight": line(-1000...10_000), "flow": line(-100...100), "pressure": line(-1...20)]),
        "tasting": group(["ratings": list(group(["quality": choice(["sweetness", "acidity", "clarity", "body", "balance", "floral", "fruit", "ripeness", "finish", "astringency"]), "value": ten], must: ["quality", "value"]), most: 10),
                          "enjoyment": ten, "extractionQuality": ten, "words": list(text(60), most: 30), "hot": note, "warm": note, "cool": note, "notes": long]),
        "notes": long,
    ], must: ["method", "duration"])
    private static let seconds = number(0...86400), grams = number(0...10_000), ten = number(0...10)

    private static let inFile: [String: Online] = ["format": choice([Format.name]), "version": number(1...100), "recipes": list(recipe, most: 1), "coffees": list(coffee, most: 1), "brewers": list(brewer, most: 1), "grinders": list(grinder, most: 1), "waters": list(water, most: 1)]
    static let file = group(inFile, must: ["format", "version", "recipes"])
    /// Beside a brew the recipe may be missing, because not every brew follows one.
    static let fileOfBrew = group(inFile, must: ["format", "version"])
    static let by = text(60), caption = text(200)
    /// All of it in bytes, without its pictures. The lines of a brew take some room.
    static let mostText = 48_000, mostOfBrew = 64_000, mostPoints = 400

    // MARK: Taking what is on it

    /// A new value with only what the list allows. What is wrong with it is said in plain words, and a wrong value is never changed to fit.
    func pick(_ v: JSONValue, _ place: String = "", _ wrong: inout [String]) -> JSONValue? {
        func no(_ why: String) -> JSONValue? { wrong.append("\(place.isEmpty ? "the recipe" : place) \(why)"); return nil }
        func number(_ v: JSONValue?, _ range: ClosedRange<Double>) -> Double? { v?.number.flatMap { $0.isFinite && range.contains($0) ? $0 : nil } }
        switch self {
        case .text(let most):
            guard let s = v.text else { return no("should be text") }
            let clean = Self.clean(s)
            if clean.isEmpty { return nil }
            let n = clean.unicodeScalars.count
            return n <= most ? .string(clean) : no("is too long. \(most) characters fit, and it has \(n)")
        case .number(let range): return number(v, range).map { .number($0) } ?? no("has to be from \(Checker.tidy(range.lowerBound)) to \(Checker.tidy(range.upperBound))")
        case .span(let range):
            guard let low = number(v["low"], range), let high = number(v["high"], range), low <= high else { return no("has to be from \(Checker.tidy(range.lowerBound)) to \(Checker.tidy(range.upperBound))") }
            return .object(["low": .number(low), "high": .number(high)])
        case .flag: if case .bool = v { return v }; return no("should be yes or no")
        case .id: return v.text.flatMap(UUID.init(uuidString:)).map { .string($0.uuidString) }
        case .web:
            guard let s = v.text.map(Self.clean), s.count <= 500, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()), u.host()?.isEmpty == false, u.user() == nil, u.password() == nil else { return nil }
            return .string(s)
        case .choice(let all): return v.text.map(all.contains) == true ? v : no("has something in it that this version doesn't know")
        case .list(let one, let most):
            guard let items = v.list else { return no("should be a list") }
            if items.count > most { return no("has more than \(most) \(place.hasSuffix("steps") ? "steps" : "parts")") }
            let out = items.enumerated().compactMap { i, x in one.pick(x, Self.words(place, i), &wrong) }
            return out.isEmpty ? nil : .array(out)
        case .line(let range):
            guard let points = v.list, points.count <= Self.mostPoints else { return no("has too many points") }
            var out: [JSONValue] = [], last = -1.0, real = 0
            for p in points {
                guard let pair = p.list, pair.count == 2, let t = number(pair[0], 0...86400), t > last else { return no("has a point that can't be right") }
                last = t
                if pair[1] == .null { out.append(.array([.number(t), .null])) }
                else if let y = number(pair[1], range) { out.append(.array([.number(t), .number(y)])); real += 1 } else { return no("has a value that can't be right") }
            }
            return real > 1 ? .array(out) : nil
        case .stretch(let fields, let must):
            guard let s = Self.group(fields.merging(["from": Self.seconds, "to": Self.seconds]) { a, _ in a }, must: must + ["from", "to"]).pick(v, place, &wrong) else { return nil }
            return (s["from"]?.number ?? 0) <= (s["to"]?.number ?? 0) ? s : no("ends before it begins")
        case .group(let fields, let must):
            guard case .object(let given) = v else { return no("should be a group") }
            var out: [String: JSONValue] = [:]
            for (key, rule) in fields.sorted(by: { $0.key < $1.key }) {
                guard let x = given[key], x != .null else { continue }
                out[key] = rule.pick(x, Self.words(place, key), &wrong)
            }
            let before = wrong.count
            for key in must where out[key] == nil { if given[key] == nil || given[key]?.text.map(Self.clean) == "" { wrong.append("\(Self.words(place, key)) is missing") } }
            return wrong.count > before || must.contains { out[$0] == nil } ? nil : .object(out)
        }
    }

    /// Without marks that hide in a text or turn it around. They could make one thing look like another.
    static func clean(_ s: String) -> String {
        let hidden: Set<UInt32> = [0x200B, 0x200E, 0x200F, 0xFEFF]
        var out = String.UnicodeScalarView()
        for u in s.replacing("\r\n", with: "\n").replacing("\r", with: "\n").unicodeScalars {
            let v = u.value
            if hidden.contains(v) || (0x202A...0x202E).contains(v) || (0x2060...0x2069).contains(v) || v < 32 && v != 9 && v != 10 || (0x7F...0x9F).contains(v) { continue }
            out.append(u)
        }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where something is, as a person would say it: "step 3, note".
    private static func words(_ place: String, _ key: String) -> String {
        let names = ["machineNote": "note for the machine", "machineNotes": "what to do on the machine", "roasterNotes": "tasting notes", "methodName": "kind of brew", "instructions": "notes", "intent": "what it should taste like", "addedWater": "water added after", "yield": "drink in the cup", "madeFor": "what it was made for",
                     "accessories": "what else is used", "settingReference": "what the numbers mean", "burrGeometry": "burr shape", "slowFeeding": "slow feeding", "heatLevel": "heat", "until": "what ends it", "flowCurve": "flow", "parts": "parts of the blend", "credit": "who it is from", "tasting": "how it tasted", "changes": "what was different", "duration": "time"]
        let name = names[key] ?? key
        return ["", "setup", "source"].contains(place) ? name : "\(place), \(name)"
    }
    private static func words(_ place: String, _ i: Int) -> String {
        switch place { case "steps": "step \(i + 1)"; case "recipes": ""; case "coffees": "coffee"; case "brewers": "brewer"; case "grinders": "grinder"; case "waters": "water"; default: "\(place), \(i + 1)" }
    }
}
