import Foundation

/// Which brews to show. Everything that is set has to fit.
public struct BrewFilter: Hashable, Sendable {
    /// Shots, or everything that is poured or soaked. Nil for both.
    public var isShot: Bool?
    public var coffee: Link?
    public var grinder: Link?
    public var isFavorite = false
    /// Only brews that got at least this many of 10.
    public var liked: Double?
    public init() {}
    public var isEmpty: Bool { self == BrewFilter() }

    public func fits(_ b: Brew) -> Bool {
        (isShot.map { $0 == b.method.weighsBeverage } ?? true) && Self.same(coffee, b.coffee.map { Link(id: $0.id, name: $0.name) }) && Self.same(grinder, b.usedGrinder)
            && (!isFavorite || b.favorite) && (liked.map { (b.tasting?.enjoyment ?? -1) >= $0 } ?? true)
    }
    /// Things without an id, or deleted ones, are still found by their name.
    static func same(_ wanted: Link?, _ has: Link?) -> Bool {
        guard let wanted else { return true }
        guard let has else { return false }
        return wanted.id != nil && has.id != nil ? wanted.id == has.id : wanted.name == has.name
    }

    /// What could be chosen, the latest used first and each once.
    public static func coffees(in brews: [Brew]) -> [Link] { unique(brews.compactMap { $0.coffee.map { Link(id: $0.id, name: $0.name) } }) }
    public static func grinders(in brews: [Brew]) -> [Link] { unique(brews.compactMap(\.usedGrinder)) }
    private static func unique(_ all: [Link]) -> [Link] { var seen = Set<String>(); return all.filter { seen.insert($0.id?.uuidString ?? $0.name).inserted } }
}

public extension Brew {
    var usedGrinder: Link? { grinder.map { Link(id: $0.id, name: $0.name) } ?? setup.grinder }

    /// Whether every word is somewhere in what is known about it. `coffee` adds where it is from, which a brew doesn't keep.
    func matches(_ search: String, coffee c: Coffee? = nil) -> Bool {
        let words = search.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        var known = [coffee?.name, coffee?.roaster, recipe?.name, variation?.name, methodName, notes, usedGrinder?.name, brewer?.name ?? setup.brewer?.name, brewer?.model, water?.name ?? setup.water?.name, recordedIn, simulated ? "simulated " + tr("simulated") : nil, method.weighsBeverage ? "shot espresso " + tr("shot") : "pour-over " + tr("pour-over")]
        known += [tasting?.notes, tasting?.hot, tasting?.warm, tasting?.cool, c?.country, c?.region, c?.farm, c?.producer, c?.variety, c?.process, c?.decaf == true ? "decaf " + tr("decaf") : nil]
        known += (tasting?.words ?? []) + (c?.tags ?? []) + setup.accessories.map(\.name) + (c?.parts ?? []).flatMap { [$0.country, $0.region, $0.variety, $0.process] }
        let text = known.compactMap { $0 }.joined(separator: "\n")
        return words.allSatisfy { text.localizedStandardContains($0) }
    }
}
