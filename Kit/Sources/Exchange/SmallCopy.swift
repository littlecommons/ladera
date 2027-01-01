import Foundation
import Model

/// The small copy of a recipe that goes online with a link. It is put together from the fields in `Online` and nothing else,
/// with new ids each time, so two links never show that they come from the same person.
public struct SmallCopy: Sendable {
    /// What someone lets go along.
    public struct Choice: Codable, Hashable, Sendable {
        public var coffee = true, equipment = true, pictures = true, notes = true
        /// Pictures left out one by one, by their id on this phone.
        public var without: Set<UUID> = []
        public init() {}
    }
    /// What a picture shows.
    public enum Of: String, Codable, CaseIterable, Sendable { case recipe, coffee, brewer, grinder }
    public struct Shot: Identifiable, Sendable {
        public var id: UUID
        public var of: Of
        public var data: Data
        public init(id: UUID, of: Of, data: Data) { self.id = id; self.of = of; self.data = data }
    }
    public static let mostPictures = 3

    public private(set) var file: JSONValue
    public private(set) var by: String?
    public private(set) var pictures: [Shot]
    /// Why it can't go online like this, in plain words.
    public private(set) var problems: [String] = []

    /// - Parameter pictures: made with `Pictures.small`, in the order they should be shown.
    public init(of recipe: Recipe, with library: Parcel, choice: Choice = Choice(), by: String? = nil, pictures: [Shot] = []) {
        var wrong: [String] = []
        let things = Self.things(of: recipe, in: library, choice: choice)
        // Each thing gets an id of its own that holds only inside this copy.
        var renamed: [UUID: String] = [:]
        for t in things.all { renamed[t.id] = UUID().uuidString }
        /// A name, and an id only when the thing itself comes along.
        func link(_ l: Link?) -> JSONValue? { l.map { l in
            var out: [String: JSONValue] = ["name": .string(l.name)]
            if let id = l.id.flatMap({ renamed[$0] }) { out["id"] = .string(id) }
            return .object(out)
        } }
        func json(_ item: any Item) -> JSONValue { (try? Parcel.json(item)) ?? .object([:]) }

        var r = json(recipe)
        r["id"] = .string(UUID().uuidString)
        r["coffee"] = choice.coffee ? link(recipe.coffee) : nil
        var setup = r["setup"] ?? .object([:])
        if choice.equipment {
            for (key, l) in [("brewer", recipe.setup.brewer), ("grinder", recipe.setup.grinder), ("water", recipe.setup.water)] { setup[key] = link(l) }
            r["madeFor"] = link(recipe.madeFor)
        } else {
            // A number on a dial says nothing without its grinder. "medium" does.
            let grind = recipe.setup.grind.flatMap { $0.contains(where: \.isNumber) ? nil : $0 }
            setup = .object([:])
            setup["grind"] = grind.map { .string($0) }
            setup["preinfusion"] = recipe.setup.preinfusion.map { .number($0) }; setup["pressure"] = recipe.setup.pressure.map { .number($0) }
            r["madeFor"] = nil; r["machineNotes"] = nil
        }
        r["setup"] = setup
        if !choice.notes { for key in ["intent", "instructions", "machineNotes", "tags"] { r[key] = nil } }
        r["steps"] = .array((r["steps"]?.list ?? []).map { s in
            var s = s
            if !choice.notes { s["note"] = nil }
            if !choice.notes || !choice.equipment { s["machineNote"] = nil }
            return s
        })

        var file: JSONValue = .object(["format": .string(Format.name), "version": .number(Double(Format.version)), "recipes": .array([r])])
        for t in things.all {
            var one = json(t); one["id"] = renamed[t.id].map { .string($0) }
            file[type(of: t).kind.plural] = .array([one])
        }
        self.file = Online.file.pick(file, "", &wrong) ?? .object([:])
        if let by, case .string(let name)? = Online.by.pick(.string(by), "your name", &wrong) { self.by = name }
        self.pictures = Array(pictures.filter { choice.pictures && !choice.without.contains($0.id) && ($0.of == .coffee ? choice.coffee : $0.of == .recipe || choice.equipment) }.prefix(Self.mostPictures))
        problems = wrong
        if problems.isEmpty, let n = try? text.count, n > Online.mostText { problems = ["the recipe is too long to go online. shorten its notes, or leave them out"] }
    }

    /// The coffee and equipment of a recipe that are on this phone.
    static func things(of r: Recipe, in library: Parcel, choice: Choice = Choice()) -> (coffee: Coffee?, brewer: Brewer?, grinder: Grinder?, water: Water?, all: [any Item]) {
        func find<T: Item>(_ all: [T], _ l: Link?) -> T? { l?.id.flatMap { id in all.first { $0.id == id } } }
        let coffee = choice.coffee ? find(library.coffees, r.coffee) : nil
        let brewer = choice.equipment ? find(library.brewers, r.setup.brewer) : nil, grinder = choice.equipment ? find(library.grinders, r.setup.grinder) : nil, water = choice.equipment ? find(library.waters, r.setup.water) : nil
        return (coffee, brewer, grinder, water, ([coffee, brewer, grinder, water] as [(any Item)?]).compactMap { $0 })
    }
    /// The pictures that can go along: first one of each thing, then more of the coffee.
    public static func shown(with r: Recipe, in library: Parcel) -> [(of: Of, picture: Picture)] {
        let t = things(of: r, in: library)
        let first = [(Of.coffee, t.coffee?.pictures.first), (.brewer, t.brewer?.pictures?.first), (.grinder, t.grinder?.pictures?.first)].compactMap { of, p in p.map { (of: of, picture: $0) } }
        return Array((first + (t.coffee?.pictures.dropFirst() ?? []).map { (of: .coffee, picture: $0) }).prefix(mostPictures))
    }

    /// The recipe as the server gets it. The pictures follow it in the same order.
    var text: Data { get throws {
        var all: [String: JSONValue] = ["file": file]
        all["by"] = by.map { .string($0) }
        if !pictures.isEmpty { all["pictures"] = .array(pictures.map { .object(["of": .string($0.of.rawValue)]) }) }
        return try JSONValue.object(all).data()
    } }

    /// The same thing somebody sees who opens the link.
    public var asOpened: SharedRecipe? { try? SharedRecipe(id: "", revision: 1, by: by, file: file, pictures: pictures.map { .init(id: $0.id, of: $0.of, address: nil, data: $0.data) }) }
}
