import Foundation

public struct Coffee: Item {
    public static let kind = ItemKind.coffee
    public var id = UUID()
    public var name: String
    public var roaster: String?
    public var country, region, farm, producer, variety, process: String?
    /// Metres above sea level.
    public var altitude: Span?
    /// Free text, because bags say things like "nov 2025".
    public var harvest: String?
    /// True when the bag says so. False says nothing.
    public var decaf = false
    /// How dark it is as the bag says it, apart from a color somebody measured.
    public var roast: Roast?
    /// What the roaster meant it for.
    public var meant: Meant?
    /// What a blend is made of. Empty for a coffee from one place.
    public var parts: [BlendPart] = []
    public var roasterNotes: [String] = []
    public var notes: String?
    public var link: String?
    public var tags: [String] = []
    public var favorite = false
    public var pictures: [Picture] = []
    public var bags: [Bag] = []
    public var created = Date.now
    public var updated = Date.now
    public var archived: Date?

    public init(name: String) { self.name = name }
    public var title: String { name }
    public var origin: String? {
        let parts = [region, country].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Bags still in use, the oldest roast first.
    public var openBags: [Bag] {
        bags.filter { $0.finished == nil }.sorted { ($0.roasted ?? .init(year: 9999, month: 1, day: 1)) < ($1.roasted ?? .init(year: 9999, month: 1, day: 1)) }
    }
    /// Nil when no bag has a known weight. It never pretends an unknown amount is zero.
    public var remaining: Double? {
        let known = openBags.compactMap(\.remaining)
        return known.isEmpty ? nil : known.reduce(0, +)
    }
    public subscript(bag id: UUID?) -> Bag? { id.flatMap { id in bags.first { $0.id == id } } }
}

public enum Roast: String, Codable, CaseIterable, Sendable {
    case light, mediumLight, medium, mediumDark, dark
    public var words: String { switch self { case .mediumLight: tr("medium light"); case .mediumDark: tr("medium dark"); default: tr(choice: rawValue) } }
}
public enum Meant: String, Codable, CaseIterable, Sendable {
    case filter, espresso, both
    public var words: String { self == .both ? tr("filter and espresso") : tr(choice: rawValue) }
}

/// One coffee in a blend. Bags rarely say everything, so anything may be missing.
public struct BlendPart: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var country, region, variety, process: String?
    /// Percent of the blend.
    public var share: Double?
    public init(country: String? = nil, share: Double? = nil) { self.country = country; self.share = share }
    public var isEmpty: Bool { [country, region, variety, process].allSatisfy { $0?.isEmpty ?? true } && share == nil }
    /// "60 % Colombia, Huila, washed"
    public var words: String {
        let what = [country, region, variety, process].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return [share.map { "\(Words.number($0)) %" }, what.isEmpty ? nil : what].compactMap { $0 }.joined(separator: " ")
    }
}

/// One purchase of a coffee. The coffee in it is either loose in the bag or in containers taken from it.
public struct Bag: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var roasted, opened, purchased: Day?
    /// What was in the bag when it was new. Unknown is allowed.
    public var grams: Double?
    public var price: Double?
    public var currency: String?
    public var storage: String?
    /// How dark it is, as a meter saw it.
    public var color: RoastColor?
    public var notes: String?
    /// Times the bag itself was in the freezer. It counts for the coffee loose in it.
    public var frozen: [Freeze] = []
    public var containers: [Container] = []
    public var uses: [Use] = []
    public var finished: Day?

    public init(roasted: Day? = nil, grams: Double? = nil) { self.roasted = roasted; self.grams = grams }

    public subscript(container id: UUID?) -> Container? { id.flatMap { id in containers.first { $0.id == id } } }

    /// Loose in the bag: what it held, less what went into containers, less what was used from it.
    public var loose: Double? {
        grams.map { $0 - containers.reduce(0) { $0 + $1.grams } - used(from: nil) }
    }
    public func left(in container: Container) -> Double { container.grams - used(from: container.id) }
    public var remaining: Double? {
        let inside = containers.reduce(0.0) { $0 + left(in: $1) }
        if let loose { return loose + inside }
        return containers.isEmpty ? nil : inside
    }
    func used(from container: UUID?) -> Double { uses.filter { $0.container == container }.reduce(0) { $0 + $1.grams } }
}

/// A jar, tube or single dose taken out of a bag.
public struct Container: Codable, Hashable, Identifiable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable { case dose, tube, jar, bag }
    public var id = UUID()
    public var name: String?
    public var style: Style
    /// What was put in it.
    public var grams: Double
    public var filled: Day?
    /// Includes the time the bag was frozen before this was taken from it.
    public var frozen: [Freeze] = []
    public var archived: Date?

    public init(style: Style, grams: Double, filled: Day? = nil, name: String? = nil) {
        self.style = style; self.grams = grams; self.filled = filled; self.name = name
    }
}

/// One stay in the freezer. No end means it is still there.
public struct Freeze: Codable, Hashable, Sendable {
    public var from: Day
    public var to: Day?
    public init(from: Day, to: Day? = nil) { self.from = from; self.to = to }
}

/// Coffee that left a bag or container. Positive grams are taken out, negative put back.
public struct Use: Codable, Hashable, Identifiable, Sendable {
    public enum Reason: String, Codable, CaseIterable, Sendable { case brew, correction, gift, waste, removed }
    public var id = UUID()
    public var day: Day
    public var grams: Double
    public var reason: Reason
    public var container: UUID?
    public var brew: UUID?
    public init(day: Day = .today, grams: Double, reason: Reason, container: UUID? = nil, brew: UUID? = nil) {
        self.day = day; self.grams = grams; self.reason = reason; self.container = container; self.brew = brew
    }
}

/// Days since roast, told apart from days in the freezer. It counts days and claims nothing about freshness.
public struct Age: Hashable, Sendable {
    /// Calendar days since the roast.
    public var total: Int
    public var frozen: Int
    public var isFrozen: Bool
    public var outside: Int { max(total - frozen, 0) }

    public init?(roasted: Day?, frozen spans: [Freeze], on day: Day = .today) {
        guard let roasted, roasted <= day else { return nil }
        total = roasted.days(until: day)
        isFrozen = spans.contains { $0.from <= day && ($0.to.map { $0 > day } ?? true) }
        // Overlapping stays count once.
        var days = 0, reached = roasted
        for span in spans.sorted(by: { $0.from < $1.from }) {
            let start = max(span.from, reached), end = min(span.to ?? day, day)
            if start < end { days += start.days(until: end); reached = end }
        }
        frozen = days
    }
}

// MARK: - Moving coffee around

public enum InventoryProblem: Error, Equatable, Sendable {
    case notEnough(available: Double)
    case missing
    case invalidAmount
    case datesOutOfOrder
}

public extension Coffee {
    mutating func edit(bag id: UUID, _ change: (inout Bag) throws -> Void) throws {
        guard let i = bags.firstIndex(where: { $0.id == id }) else { throw InventoryProblem.missing }
        try change(&bags[i])
    }

    /// Counts a brew's dose once, however many times the brew is saved. Nil grams removes it again.
    mutating func recordBrew(_ brew: UUID, grams: Double?, bag: UUID?, container: UUID?, day: Day = .today) {
        for i in bags.indices { bags[i].uses.removeAll { $0.brew == brew } }
        guard let grams, grams > 0, let i = bags.firstIndex(where: { $0.id == bag }) else { return }
        let known = bags[i][container: container] != nil ? container : nil
        bags[i].uses.append(Use(day: day, grams: grams, reason: .brew, container: known, brew: brew))
    }

    /// Where a brew's coffee came from, if it is still counted.
    func use(for brew: UUID) -> (bag: Bag, use: Use)? {
        for bag in bags { if let use = bag.uses.first(where: { $0.brew == brew }) { return (bag, use) } }
        return nil
    }
}

public extension Bag {
    /// Whether the coffee was weighed in the same place after this use. Then what is left is what the scale said.
    func wasWeighed(after use: Use) -> Bool {
        uses.firstIndex { $0.id == use.id }.map { i in uses[i...].contains { $0.reason == .correction && $0.container == use.container } } ?? false
    }

    /// Takes coffee loose in the bag and puts it in new containers of the same size.
    mutating func divide(into count: Int, of size: Double, style: Container.Style, on day: Day = .today, freeze: Bool, name: String? = nil) throws {
        guard count > 0, count <= 100, size > 0, size.isFinite else { throw InventoryProblem.invalidAmount }
        if let loose, loose + 0.05 < size * Double(count) { throw InventoryProblem.notEnough(available: loose) }
        // Coming out of a frozen bag ends that stay for the new containers, or carries it on.
        var past = frozen.filter { $0.from <= day }
        let still = past.last.map { $0.to == nil } ?? false
        if still, !freeze { past[past.count - 1].to = day }
        if freeze, !still { past.append(Freeze(from: day)) }
        for n in 0..<count {
            var c = Container(style: style, grams: size, filled: day, name: count == 1 ? name : name.map { "\($0) \(n + 1)" })
            c.frozen = past
            containers.append(c)
        }
    }

    /// Freezes or thaws the bag (container nil) or one container.
    mutating func setFrozen(_ frozenNow: Bool, container id: UUID?, on day: Day = .today) throws {
        func change(_ spans: inout [Freeze]) throws {
            if let last = spans.last, last.to == nil {
                guard !frozenNow else { return }
                guard last.from <= day else { throw InventoryProblem.datesOutOfOrder }
                spans[spans.count - 1].to = day
            } else if frozenNow {
                if let to = spans.last?.to, to > day { throw InventoryProblem.datesOutOfOrder }
                spans.append(Freeze(from: day))
            }
        }
        if let id {
            guard let i = containers.firstIndex(where: { $0.id == id }) else { throw InventoryProblem.missing }
            try change(&containers[i].frozen)
        } else { try change(&frozen) }
    }

    /// Sets what is left by adding a correction, so earlier uses stay as they were.
    mutating func correct(container id: UUID?, to grams: Double, on day: Day = .today) throws {
        guard grams >= 0, grams.isFinite else { throw InventoryProblem.invalidAmount }
        let now: Double
        if let id {
            guard let c = self[container: id] else { throw InventoryProblem.missing }
            now = left(in: c)
        } else if let loose { now = loose } else { self.grams = grams + containers.reduce(0) { $0 + $1.grams } + used(from: nil); return }
        if abs(now - grams) > 0.001 { uses.append(Use(day: day, grams: now - grams, reason: .correction, container: id)) }
    }

    /// Removes a container. What is left goes back in the bag, or is gone.
    mutating func remove(container id: UUID, puttingBack: Bool, on day: Day = .today) throws {
        guard let c = self[container: id] else { throw InventoryProblem.missing }
        let rest = left(in: c)
        // Its uses stay, counted on the bag, so the coffee doesn't come back to life.
        for i in uses.indices where uses[i].container == id { uses[i].container = nil }
        if !puttingBack, abs(rest) > 0.001 { uses.append(Use(day: day, grams: rest, reason: .removed)) }
        containers.removeAll { $0.id == id }
    }

    func age(of container: UUID?, on day: Day = .today) -> Age? {
        Age(roasted: roasted, frozen: self[container: container]?.frozen ?? frozen, on: day)
    }
    func isFrozen(_ container: UUID? = nil) -> Bool { (self[container: container]?.frozen ?? frozen).last.map { $0.to == nil } ?? false }
}
