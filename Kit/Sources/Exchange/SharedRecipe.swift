import Foundation
import Model

/// A link to a shared recipe.
public enum RecipeLink {
    /// Letters and numbers that can't be mixed up, always ten.
    public static func isID(_ s: String) -> Bool { s.wholeMatch(of: /[2-9A-HJ-NP-Za-km-z]{10}/) != nil }
    public static let origin = URL(string: "https://littlecommons.org")!

    public static func url(_ id: String, at origin: URL = origin) -> URL { origin.appending(path: "r/\(id)") }

    /// The recipe a web address leads to, when it is one of ours.
    public static func id(_ url: URL, also other: URL? = nil) -> String? {
        let isOurs = url.scheme == "https" && ["littlecommons.org", "www.littlecommons.org"].contains(url.host()?.lowercased())
        guard isOurs || other.map({ $0.scheme == url.scheme && $0.host() == url.host() && $0.port == url.port }) == true, url.user() == nil else { return nil }
        let parts = url.path().split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3 || parts.count == 4 && parts[3].isEmpty, parts[0].isEmpty, parts[1] == "r", isID(String(parts[2])) else { return nil }
        return String(parts[2])
    }
    /// The first link in something somebody copied, such as a whole message. Not in a file, where a link is only a field.
    public static func id(in text: String, also other: URL? = nil) -> String? {
        guard text.count < 5000, !text.contains("{") else { return nil }
        for word in text.split(whereSeparator: { $0.isWhitespace || "<>()[]\"“”,".contains($0) }) {
            var w = String(word)
            while let last = w.last, ".!?;:'".contains(last) { w.removeLast() }
            for start in w.contains("://") ? [""] : ["https://"] { if let u = URL(string: start + w), let id = id(u, also: other) { return id } }
        }
        return nil
    }
    /// The same mail the page writes.
    public static func report(_ id: String, isBrew: Bool = false, at origin: URL = origin) -> URL {
        var c = URLComponents(); c.scheme = "mailto"; c.path = "hello@littlecommons.org"
        c.queryItems = [.init(name: "subject", value: tr("report a shared \(isBrew ? tr("brew") : tr("recipe")): \(id)")), .init(name: "body", value: tr("\(url(id, at: origin).absoluteString)\n\nwhat is wrong with it?\n"))]
        return c.url!
    }
}

/// A link this phone made, with the secret key that can change and delete it. It stays in the app's own storage and goes along
/// only in a complete copy, never in something somebody shares.
public struct MyLink: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var key: String
    /// The recipe on this phone.
    public var recipe: UUID?
    /// The brew on this phone, when the link shows one.
    public var brew: UUID?
    public var name: String
    public var by: String?
    public var choice: SmallCopy.Choice
    public var revision: Int
    public var made: Date
    public var changed: Date?
    public init(id: String, key: String, recipe: UUID?, name: String, by: String?, choice: SmallCopy.Choice, revision: Int, made: Date = .now) {
        self.id = id; self.key = key; self.recipe = recipe; self.name = name; self.by = by; self.choice = choice; self.revision = revision; self.made = made
    }
    /// The start of the name it has in storage.
    public static let place = "link "
    public var fact: String { Self.place + id }
    public static func newKey() -> String { Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).webText }
    /// A key is always 32 bytes.
    var isWhole: Bool { RecipeLink.isID(id) && key.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil && name.count <= 500 && revision > 0 }
    static let field = "sharedLinks"
    static func json(_ all: [MyLink]) throws -> JSONValue { try JSONValue(data: JSON.encoder().encode(all)) }
    /// Reads the ones that are whole, each once.
    static func read(_ v: JSONValue?) -> [MyLink] {
        var seen: Set<String> = []
        return (v?.list ?? []).prefix(5000).compactMap { one in (try? one.data()).flatMap { try? JSON.decoder().decode(MyLink.self, from: $0) } }.filter { $0.isWhole && seen.insert($0.id).inserted }
    }
}

extension Data {
    /// Base64 as it is written in addresses.
    var webText: String { base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

/// A recipe or a brew somebody shared, as it came from the server. Whatever the server says is treated like any file from
/// outside: only the fields on the list are taken, and the app's own checks decide whether it can be used.
public struct SharedRecipe: Sendable, Identifiable {
    public struct Shot: Sendable, Identifiable {
        public var id = UUID()
        public var of: SmallCopy.Of
        /// Where it is. Only ever a place under the recipe's own link.
        public var address: URL?
        public var data: Data?
    }
    /// The coffee and the equipment that came along, and what becomes of each.
    public enum Part: String, CaseIterable, Sendable { case coffee, brewer, grinder, water
        var kind: ItemKind { switch self { case .coffee: .coffee; case .brewer: .brewer; case .grinder: .grinder; case .water: .water } }
    }
    public enum Take: Hashable, Sendable {
        /// The person's own one, by its id.
        case mine(UUID)
        case add
        /// Only its name stays in the recipe.
        case name
    }
    /// What somebody can keep: the recipe as it was shared, or the brew as a new recipe with what really happened.
    public enum Way: Hashable, Sendable { case recipe, brew }

    public let id: String
    public let revision: Int
    public let by: String?
    public var pictures: [Shot]
    /// The one that was shared, or the one a shared brew followed. Nil for a brew without one.
    public let recipe: Recipe?
    /// How it went, when a brew was shared.
    public let went: HowItWent?
    /// The brew as a recipe, when enough of it was measured.
    public let again: Recipe?
    public let things: Parcel
    let file: JSONValue

    init(id: String, revision: Int, by: String?, file: JSONValue, brew: JSONValue? = nil, pictures: [Shot]) throws {
        var wrong: [String] = []
        let list = brew == nil ? Online.file : Online.fileOfBrew
        guard let clean = list.pick(file, "", &wrong), wrong.isEmpty, (clean["version"]?.number ?? 0) <= Double(Format.version) else {
            throw (file["version"]?.number ?? 0) > Double(Format.version) ? LinkProblem.newer : .damaged
        }
        let plan = Importer.plan(try clean.data(), into: Parcel()), recipe = plan.entries.lazy.compactMap { $0.item as? Recipe }.first
        // A brew may come without anything else, and then the file has nothing in it.
        let isEmpty = brew != nil && !["recipes", "coffees", "brewers", "grinders", "waters"].contains { clean[$0] != nil }
        guard isEmpty || plan.problems.isEmpty, (recipe != nil) == (clean["recipes"] != nil), recipe != nil || brew != nil else { throw LinkProblem.damaged }
        var things = Parcel()
        for e in plan.entries where e.kind != .recipe { if let i = e.item { things.add(i) } }
        if let brew {
            guard let b = Online.brew.pick(brew, "", &wrong), wrong.isEmpty, let w = try? JSON.decoder().decode(HowItWent.self, from: b.data()) else { throw LinkProblem.damaged }
            went = w
        } else { went = nil }
        self.id = id; self.revision = revision; self.by = by; self.file = clean; self.pictures = pictures; self.recipe = recipe; self.things = things
        let coffee = things.coffees.first.map { Link(id: $0.id, name: $0.name) }
        again = went.flatMap { w in
            guard w.canBecomeRecipe(following: recipe) else { return nil }
            let r = w.recipe(named: Self.name(recipe?.name ?? coffee?.name, by), following: recipe, coffee: coffee)
            // Whatever can't be followed isn't offered.
            return r.problems().isEmpty ? r : nil
        }
    }
    private static func name(_ of: String?, _ by: String?) -> String { tr("\(of ?? tr("a brew")), as \(by.map { tr("\($0) brewed it") } ?? tr("it was brewed"))") }

    /// Reads the answer of the server.
    public init(answer: Data, id: String, at origin: URL = RecipeLink.origin) throws {
        guard answer.count <= Self.mostAnswer, let v = try? JSONValue(data: answer), v["id"]?.text == id, let n = v["revision"]?.number, n >= 1, n < 1_000_000, n == n.rounded(), let file = v["file"] else { throw LinkProblem.damaged }
        var wrong: [String] = []
        let by = v["by"].flatMap { Online.by.pick($0, "", &wrong) }?.text
        let shots = (v["pictures"]?.list ?? []).prefix(SmallCopy.mostPictures).compactMap { p -> Shot? in
            guard let of = p["of"]?.text.flatMap(SmallCopy.Of.init), let link = p["link"]?.text.flatMap({ URL(string: $0) }), Self.isOwn(link, id, origin) else { return nil }
            return Shot(of: of, address: link)
        }
        try self.init(id: id, revision: Int(n), by: by, file: file, brew: v["brew"].flatMap { $0 == .null ? nil : $0 }, pictures: shots)
    }
    static let mostAnswer = 160_000
    /// A picture is only fetched from the server the recipe came from, and only from under its own link.
    private static func isOwn(_ u: URL, _ id: String, _ origin: URL) -> Bool {
        u.scheme == origin.scheme && u.host() == origin.host() && u.port == origin.port && u.user() == nil && u.query() == nil && u.path().wholeMatch(of: /\/r\/([^\/]+)\/[0-9a-zA-Z-]{1,60}\.(jpg|png)/)?.1 == Substring(id)
    }

    // MARK: What it is

    /// What it is called: a brew by its coffee, a recipe by its name.
    public var title: String { (went == nil ? recipe?.name : things.coffees.first?.name ?? recipe?.name) ?? tr("a brew") }
    public var ways: [Way] { [recipe == nil ? nil : .recipe, again == nil ? nil : .brew].compactMap { $0 } }
    public func made(_ way: Way) -> Recipe? { way == .recipe ? recipe : again }

    /// What the recipe calls it.
    public func name(_ p: Part, _ way: Way = .recipe) -> String? { link(p, way)?.name }
    private func link(_ p: Part, _ way: Way) -> Link? { way == .recipe ? Self.link(p, recipe?.coffee, recipe?.setup) : Self.link(p, things.coffees.first.map { Link(id: $0.id, name: $0.name) } ?? recipe?.coffee, went?.setup) }
    private static func link(_ p: Part, _ coffee: Link?, _ s: Setup?) -> Link? { switch p { case .coffee: coffee; case .brewer: s?.brewer; case .grinder: s?.grinder; case .water: s?.water } }
    /// The thing itself, when it came along. A brew may have been made on another grinder than its recipe names.
    public func thing(_ p: Part, _ way: Way = .recipe) -> (any Item)? {
        guard let l = link(p, way) else { return nil }
        return things[p.kind].first { $0.id == l.id || l.id == nil && $0.title == l.name }
    }

    // MARK: Keeping it

    /// The person's own one that is the same thing, when there is exactly one.
    public func own(_ p: Part, in library: Parcel, _ way: Way = .recipe) -> (any Item)? {
        func same(_ a: String?, _ b: String?) -> Bool { guard let a, let b, !a.isEmpty else { return false }; return a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        /// Nobody said otherwise.
        func may(_ a: String?, _ b: String?) -> Bool { a == nil || b == nil || same(a, b) }
        func only(_ all: [any Item]) -> (any Item)? { let some = all.filter { !$0.isArchived }; return some.count == 1 ? some[0] : nil }
        let name = name(p, way), theirs = thing(p, way)
        switch p {
        case .coffee: return only(library.coffees.filter { same($0.name, name) && may($0.roaster, (theirs as? Coffee)?.roaster) })
        case .brewer:
            let b = theirs as? Brewer
            return only(library.brewers.filter { m in (b == nil || m.use == b!.use) && [m.name, m.model].contains { x in same(x, name) || same(x, b?.model) } })
        case .grinder:
            // A setting only means something for one grinder with one set of burrs.
            let g = theirs as? Grinder, burrs = g?.burrs ?? made(way)?.setup.burrs
            let some = library.grinders.filter { m in [m.name, m.model].contains { x in same(x, name) || same(x, g?.model) } && may(m.burrs, burrs) }
            return only(some.filter { burrs != nil && same($0.burrs, burrs) }) ?? only(some)
        case .water: return only(library.waters.filter { same($0.name, name) })
        }
    }

    /// What is suggested: the person's own things, and otherwise only the name. Nothing new comes in without being asked for.
    /// - Parameter old: the one kept from the same link before. What was chosen for it is suggested again.
    public func suggested(in library: Parcel, _ way: Way = .recipe, after old: Recipe? = nil) -> [Part: Take] {
        let s = old?.setup, chosen: [Part: UUID] = [.coffee: old?.coffee?.id, .brewer: s?.brewer?.id, .grinder: s?.grinder?.id, .water: s?.water?.id].compactMapValues { $0 }
        return Dictionary(uniqueKeysWithValues: Part.allCases.compactMap { p in
            if name(p, way) != nil, let id = chosen[p], library[p.kind].contains(where: { $0.id == id && !$0.isArchived }) { return (p, .mine(id)) }
            if let mine = own(p, in: library, way) { return (p, .mine(mine.id)) }
            return thing(p, way) == nil ? nil : (p, .name)
        })
    }

    /// The grind as it is written down when it's kept.
    public func grind(onAnother: Bool, _ way: Way = .recipe) -> String? {
        guard let s = made(way)?.setup, let g = s.grind else { return nil }
        guard onAnother, g.contains(where: \.isNumber), let name = s.grinder?.name, !g.contains(name) else { return g }
        return tr("\(g) on the \(name)")
    }

    /// The recipe this brew followed, when the person has the very same one. A copy of the brew is then a variation of it.
    public func original(in library: Parcel) -> Recipe? {
        guard went != nil, let recipe else { return nil }
        func isSame(_ mine: Recipe) -> Bool {
            guard !mine.isArchived, !mine.isCopy(of: id), mine.method == recipe.method, mine.steps.count == recipe.steps.count, mine.sharedFrom?.id == id || mine.name == recipe.name else { return false }
            // Notes may have been left out, and equipment is named differently by everyone.
            return mine.changes(to: recipe).allSatisfy { c in Setup.changeNames.contains(c.name) || c.name.hasSuffix(tr("note")) || c.name.hasSuffix(tr("on the machine")) }
        }
        return library.newestRecipes.first(where: isSame)
    }

    /// The brew as the recipe it would be kept as. Following a recipe the person has, its steps are the person's own,
    /// and only what was different has to be said.
    public func copy(in library: Parcel) -> Recipe? { copy(following: original(in: library)) }
    private func copy(following original: Recipe?) -> Recipe? {
        guard let went, let again, let original else { return again }
        let r = went.recipe(named: again.name, following: original, coffee: again.coffee)
        return r.problems().isEmpty ? r : again
    }

    /// What keeping it would bring, through the same checks as any other file. Nothing that is there gets replaced.
    /// - Parameters:
    ///   - edited: the copy of a brew, when somebody changed it before keeping it.
    ///   - old: the one kept from the same link before. The new one becomes its next version.
    public func plan(_ takes: [Part: Take], _ way: Way = .recipe, edited: Recipe? = nil, into library: Parcel, after old: Recipe? = nil, at origin: URL = RecipeLink.origin) -> ImportPlan {
        let original = way == .brew && old == nil ? original(in: library) : nil
        var r = file["recipes"]?.list?.first ?? .object([:]), out = file
        if way == .brew, var new = edited ?? copy(following: original) {
            if original == nil { for i in new.steps.indices { new.steps[i].id = UUID() } }
            new.setup.accessories = new.setup.accessories.map { var a = $0; if edited == nil { a.id = nil }; return a }
            r = (try? Parcel.json(new)) ?? r
        }
        // What somebody chose while changing it is already theirs.
        let chosen = Set(Part.allCases.filter { p in edited.map { Self.link(p, $0.coffee, $0.setup) != link(p, way) } ?? false })
        var setup = r["setup"] ?? .object([:])
        for p in Part.allCases {
            if chosen.contains(p) { out[p.kind.plural] = nil; continue }
            let take = takes[p] ?? .name
            var l = p == .coffee ? r["coffee"] : setup[p.rawValue]
            switch take {
            case .mine(let id): if let mine = library[p.kind].first(where: { $0.id == id }) { l = .object(["id": .string(id.uuidString), "name": .string(mine.title)]) }
            case .name: l?["id"] = nil
            case .add: break
            }
            if p == .coffee { r["coffee"] = l } else { setup[p.rawValue] = l }
            if take != .add || thing(p, way) == nil { out[p.kind.plural] = nil }
            else if var one = out[p.kind.plural]?.list?.first, p != .water {
                let shown = pictures.filter { $0.of.rawValue == p.rawValue }.compactMap(\.data)
                if !shown.isEmpty { one["pictures"] = .array(shown.map { .object(["id": .string(UUID().uuidString), "data": .string($0.base64EncodedString())]) }) }
                out[p.kind.plural] = .array([one])
            }
        }
        // What was their machine's own stays written for their machine.
        let brewer = name(.brewer, way)
        if case .mine(let id)? = takes[.brewer], let mine = own(.brewer, in: library, way) as? Brewer, mine.id == id, r["madeFor"]?["name"]?.text == brewer, brewer != nil { r["madeFor"] = .object(["id": .string(id.uuidString), "name": .string(mine.name)]) }
        // A setting means nothing on another grinder, so it says whose it is.
        if case .mine(let id)? = takes[.grinder], !chosen.contains(.grinder), id != own(.grinder, in: library, way)?.id, edited == nil || edited?.setup.grind == made(way)?.setup.grind {
            setup["grind"] = grind(onAnother: true, way).map { .string($0) }; setup["burrs"] = nil; setup["speed"] = nil
        }
        r["setup"] = setup
        // Kept twice, it is two recipes.
        r["id"] = .string(UUID().uuidString)
        r["sharedFrom"] = .object(["id": .string(id), "revision": .number(Double(revision))])
        if way == .brew { r["source"] = (try? JSONValue(data: JSON.encoder().encode(fork(at: origin)))) }
        // "personal" means the person who has it. Here it is somebody else's.
        else if recipe?.source.kind == .personal || r["source"] == nil {
            var source: JSONValue = .object(["kind": .string(Source.Kind.community.rawValue)])
            source["credit"] = (recipe?.source.credit ?? by).map { .string($0) }
            source["link"] = r["source"]?["link"]; r["source"] = source
        }
        if let old {
            r["parent"] = .object(["id": .string(old.id.uuidString), "name": .string(tr("\(old.name), version \(old.version)"))])
            r["version"] = .number(Double(old.version + 1)); r["changes"] = .string(tr("the newer one behind the link"))
        }
        if let original, let v = variation(r, of: original, at: origin), let json = try? Parcel.json(v) { out["recipes"] = nil; out["variations"] = .array([json]) } else { out["recipes"] = .array([r]) }
        return Importer.plan((try? out.data()) ?? Data(), into: library)
    }

    /// Where a copy of a brew comes from: the recipe that was followed, who brewed it, and the link.
    private func fork(at origin: URL) -> Source {
        Source(.adaptation, credit: recipe.map { r in "“\(r.name)”" + (by.map { tr(", as \($0) brewed it") } ?? tr(", as somebody brewed it")) } ?? by.map { tr("a brew by \($0)") } ?? tr("a brew somebody shared"), link: RecipeLink.url(id, at: origin).absoluteString)
    }
    /// Nil when it can't be said as changes to that recipe.
    private func variation(_ json: JSONValue, of original: Recipe, at origin: URL) -> Variation? {
        guard var new = try? JSON.decoder().decode(Recipe.self, from: json.data()) else { return nil }
        /// The same name without an id is still the same thing.
        func same(_ l: inout Link?, _ own: Link?) { if l?.id == nil, let own, l?.name == own.name { l = own } }
        same(&new.coffee, original.coffee); same(&new.setup.brewer, original.setup.brewer); same(&new.setup.grinder, original.setup.grinder); same(&new.setup.water, original.setup.water)
        var v = Variation(of: original)
        v.take(new, over: original)
        v.name = tr("as \(by.map { tr("\($0) brewed it") } ?? tr("it was brewed"))"); v.source = fork(at: origin)
        let whole = original.with(v)
        return !v.isPlain && whole.changes(to: new).isEmpty && whole.problems().isEmpty ? v : nil
    }
}

public extension Recipe {
    /// Whether it was made from the brew behind this link, and isn't the recipe of it.
    func isCopy(of link: String) -> Bool { sharedFrom?.id == link && source.kind == .adaptation && source.link?.hasSuffix("/r/\(link)") == true }
}
public extension Parcel {
    /// The newest recipe kept from a link.
    func kept(from link: String) -> Recipe? { newest { $0.sharedFrom?.id == link && !$0.isCopy(of: link) } }
    /// The newest copy of the brew behind a link, as a recipe of its own or as a variation.
    func copied(from link: String) -> (recipe: Recipe?, variation: Variation?)? {
        if let r = newest({ $0.isCopy(of: link) }) { return (r, nil) }
        return variations.first { !$0.isArchived && $0.source?.kind == .adaptation && $0.source?.link?.hasSuffix("/r/\(link)") == true }.map { (nil, $0) }
    }
    private func newest(_ fits: (Recipe) -> Bool) -> Recipe? { recipes.filter { fits($0) && !$0.isArchived }.max { ($0.sharedFrom?.revision ?? 0, $0.version) < ($1.sharedFrom?.revision ?? 0, $1.version) } }
}
