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
    public static func report(_ id: String, at origin: URL = origin) -> URL {
        var c = URLComponents(); c.scheme = "mailto"; c.path = "hello@littlecommons.org"
        c.queryItems = [.init(name: "subject", value: "report a shared recipe: \(id)"), .init(name: "body", value: "\(url(id, at: origin).absoluteString)\n\nwhat is wrong with it?\n")]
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

/// A recipe somebody shared, as it came from the server. Whatever the server says is treated like any file from outside:
/// only the fields on the list are taken, and the app's own checks decide whether it can be used.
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

    public let id: String
    public let revision: Int
    public let by: String?
    public var pictures: [Shot]
    public let recipe: Recipe
    public let things: Parcel
    let file: JSONValue

    init(id: String, revision: Int, by: String?, file: JSONValue, pictures: [Shot]) throws {
        var wrong: [String] = []
        guard let clean = Online.file.pick(file, "", &wrong), wrong.isEmpty, (clean["version"]?.number ?? 0) <= Double(Format.version) else {
            throw (file["version"]?.number ?? 0) > Double(Format.version) ? LinkProblem.newer : .damaged
        }
        let plan = Importer.plan(try clean.data(), into: Parcel())
        guard plan.problems.isEmpty, let recipe = plan.entries.compactMap({ $0.item as? Recipe }).first else { throw LinkProblem.damaged }
        var things = Parcel()
        for e in plan.entries where e.kind != .recipe { if let i = e.item { things.add(i) } }
        self.id = id; self.revision = revision; self.by = by; self.file = clean; self.pictures = pictures; self.recipe = recipe; self.things = things
    }

    /// Reads the answer of the server.
    public init(answer: Data, id: String, at origin: URL = RecipeLink.origin) throws {
        guard answer.count <= Self.mostAnswer, let v = try? JSONValue(data: answer), v["id"]?.text == id, let n = v["revision"]?.number, n >= 1, n < 1_000_000, n == n.rounded(), let file = v["file"] else { throw LinkProblem.damaged }
        var wrong: [String] = []
        let by = v["by"].flatMap { Online.by.pick($0, "", &wrong) }?.text
        let shots = (v["pictures"]?.list ?? []).prefix(SmallCopy.mostPictures).compactMap { p -> Shot? in
            guard let of = p["of"]?.text.flatMap(SmallCopy.Of.init), let link = p["link"]?.text.flatMap({ URL(string: $0) }), Self.isOwn(link, id, origin) else { return nil }
            return Shot(of: of, address: link)
        }
        try self.init(id: id, revision: Int(n), by: by, file: file, pictures: shots)
    }
    static let mostAnswer = 120_000
    /// A picture is only fetched from the server the recipe came from, and only from under its own link.
    private static func isOwn(_ u: URL, _ id: String, _ origin: URL) -> Bool {
        u.scheme == origin.scheme && u.host() == origin.host() && u.port == origin.port && u.user() == nil && u.query() == nil && u.path().wholeMatch(of: /\/r\/([^\/]+)\/[0-9a-zA-Z-]{1,60}\.(jpg|png)/)?.1 == Substring(id)
    }

    // MARK: Keeping it

    /// What the recipe calls it.
    public func name(_ p: Part) -> String? { switch p { case .coffee: recipe.coffee?.name; case .brewer: recipe.setup.brewer?.name; case .grinder: recipe.setup.grinder?.name; case .water: recipe.setup.water?.name } }
    public func thing(_ p: Part) -> (any Item)? { things[p.kind].first }

    /// The person's own one that is the same thing, when there is exactly one.
    public func own(_ p: Part, in library: Parcel) -> (any Item)? {
        func same(_ a: String?, _ b: String?) -> Bool { guard let a, let b, !a.isEmpty else { return false }; return a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        /// Nobody said otherwise.
        func may(_ a: String?, _ b: String?) -> Bool { a == nil || b == nil || same(a, b) }
        func only(_ all: [any Item]) -> (any Item)? { let some = all.filter { !$0.isArchived }; return some.count == 1 ? some[0] : nil }
        let name = name(p), theirs = thing(p)
        switch p {
        case .coffee: return only(library.coffees.filter { same($0.name, name) && may($0.roaster, (theirs as? Coffee)?.roaster) })
        case .brewer:
            let b = theirs as? Brewer
            return only(library.brewers.filter { m in (b == nil || m.use == b!.use) && [m.name, m.model].contains { x in same(x, name) || same(x, b?.model) } })
        case .grinder:
            // A setting only means something for one grinder with one set of burrs.
            let g = theirs as? Grinder, burrs = g?.burrs ?? recipe.setup.burrs
            let some = library.grinders.filter { m in [m.name, m.model].contains { x in same(x, name) || same(x, g?.model) } && may(m.burrs, burrs) }
            return only(some.filter { burrs != nil && same($0.burrs, burrs) }) ?? only(some)
        case .water: return only(library.waters.filter { same($0.name, name) })
        }
    }

    /// What is suggested: the person's own things, and otherwise only the name. Nothing new comes in without being asked for.
    /// - Parameter old: the one kept from the same link before. What was chosen for it is suggested again.
    public func suggested(in library: Parcel, after old: Recipe? = nil) -> [Part: Take] {
        let s = old?.setup, chosen: [Part: UUID] = [.coffee: old?.coffee?.id, .brewer: s?.brewer?.id, .grinder: s?.grinder?.id, .water: s?.water?.id].compactMapValues { $0 }
        return Dictionary(uniqueKeysWithValues: Part.allCases.compactMap { p in
            if name(p) != nil, let id = chosen[p], library[p.kind].contains(where: { $0.id == id && !$0.isArchived }) { return (p, .mine(id)) }
            if let mine = own(p, in: library) { return (p, .mine(mine.id)) }
            return thing(p) == nil ? nil : (p, .name)
        })
    }

    /// The grind as it is written down when it's kept.
    public func grind(onAnother: Bool) -> String? {
        guard let g = recipe.setup.grind else { return nil }
        guard onAnother, g.contains(where: \.isNumber), let name = recipe.setup.grinder?.name, !g.contains(name) else { return g }
        return "\(g) on the \(name)"
    }

    /// What keeping it would bring, through the same checks as any other file. Nothing that is there gets replaced.
    /// - Parameter old: the one kept from the same link before. The new one becomes its next version.
    public func plan(_ takes: [Part: Take], into library: Parcel, after old: Recipe? = nil) -> ImportPlan {
        var r = file["recipes"]?.list?.first ?? .object([:]), out = file, setup = r["setup"] ?? .object([:])
        for p in Part.allCases {
            let take = takes[p] ?? .name
            var l = p == .coffee ? r["coffee"] : setup[p.rawValue]
            switch take {
            case .mine(let id): if let mine = library[p.kind].first(where: { $0.id == id }) { l = .object(["id": .string(id.uuidString), "name": .string(mine.title)]) }
            case .name: l?["id"] = nil
            case .add: break
            }
            if p == .coffee { r["coffee"] = l } else { setup[p.rawValue] = l }
            if take != .add { out[p.kind.plural] = nil }
            else if var one = out[p.kind.plural]?.list?.first, p != .water {
                let shown = pictures.filter { $0.of.rawValue == p.rawValue }.compactMap(\.data)
                if !shown.isEmpty { one["pictures"] = .array(shown.map { .object(["id": .string(UUID().uuidString), "data": .string($0.base64EncodedString())]) }) }
                out[p.kind.plural] = .array([one])
            }
        }
        // What was their machine's own stays written for their machine.
        if case .mine(let id)? = takes[.brewer], let mine = own(.brewer, in: library) as? Brewer, mine.id == id, r["madeFor"]?["name"]?.text == recipe.setup.brewer?.name { r["madeFor"] = .object(["id": .string(id.uuidString), "name": .string(mine.name)]) }
        // A setting means nothing on another grinder, so it says whose it is.
        if case .mine(let id)? = takes[.grinder], id != own(.grinder, in: library)?.id {
            setup["grind"] = grind(onAnother: true).map { .string($0) }; setup["burrs"] = nil; setup["speed"] = nil
        }
        r["setup"] = setup
        // Kept twice, it is two recipes.
        r["id"] = .string(UUID().uuidString)
        r["sharedFrom"] = .object(["id": .string(id), "revision": .number(Double(revision))])
        // "personal" means the person who has it. Here it is somebody else's.
        if recipe.source.kind == .personal || r["source"] == nil {
            var source: JSONValue = .object(["kind": .string(Source.Kind.community.rawValue)])
            source["credit"] = (recipe.source.credit ?? by).map { .string($0) }
            source["link"] = r["source"]?["link"]; r["source"] = source
        }
        if let old {
            r["parent"] = .object(["id": .string(old.id.uuidString), "name": .string("\(old.name), version \(old.version)")])
            r["version"] = .number(Double(old.version + 1)); r["changes"] = .string("the newer one behind the link")
        }
        out["recipes"] = .array([r])
        return Importer.plan((try? out.data()) ?? Data(), into: library)
    }
}
