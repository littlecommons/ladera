import Foundation

/// A finished brew. It keeps its own copy of everything it used, so later edits and deletions don't change it.
public struct Brew: Item {
    public static let kind = ItemKind.brew
    public var id = UUID()
    public var coffee: BrewCoffee?
    public var method: BrewMethod = .pourOver
    /// The person's own name for this kind of brew.
    public var methodName: String?
    /// The recipe exactly as it was when brewing started.
    public var recipe: Recipe?
    /// The variation of it that was followed. `recipe` already has its changes in it.
    public var variation: Link?
    /// What a variation, or another amount, changed in the recipe.
    public var changes: [FieldChange] = []
    /// Water or beverage for each gram of coffee that was aimed for, in a brew without a recipe.
    public var targetRatio: Double?
    /// As they were that day. Their photos stay with the real ones, so a brew never points to a photo that is gone.
    public var grinder: Grinder? { didSet { if grinder?.pictures != nil { grinder?.pictures = nil } } }
    public var brewer: Brewer? { didSet { if brewer?.pictures != nil { brewer?.pictures = nil } } }
    public var water: Water?
    /// Settings actually used, when they differ from the recipe or there was none.
    public var setup = Setup()
    public var dose: Double?
    public var temperature: Double?
    public var started = Date.now
    /// Seconds from start to finish.
    public var duration: Double = 0
    /// True when any reading came from the simulator or a replay.
    public var simulated = false
    /// The app it was written down in, when that wasn't this one. Its numbers are what that app says.
    public var recordedIn: String?
    /// The earlier brew whose line stood behind the graph.
    public var followed: Link?
    public var devices: [BrewDevice] = []
    /// Last settled weight on the scale: water poured, or beverage for espresso.
    public var finalWeight: Double?
    /// In the server before the brew.
    public var ice: Weighed?
    /// Put into the finished coffee.
    public var addedWater: Weighed?
    /// Beverage in the cup, weighed by the person. For pour-over the scale can't know it.
    public var beverage: Double?
    /// How it was weighed, when a vessel with a known weight was used.
    public var cupWeight: CupWeight?
    /// Measured with a refractometer, percent.
    public var tds: Double?
    /// What measured it.
    public var tdsMeter: Link?
    public var events: [BrewEvent] = []
    /// Stretches of the recording that don't count.
    public var excluded: [Exclusion] = []
    /// Where it began, stopped flowing and ended. Older brews have none until somebody moves one.
    public var marks: Marks?
    /// Pours as corrected by the person. Nil means detected ones are used.
    public var pours: [Pour]?
    public var tasting: Tasting?
    public var notes: String?
    public var pictures: [Picture] = []
    public var favorite = false
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?

    public init() {}
    public var title: String { coffee?.name ?? recipe?.name ?? tr("brew") }

    /// Only with a measured strength and a weighed beverage. For espresso the scale weighs the beverage itself.
    public var extraction: Double? {
        guard let tds, let dose, dose > 0, let out = beverage ?? (method.weighsBeverage ? finalWeight : nil) else { return nil }
        return tds * out / dose
    }
    /// All the water for each gram of coffee: poured, ice, and added afterwards. For espresso, the beverage.
    public var ratio: Double? {
        guard let dose, dose > 0, let w = method.weighsBeverage ? (beverage ?? finalWeight) : finalWeight else { return nil }
        return (w + besides) / dose
    }
    /// Where it begins and ends in its recording. The readings around it are kept.
    public var from: Double { marks?.begin ?? 0 }
    public var to: Double { from + duration }
    /// From the first pressure until nothing flowed any more, when a sensor saw it, or as the person set it.
    public var shotTime: Double? {
        guard method.weighsBeverage, let marks, let a = marks.begin ?? marks.firstPressure else { return nil }
        let b = marks.end ?? marks.flowEnd ?? to
        return b > a ? b - a : nil
    }
    /// Grams of ice and of water added afterwards.
    public var besides: Double { method.weighsBeverage ? 0 : (ice?.grams ?? 0) + (addedWater?.grams ?? 0) }
}

public extension Sequence<Brew> {
    /// The one the person liked most with this coffee, the latest of equals. A shot and a pour-over aren't compared.
    /// Nothing below the middle counts, because that isn't one to make again. It only says what was liked, not why.
    func liked(with coffee: UUID, isShot: Bool) -> Brew? {
        filter { $0.coffee?.id == coffee && $0.method.weighsBeverage == isShot && !$0.simulated && !$0.isArchived && ($0.tasting?.enjoyment ?? 0) >= 5 }
            .max { ($0.tasting?.enjoyment ?? 0, $0.started) < ($1.tasting?.enjoyment ?? 0, $1.started) }
    }
}

/// Moments of a brew, in seconds of its recording.
public struct Marks: Codable, Hashable, Sendable {
    /// Found in the readings.
    public var firstPressure, flowEnd: Double?
    /// Moved by the person. Nil is where it was measured.
    public var begin, end: Double?
    /// What was saved before anything was moved, to go back to.
    public var measured: Measured?
    public struct Measured: Codable, Hashable, Sendable {
        public var duration: Double
        public var finalWeight: Double?
        public init(duration: Double, finalWeight: Double?) { self.duration = duration; self.finalWeight = finalWeight }
    }
    public init(firstPressure: Double? = nil, flowEnd: Double? = nil) { self.firstPressure = firstPressure; self.flowEnd = flowEnd }
    public var isMoved: Bool { begin != nil || end != nil }
}

/// Grams that were read from the scale, or only what the recipe or the person says.
public struct Weighed: Codable, Hashable, Sendable {
    public var grams: Double
    public var isMeasured: Bool
    public init(_ grams: Double, isMeasured: Bool) { self.grams = grams; self.isMeasured = isMeasured }
}

public struct BrewCoffee: Codable, Hashable, Sendable {
    public var id: UUID?
    public var name: String
    public var roaster: String?
    public var bag, container: UUID?
    public var roasted: Day?
    public var daysSinceRoast, daysFrozen: Int?
    public var fromFrozen = false

    public init(name: String) { self.name = name }
    public init(_ coffee: Coffee, bag: Bag? = nil, container: UUID? = nil, on day: Day = .today) {
        id = coffee.id; name = coffee.name; roaster = coffee.roaster
        self.bag = bag?.id; self.container = container; roasted = bag?.roasted
        let age = bag?.age(of: container, on: day)
        daysSinceRoast = age?.total; daysFrozen = age?.frozen; fromFrozen = bag?.isFrozen(container) ?? false
    }
}

public struct BrewDevice: Codable, Hashable, Sendable {
    public var name: String
    public var model: String
    public var firmware: String?
    public init(name: String, model: String, firmware: String? = nil) { self.name = name; self.model = model; self.firmware = firmware }
}

public struct BrewEvent: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case step, tare, skipped, handsOnStart, handsOnEnd, lifted, returned, scaleLost, scaleBack, pressureLost, pressureBack
        case firstDrip, drawdownEnd, note, recovered, finished
    }
    public var id = UUID()
    public var at: Double
    public var kind: Kind
    /// Which step of the recipe, counted from zero.
    public var step: Int?
    public var text: String?
    /// Grams, for tares and corrections.
    public var value: Double?
    /// For a step: what ended the one before it. Nil when somebody went on by hand, or in an older brew.
    public var ended: Ending?
    public init(_ kind: Kind, at: Double, step: Int? = nil, text: String? = nil, value: Double? = nil) {
        self.kind = kind; self.at = at; self.step = step; self.text = text; self.value = value
    }
}

public struct Exclusion: Codable, Hashable, Sendable {
    public enum Reason: String, Codable, CaseIterable, Sendable { case handsOn, settling, lifted, bump }
    public var from, to: Double
    public var reason: Reason
    public init(from: Double, to: Double, reason: Reason) { self.from = from; self.to = to; self.reason = reason }
}

public struct Pour: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var from, to: Double
    public init(from: Double, to: Double) { self.from = from; self.to = to }
}

/// Every reading at full precision, kept apart from the brew because it is large. Times are seconds since the start.
public struct Recording: Codable, Hashable, Sendable {
    public struct Weight: Codable, Hashable, Sendable {
        public var t, grams: Double
        /// Flow as the scale reports it, grams each second.
        public var flow: Double?
        /// The scale's own clock, in seconds.
        public var deviceTime: Double?
        public init(t: Double, grams: Double, flow: Double? = nil, deviceTime: Double? = nil) { self.t = t; self.grams = grams; self.flow = flow; self.deviceTime = deviceTime }
    }
    public struct Pressure: Codable, Hashable, Sendable {
        public var t, bar: Double
        public init(t: Double, bar: Double) { self.t = t; self.bar = bar }
    }
    /// Grams exactly as the scale sent them. `offsets` turn them into water or beverage.
    public var weight: [Weight] = []
    public var pressure: [Pressure] = []
    /// From time `at`, subtract `value` from the raw grams.
    public var offsets: [Curve.Point] = []
    public init() {}

    public func offset(at t: Double) -> Double { offsets.last { $0.at <= t }?.value ?? offsets.first?.value ?? 0 }
}

public struct Tasting: Codable, Hashable, Sendable {
    public enum Quality: String, Codable, CaseIterable, Sendable {
        case sweetness, acidity, clarity, body, balance, floral, fruit, ripeness, finish, astringency
    }
    public struct Rating: Codable, Hashable, Sendable {
        public var quality: Quality
        /// 0 to 10. Qualities without a rating are simply absent.
        public var value: Double
        public init(_ quality: Quality, _ value: Double) { self.quality = quality; self.value = value }
    }
    public var ratings: [Rating] = []
    /// How much it was enjoyed, 0 to 10. Apart from how well it seems extracted.
    public var enjoyment: Double?
    public var extractionQuality: Double?
    public var words: [String] = []
    public var hot, warm, cool, notes: String?
    public init() {}
    public var isEmpty: Bool { self == Tasting() }
    public subscript(quality: Quality) -> Double? {
        get { ratings.first { $0.quality == quality }?.value }
        set {
            ratings.removeAll { $0.quality == quality }
            if let newValue { ratings.append(Rating(quality, newValue)); ratings.sort { Quality.allCases.firstIndex(of: $0.quality)! < Quality.allCases.firstIndex(of: $1.quality)! } }
        }
    }
}

/// One thing that happened during a brew, in the order it happened. The journal is made of these.
public enum BrewLine: Codable, Sendable, Equatable {
    case start(Brew)
    case weight(Recording.Weight)
    case pressure(Recording.Pressure)
    case offset(Curve.Point)
    case event(BrewEvent)
    case exclusion(Exclusion)
}
