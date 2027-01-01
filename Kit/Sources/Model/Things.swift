import Foundation

/// What an espresso machine lets you set, and what can be measured on it. A brew only asks for what the machine can do.
public struct Abilities: Codable, Hashable, Sendable {
    public var setsTemperature = false
    /// Celsius.
    public var temperature: Span?
    public var setsPressure = false
    /// Bar.
    public var pressure: Span?
    /// The pressure is made by hand.
    public var isLever = false
    public var setsFlow = false
    public var setsPreinfusion = false
    /// Seconds.
    public var preinfusion: Span?
    /// A wireless pressure sensor can be put on it.
    public var takesSensor = false
    public var hasGauge = false
    /// Millilitres: the most it can make in one shot.
    public var most: Double?
    /// The only steps its heat has, when it can't be set to a number. Nil until somebody said so.
    public var levels: [HeatLevel]?
    /// The water comes from a kettle. The machine's own heat only keeps it warm.
    public var takesKettle: Bool?
    public init() {}
    /// A machine nobody has described yet may be able to do anything.
    public static let unknown: Abilities = { var a = Abilities(); a.setsTemperature = true; a.setsPressure = true; a.setsFlow = true; a.setsPreinfusion = true; a.takesSensor = true; return a }()
}

public extension Brewer {
    var isMachine: Bool { use == .espresso }
    /// How it drains: as somebody said, or as the list of known brewers says for the same one.
    var drains: Drain? { drain ?? known?.drain }
    /// Grams of water it takes while nothing runs out, said by someone or by its maker.
    var room: Double? { holds ?? known?.holds }
    private var known: Brewer? { isMachine ? nil : (Preset.brewers.first { $0.id == id } ?? Preset.brewers.first { [name, model].contains($0.name) })?.item as? Brewer }
    /// The most of a recipe that doesn't run over in this brewer. Nil when all of it fits, or nobody knows.
    func fitting(_ r: Recipe) -> (output: Double, dose: Double)? {
        guard let room, let held = r.mostHeld, held > room, let out = r.output, room > 0 else { return nil }
        let less = (out * room / held / 5).rounded(.down) * 5
        return less > 0 ? (less, (r.dose * less / out * 10).rounded() / 10) : nil
    }
    /// What a brew may ask for. Nobody has to describe a machine before using it.
    var can: Abilities { abilities ?? .unknown }

    /// Why a recipe doesn't suit this machine, in plain words. Empty when it does, or when nobody knows.
    func misfits(_ r: Recipe) -> [String] {
        if !r.method.weighsBeverage, let drain = drains {
            if drain == .onCup, r.steps.contains(where: { $0.action == .closeValve }) { return [tr("it closes a valve on the way, and this brewer only holds water while it is off the cup")] }
            if r.usesValve, drain == .open { return [tr("it opens and closes a valve, and this brewer is always open")] }
            if r.usesValve, drain == .plunger { return [tr("it opens and closes a valve, and this brewer has a plunger")] }
            if let fit = fitting(r), let room, let held = r.mostHeld { return [tr("it runs over: \(name) holds about \(Words.number(room, 0)) g of water, and this recipe pours \(Words.number(held, 0)) g into it while it is closed. \(Words.number(fit.output, 0)) g of water with \(Words.number(fit.dose)) g of coffee fits")] }
            if r.isPressed, drain != .plunger { return [tr("it is pressed with a plunger, and this brewer has none")] }
        }
        guard isMachine, r.method.weighsBeverage, let a = abilities else { return [] }
        var out: [String] = []
        let bars = r.steps.compactMap(\.pressure).flatMap(\.points).map(\.value)
        if let high = bars.max() {
            if !a.setsPressure, high < 8 { out.append(tr("it wants \(Words.number(high)) bar, and this machine can't set the pressure")) }
            else if a.setsPressure, let most = a.pressure?.high, high > most + 0.5 { out.append(tr("it wants \(Words.number(high)) bar, and this machine goes to \(Words.number(most))")) }
        }
        if let y = r.yield, let most = a.most, y > most { out.append(tr("it makes \(Words.number(y)) g, and this machine makes \(Words.number(most)) ml at most")) }
        if a.setsTemperature, !takesKettle, let t = r.temperature, let range = a.temperature, !range.contains(t) { out.append(tr("it wants \(Words.number(t)) °C, and this machine goes from \(Words.number(range.low)) to \(Words.number(range.high))")) }
        return out
    }
}

/// Something used beside the grinder and the brewer.
public struct Accessory: Item {
    public static let kind = ItemKind.accessory
    public enum Use: String, Codable, CaseIterable, Sendable { case slowFeeder, basket, paperFilter, puckScreen, distributor, tamper, kettle, tdsMeter, colorMeter, other }
    public enum Place: String, Codable, CaseIterable, Sendable { case under, top }
    public var id = UUID()
    public var name: String
    public var use: Use = .other
    public var model: String?
    /// What its dial is usually set to, such as a slow feeder's speed.
    public var setting: String?
    /// Grams of beans each second, for a slow feeder.
    public var rate: Double?
    public var rateIsMeasured = false
    /// What a color meter's numbers mean, such as "Agtron Gourmet".
    public var scale: String?
    /// Millimetres, for a basket and what goes into one. The inner one is the narrower lower part of a step-down basket.
    public var diameter, innerDiameter: Double?
    /// Grams of coffee a basket is made for.
    public var doses: Span?
    /// Under the coffee or on top, for a paper or a screen.
    public var place: Place?
    /// The grinder or brewer it belongs to.
    public var goesWith: [Link] = []
    /// It is used for every brew with those.
    public var isUsual = false
    /// The person's own photo of it. Without one it is drawn.
    public var pictures: [Picture]?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String, use: Use = .other) { self.name = name; self.use = use }
    public var title: String { name }
}

/// An accessory as one brew used it.
public struct UsedAccessory: Codable, Hashable, Sendable {
    public var id: UUID?
    public var name: String
    public var use: Accessory.Use = .other
    public var setting: String?
    public var diameter, innerDiameter: Double?
    public var doses: Span?
    public var place: Accessory.Place?
    public init(id: UUID? = nil, name: String, use: Accessory.Use = .other, setting: String? = nil) { self.id = id; self.name = name; self.use = use; self.setting = setting }
    public init(_ a: Accessory) { self.init(id: a.id, name: a.name, use: a.use, setting: a.setting); diameter = a.diameter; innerDiameter = a.innerDiameter; doses = a.doses; place = a.place }
    public var words: String { setting.map { "\(name), \($0)" } ?? name }
}

public extension Setup {
    /// Adds what is always used with these grinders and brewers. What was chosen by hand stays.
    mutating func addUsual(_ things: [UUID], from all: [Accessory]) {
        // A recipe that says what is in the basket is believed.
        let filled = PuckPart.allCases.filter { !parts($0).isEmpty }
        for a in all where a.isUsual && !a.isArchived && !(a.part.map(filled.contains) ?? false) && a.goesWith.contains(where: { l in l.id.map(things.contains) ?? false }) {
            if a.use == .slowFeeder { slowFeeding = slowFeeding ?? SlowFeeding(a) } else if a.isForBrewing, !uses(a) { accessories.append(UsedAccessory(a)) }
        }
    }
    /// Takes away what only belonged to a grinder or brewer that isn't used any more.
    mutating func removeUsual(of thing: UUID, from all: [Accessory]) {
        for a in all where a.isUsual && a.goesWith.contains(where: { $0.id == thing }) { remove(a) }
    }
    func uses(_ a: Accessory) -> Bool { a.use == .slowFeeder ? slowFeeding?.feeder == a.name : accessories.contains { $0.id == a.id } }
    mutating func add(_ a: Accessory) { if a.use == .slowFeeder { slowFeeding = SlowFeeding(a) } else if let p = a.part { put(a, p) } else if !uses(a) { accessories.append(UsedAccessory(a)) } }
    mutating func remove(_ a: Accessory) { if a.use == .slowFeeder { if uses(a) { slowFeeding = nil } } else { accessories.removeAll { $0.id == a.id } } }
}

public extension Accessory {
    /// Meters measure a brew afterwards. The rest takes part in it.
    var isForBrewing: Bool { ![.tdsMeter, .colorMeter].contains(use) }
}

public extension SlowFeeding {
    init(_ a: Accessory) { self.init(feeder: a.name, setting: a.setting, rate: a.rate); rateIsMeasured = a.rateIsMeasured }
    var words: String {
        let t = [feeder, setting, rate.map { Words.number($0, 2) + " g/s" }].compactMap { $0 }.joined(separator: ", ")
        return t.isEmpty ? tr("yes") : t
    }
}

/// A server, cup or anything else whose empty weight is known, so what is in it can be weighed.
public struct Vessel: Item {
    public static let kind = ItemKind.vessel
    public enum Use: String, Codable, CaseIterable, Sendable { case server, cup, brewer, portafilter, other }
    public var id = UUID()
    public var name: String
    public var use: Use = .server
    /// Empty and dry.
    public var grams: Double
    /// Read from a scale by the app. False when it was typed.
    public var isWeighed = false
    /// The person's own photo of it. Without one it is drawn.
    public var pictures: [Picture]?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String, use: Use = .server, grams: Double) { self.name = name; self.use = use; self.grams = grams }
    public var title: String { name }
}

/// How the coffee in the cup was weighed: the full vessel, less the empty one.
public struct CupWeight: Codable, Hashable, Sendable {
    public var vessel: Link?
    /// Grams.
    public var full, empty: Double
    public init(vessel: Link? = nil, full: Double, empty: Double) { self.vessel = vessel; self.full = full; self.empty = empty }

    public enum Doubt: Hashable, Sendable {
        /// Less on the scale than the vessel alone weighs.
        case lighterThanEmpty
        case nothing
        /// More coffee than water went in. The brewer may still be on top.
        case moreThanWater
        /// Nearly all of the water. A bed of coffee always keeps some.
        case almostAllWater
        /// Far less than a bed of coffee keeps. The scale may have been set to zero with things on it.
        case littleForWater
    }
    public var beverage: Double { full - empty }
    /// What can't be right about it. The first two never become a result.
    public func doubt(water: Double?, dose: Double?) -> Doubt? {
        if beverage < -0.5 { return .lighterThanEmpty }
        if beverage < 1 { return .nothing }
        if let water, water > 0 {
            if beverage > water + 0.5 { return .moreThanWater }
            if let dose, beverage > water - dose * 0.8 { return .almostAllWater }
            if let dose, beverage < water - dose * 4 { return .littleForWater }
        }
        return nil
    }
}

/// How dark a roast is, as one meter saw it. The number means nothing without the rest.
public struct RoastColor: Codable, Hashable, Sendable {
    public var value: Double
    public var scale: String?
    /// Measured on ground coffee, not on whole beans.
    public var isGround = false
    public var meter: Link?
    public init(value: Double, scale: String? = nil, isGround: Bool = false, meter: Link? = nil) { self.value = value; self.scale = scale; self.isGround = isGround; self.meter = meter }
}

/// Before accessories were things of their own, a grinder and a brewer named them in words.
public enum AccessoryWords {
    /// Takes the words out of a grinder or brewer, and gives back the accessories they stand for.
    public static func split(_ g: inout Grinder, known: [Accessory]) -> Accessory? {
        guard let name = g.slowFeeder?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        g.slowFeeder = nil
        return made(name, .slowFeeder, with: Link(id: g.id, name: g.name), usual: false, known: known)
    }
    public static func split(_ b: inout Brewer, known: [Accessory]) -> [Accessory] {
        let names = b.accessories.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        b.accessories = []
        var known = known
        return names.map { n in let a = made(n, .other, with: Link(id: b.id, name: b.name), usual: true, known: known); known.removeAll { $0.id == a.id }; known.append(a); return a }
    }
    private static func made(_ name: String, _ use: Accessory.Use, with thing: Link, usual: Bool, known: [Accessory]) -> Accessory {
        var a = known.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } ?? Accessory(name: name, use: use)
        if !a.goesWith.contains(where: { $0.id == thing.id }) { a.goesWith.append(thing) }
        a.isUsual = a.isUsual || usual
        return a
    }
}
