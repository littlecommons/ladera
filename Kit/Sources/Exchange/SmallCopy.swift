import Brewing
import Foundation
import Model

/// The small copy of a recipe or a brew that goes online with a link. It is put together from the fields in `Online` and nothing
/// else, with new ids each time, so two links never show that they come from the same person.
public struct SmallCopy: Sendable {
    /// What someone lets go along.
    public struct Choice: Codable, Hashable, Sendable {
        public var coffee = true, equipment = true, pictures = true, notes = true
        /// Only for a brew: the recipe that was followed, how it tasted, and the notes on that brew. Nobody writes those for strangers, so they stay unless asked for.
        public var recipe = true, tasting = true, brewNotes = false
        /// Pictures left out one by one, by their id on this phone.
        public var without: Set<UUID> = []
        public init() {}
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func flag(_ k: CodingKeys, _ usual: Bool) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: k) ?? usual }
            coffee = try flag(.coffee, true); equipment = try flag(.equipment, true); pictures = try flag(.pictures, true); notes = try flag(.notes, true)
            recipe = try flag(.recipe, true); tasting = try flag(.tasting, true); brewNotes = try flag(.brewNotes, false)
            without = try c.decodeIfPresent(Set<UUID>.self, forKey: .without) ?? []
        }
    }
    /// What a picture shows.
    public enum Of: String, Codable, CaseIterable, Sendable { case recipe, brew, coffee, brewer, grinder }
    public struct Shot: Identifiable, Sendable {
        public var id: UUID
        public var of: Of
        public var data: Data
        public init(id: UUID, of: Of, data: Data) { self.id = id; self.of = of; self.data = data }
    }
    public static let mostPictures = 3

    public private(set) var file: JSONValue
    /// How it went, when it is a brew.
    public private(set) var brew: JSONValue?
    public private(set) var by: String?
    public private(set) var pictures: [Shot]
    /// Why it can't go online like this, in plain words.
    public private(set) var problems: [String] = []

    /// - Parameter pictures: made with `Pictures.small`, in the order they should be shown.
    public init(of recipe: Recipe, with library: Parcel, choice: Choice = Choice(), by: String? = nil, pictures: [Shot] = []) {
        self.init(recipe, nil, Self.things(of: recipe, in: library, choice: choice), choice, by, pictures)
    }

    /// A brew as the app shows it: its lines and figures, and never its readings.
    public init(of brew: Brew, _ recording: Recording?, with library: Parcel, choice: Choice = Choice(), by: String? = nil, pictures: [Shot] = []) {
        self.init(choice.recipe ? brew.recipe : nil, HowItWent(brew, recording ?? Recording(), points: Online.mostPoints), Self.things(of: brew, in: library, choice: choice), choice, by, pictures)
    }

    private init(_ recipe: Recipe?, _ went: HowItWent?, _ things: [any Item], _ choice: Choice, _ by: String?, _ pictures: [Shot]) {
        var wrong: [String] = []
        // Each thing gets an id of its own that holds only inside this copy.
        var renamed: [UUID: String] = [:]
        for t in things { renamed[t.id] = UUID().uuidString }
        /// A name, and an id only when the thing itself comes along.
        func link(_ l: Link?) -> JSONValue? { l.map { l in
            var out: [String: JSONValue] = ["name": .string(l.name)]
            if let id = l.id.flatMap({ renamed[$0] }) { out["id"] = .string(id) }
            return .object(out)
        } }
        func json(_ item: any Item) -> JSONValue { (try? Parcel.json(item)) ?? .object([:]) }
        func setup(_ s: Setup, _ given: JSONValue?) -> JSONValue {
            var out = given ?? .object([:])
            if choice.equipment { for (key, l) in [("brewer", s.brewer), ("grinder", s.grinder), ("water", s.water)] { out[key] = link(l) }; return out }
            // A number on a dial says nothing without its grinder. "medium" does.
            out = .object([:])
            out["grind"] = s.grind.flatMap { $0.contains(where: \.isNumber) ? nil : .string($0) }
            out["preinfusion"] = s.preinfusion.map { .number($0) }; out["pressure"] = s.pressure.map { .number($0) }
            return out
        }

        var file: JSONValue = .object(["format": .string(Format.name), "version": .number(Double(Format.version))])
        if let recipe {
            var r = json(recipe)
            r["id"] = .string(UUID().uuidString)
            r["coffee"] = choice.coffee ? link(recipe.coffee) : nil
            r["setup"] = setup(recipe.setup, r["setup"])
            r["madeFor"] = choice.equipment ? link(recipe.madeFor) : nil
            if !choice.equipment { r["machineNotes"] = nil }
            if !choice.notes { for key in ["intent", "instructions", "machineNotes", "tags"] { r[key] = nil } }
            r["steps"] = .array((r["steps"]?.list ?? []).map { s in
                var s = s
                if !choice.notes { s["note"] = nil }
                if !choice.notes || !choice.equipment { s["machineNote"] = nil }
                return s
            })
            file["recipes"] = .array([r])
        }
        for t in things {
            var one = json(t); one["id"] = renamed[t.id].map { .string($0) }
            file[type(of: t).kind.plural] = .array([one])
        }
        self.file = (went == nil ? Online.file : Online.fileOfBrew).pick(file, "", &wrong) ?? .object([:])

        if var w = went {
            if !choice.coffee { w.daysSinceRoast = nil; w.daysFrozen = nil; w.fromFrozen = false }
            if !choice.tasting { w.tasting = nil }
            if !choice.brewNotes { w.notes = nil }
            // Without the recipe nothing says what it had asked for.
            if recipe == nil { w.changes = []; for i in w.pours.indices { w.pours[i].planned = nil }; for i in w.stages.indices { w.stages[i].planned = nil } }
            w.changes.removeAll { c in
                let isMachines = c.name.hasSuffix("on the machine")
                return (isMachines || c.name.hasSuffix(" note")) && !choice.notes || (isMachines || Setup.changeNames.contains(c.name)) && !choice.equipment
            }
            // A whole note is too long for a line that only says what was different.
            w.changes = w.changes.prefix(20).map { c in [c.from, c.to].contains { ($0?.unicodeScalars.count ?? 0) > 120 } ? FieldChange(c.name, from: nil, to: nil) : c }
            var b = (try? JSONValue(data: JSON.encoder().encode(w))) ?? .object([:])
            b["setup"] = w.setup.map { setup($0, b["setup"]) }
            if b["setup"] == .object([:]) { b["setup"] = nil }
            brew = Online.brew.pick(b, tr("the brew"), &wrong)
            if brew == nil, wrong.isEmpty { wrong.append(tr("there's nothing in this brew to share")) }
        }
        if let by, case .string(let name)? = Online.by.pick(.string(by), tr("your name"), &wrong) { self.by = name }
        self.pictures = Array(pictures.filter { p in
            guard choice.pictures, !choice.without.contains(p.id) else { return false }
            return switch p.of { case .brew: went != nil; case .recipe: recipe != nil; case .coffee: choice.coffee; case .brewer, .grinder: choice.equipment }
        }.prefix(Self.mostPictures))
        problems = wrong
        if problems.isEmpty, let n = try? text.count, n > (went == nil ? Online.mostText : Online.mostOfBrew) { problems = [tr("\(went == nil ? tr("the recipe") : tr("it")) is too long to go online. shorten its notes, or leave them out")] }
    }

    private static func find<T: Item>(_ all: [T], _ l: Link?) -> T? { l?.id.flatMap { id in all.first { $0.id == id } } }
    /// The coffee and equipment of a recipe that are on this phone.
    static func things(of r: Recipe, in library: Parcel, choice: Choice = Choice()) -> [any Item] {
        let coffee: [(any Item)?] = choice.coffee ? [find(library.coffees, r.coffee)] : []
        let equipment: [(any Item)?] = choice.equipment ? [find(library.brewers, r.setup.brewer), find(library.grinders, r.setup.grinder), find(library.waters, r.setup.water)] : []
        return (coffee + equipment).compactMap { $0 }
    }
    /// What a brew was made with. It keeps its own equipment as it was that day, and the coffee is there at least by its name.
    static func things(of b: Brew, in library: Parcel, choice: Choice = Choice()) -> [any Item] {
        let s = b.used
        func own<T: Item>(_ mine: T?, _ all: [T], _ l: Link?) -> T? { mine ?? find(all, l) }
        var out: [(any Item)?] = []
        if choice.coffee, let c = b.coffee {
            out.append(library.coffees.first { $0.id == c.id } ?? { var new = Coffee(name: c.name); new.id = c.id ?? new.id; new.roaster = c.roaster; return new }())
        }
        if choice.equipment { out += [own(b.brewer, library.brewers, s.brewer), own(b.grinder, library.grinders, s.grinder), own(b.water, library.waters, s.water)] }
        return out.compactMap { $0 }
    }

    /// The pictures that can go along: first one of each thing, then more of the coffee.
    public static func shown(with r: Recipe, in library: Parcel) -> [(of: Of, picture: Picture)] { shown([], things(of: r, in: library), in: library) }
    public static func shown(with b: Brew, in library: Parcel) -> [(of: Of, picture: Picture)] { shown(b.pictures, things(of: b, in: library), in: library) }
    private static func shown(_ own: [Picture], _ things: [any Item], in library: Parcel) -> [(of: Of, picture: Picture)] {
        let coffee = things.lazy.compactMap { $0 as? Coffee }.first?.pictures ?? []
        // A brew's copy of its equipment has no pictures. The thing itself may.
        func first(_ kind: ItemKind) -> Picture? { things.first { type(of: $0).kind == kind }.flatMap { t in library[kind].first { $0.id == t.id }?.shownPictures.first } }
        let all: [(Of, Picture?)] = [(.brew, own.first), (.coffee, coffee.first)] + own.dropFirst().map { (.brew, $0) } + [(.brewer, first(.brewer)), (.grinder, first(.grinder))] + coffee.dropFirst().map { (.coffee, $0) }
        return Array(all.compactMap { of, p in p.map { (of: of, picture: $0) } }.prefix(mostPictures))
    }

    /// The recipe or brew as the server gets it. The pictures follow it in the same order.
    var text: Data { get throws {
        var all: [String: JSONValue] = ["file": file]
        all["brew"] = brew; all["by"] = by.map { .string($0) }
        if !pictures.isEmpty { all["pictures"] = .array(pictures.map { .object(["of": .string($0.of.rawValue)]) }) }
        return try JSONValue.object(all).data()
    } }

    /// The same thing somebody sees who opens the link.
    public var asOpened: SharedRecipe? { try? SharedRecipe(id: "", revision: 1, by: by, file: file, brew: brew, pictures: pictures.map { .init(id: $0.id, of: $0.of, address: nil, data: $0.data) }) }
}
