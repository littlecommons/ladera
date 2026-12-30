import Foundation

/// A grinder with one burr set in it. The same grinder with other burrs is another profile,
/// because a setting only means something for that pair.
public struct Grinder: Item {
    public static let kind = ItemKind.grinder
    public var id = UUID()
    public var name: String
    public var model, burrs, burrGeometry: String?
    /// Millimetres.
    public var burrDiameter: Double?
    /// What the numbers on the dial mean: where zero is, clicks or steps.
    public var settingReference: String?
    public var adjustableSpeed = false
    /// Revolutions per minute.
    public var speedRange: Span?
    /// Only in files and brews from before accessories were things of their own.
    public var slowFeeder: String?
    /// The person's own photo of it. Without one it is drawn.
    public var pictures: [Picture]?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String) { self.name = name }
    public var title: String { name }
}

/// A dripper, or an espresso machine when it is for espresso.
public struct Brewer: Item {
    public static let kind = ItemKind.brewer
    public enum Use: String, Codable, CaseIterable, Sendable { case filter, espresso, other }
    public var id = UUID()
    public var name: String
    public var use: Use = .filter
    public var model, material, size, filter, basket: String?
    /// How the coffee leaves a brewer, which decides what recipes work on it. Nil until somebody said so.
    public enum Drain: String, Codable, CaseIterable, Sendable {
        /// By itself, from the first drop.
        case open
        /// It can be opened and closed.
        case valve
        /// It holds everything until it stands on a cup.
        case onCup
        /// A plunger pushes it out.
        case plunger
    }
    public var drain: Drain?
    /// Grams of water it takes while nothing runs out. Only for one that can hold it back.
    public var holds: Double?
    /// What a machine can do. Nil until somebody said so.
    public var abilities: Abilities?
    /// Only in files and brews from before accessories were things of their own.
    public var accessories: [String] = []
    /// The person's own photo of it. Without one it is drawn.
    public var pictures: [Picture]?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String, use: Use = .filter) { self.name = name; self.use = use }
    public var title: String { name }
}

/// Missing minerals stay missing. Nothing is worked out from the name.
public struct Water: Item {
    public static let kind = ItemKind.water
    public var id = UUID()
    public var name: String
    /// General hardness and alkalinity, in the unit given by `basis`.
    public var hardness, alkalinity: Double?
    /// Milligrams per litre of each ion.
    public var calcium, magnesium, bicarbonate, sodium, potassium, chloride, sulfate: Double?
    /// Total dissolved solids, milligrams per litre.
    public var dissolvedSolids: Double?
    /// What hardness and alkalinity are counted as, such as "ppm as CaCO3" or "°dH".
    public var basis: String?
    public var recipe: String?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String) { self.name = name }
    public var title: String { name }
}

public struct Collection: Item {
    public static let kind = ItemKind.collection
    public struct Entry: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var number: Int?
        public var coffee: Link?
        public var note: String?
        public var opened: Day?
        public init(number: Int? = nil, coffee: Link? = nil) { self.number = number; self.coffee = coffee }
    }
    public var id = UUID()
    public var name: String
    public var numbered = false
    public var notes: String?
    public var entries: [Entry] = []
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String) { self.name = name }
    public var title: String { name }
}

/// A scale or sensor the person has used.
public struct Device: Item {
    public static let kind = ItemKind.device
    public enum Model: String, Codable, CaseIterable, Sendable {
        case timemoreDot, bookooUltra, bookooMini, bookooEspressoMonitor, difluidR2
        public var measuresPressure: Bool { self == .bookooEspressoMonitor }
        public var measuresStrength: Bool { self == .difluidR2 }
        public var weighs: Bool { !measuresPressure && !measuresStrength }
    }
    public var id = UUID()
    public var name: String
    public var model: Model
    /// How this phone knows it. It means nothing on another phone, so exports leave it out.
    public var peripheral: UUID?
    public var firmware: String?
    public var lastSeen: Date?
    /// The person compared the app's reading with the device. Only then may the app send commands to it.
    public var readingChecked: Date?
    public var notes: String?
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?
    public init(name: String, model: Model) { self.name = name; self.model = model }
    public var title: String { name }
}
