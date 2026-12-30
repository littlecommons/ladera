import Brewing
import Foundation
import Model
import Storage

/// Reads a file, a zip or pasted text, says everything it found, and changes nothing until told to.
public struct ImportPlan: Sendable {
    public enum Status: Equatable, Sendable {
        case new, identical
        /// The library has another one with the same id.
        case conflict
        /// Something in it can't be used.
        case invalid
    }
    public enum Choice: String, CaseIterable, Sendable { case add, keepBoth, replace, skip }

    public struct Entry: Identifiable, Sendable {
        public var id: String
        public var kind: ItemKind
        public var title: String
        public var status: Status
        public var issues: [Issue]
        public var choice: Choice
        /// What would be different, for a conflict or a new version of a recipe the library has.
        public var differences: [Comparison.Row]
        public var pictures: [UUID]
        public var hasRecording: Bool
        /// Readable item, when valid.
        public var item: (any Item)?
        var json: JSONValue
        public var choices: [Choice] {
            switch status { case .new: [.add, .skip]; case .identical, .invalid: [.skip]; case .conflict: [.keepBoth, .replace, .skip] }
        }
    }

    public var entries: [Entry] = []
    /// About the file as a whole.
    public var issues: [Issue] = []
    public var pictures: [UUID: Data] = [:]

    public var canImport: Bool { entries.contains { $0.choice != .skip } }
    public var problems: [Issue] { issues.filter { $0.level == .problem } + entries.flatMap { $0.issues.filter { $0.level == .problem } } }

    /// Everything that stopped it, to give back to whoever wrote the file.
    public var report: String {
        "This file could not be imported completely. Please fix these problems and send the whole file again, in the same format:\n\n"
            + problems.map { "- \($0.place.isEmpty ? "file" : $0.place): \($0.text)" }.joined(separator: "\n") + "\n"
    }

    /// The changes to store, all of them or none.
    public func changes() throws -> [Change] {
        var renamed: [String: String] = [:]
        for e in entries where e.choice == .keepBoth { for id in Self.ownIDs(e.json, .group(Format.fields(of: e.kind))) { renamed[id] = UUID().uuidString } }
        var out: [Change] = []
        for e in entries where e.choice != .skip && (e.status == .new || e.status == .conflict) {
            var json = e.json.mapText { renamed[$0] ?? $0 }
            let recording = json["recording"]; json["recording"] = nil
            func put<T: Item>(_ type: T.Type) throws { out.append(try .save(JSON.decoder().decode(T.self, from: json.data()))) }
            try put(Parcel.type(of: e.kind))
            if let recording, let id = json["id"]?.text.flatMap(UUID.init(uuidString:)) { out.append(try .save(JSON.decoder().decode(Recording.self, from: recording.data()), for: id)) }
            for p in e.pictures { if let data = pictures[p] { out.append(.putPicture(renamed[p.uuidString].flatMap(UUID.init(uuidString:)) ?? p, data)) } }
        }
        return out
    }

    /// Ids of the item itself and everything only it has, never ids of other items it points to.
    private static func ownIDs(_ value: JSONValue, _ shape: Shape) -> [String] {
        switch (value, shape) {
        case (.array(let a), .list(let inner)): a.flatMap { ownIDs($0, inner) }
        case (.object(let o), .group(let fields)): fields.flatMap { f -> [String] in
            guard let v = o[f.key] else { return [] }
            if case .newID = f.fill, let s = v.text { return [s] }
            // The recipe and equipment inside a brew are copies of other items and keep their ids.
            if case .group(let inner) = f.shape, inner.contains(where: { $0.key == "created" }) { return [] }
            return ownIDs(v, f.shape)
        }
        default: []
        }
    }
}

public enum Importer {
    public static let sizeLimit = 300 * 1024 * 1024

    public static func plan(_ data: Data, into library: Parcel) -> ImportPlan {
        var plan = ImportPlan()
        guard data.count <= sizeLimit else { plan.issues = [Issue(.problem, "", "the file is too big")]; return plan }
        var files: [String: Data] = [:], text = data
        if Zip.isZip(data) {
            do { files = try Zip.read(data) } catch {
                plan.issues = [Issue(.problem, "", error as? ZipError == .tooBig ? "the zip holds too much" : "the zip is damaged")]; return plan
            }
            guard let main = files["export.json"] ?? files.filter({ $0.key.lowercased().hasSuffix(".json") }).min(by: { $0.key.count < $1.key.count })?.value else {
                plan.issues = [Issue(.problem, "", "the zip has no export.json in it")]; return plan
            }
            text = main
        }
        let found: JSONValue
        switch Repair.read(text) {
        case .failure(let issue): plan.issues = [issue]; return plan
        case .success(let read): found = read.value; plan.issues = read.notes
        }
        var reader = Reader(library: library, files: files, plan: plan)
        reader.read(found)
        return reader.plan
    }
}

/// Finds the JSON in what people really paste: fenced blocks, a sentence before it, curly quotes, trailing commas.
enum Repair {
    struct Failure: Error { var issue: Issue }
    enum Outcome { case success((value: JSONValue, notes: [Issue])), failure(Issue) }

    static func read(_ data: Data) -> Outcome {
        if let v = try? JSONValue(data: data) { return .success((v, [])) }
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return .failure(Issue(.problem, "", "this isn't text or a zip, so there is nothing to read")) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        if text.isEmpty { return .failure(Issue(.problem, "", "it is empty")) }
        guard let from = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return .failure(Issue(.problem, "", "there is no JSON in it")) }
        // Prose may use brackets too, and may quote a small piece before the whole file, so the first that looks
        // like a file wins, and otherwise the first that holds anything.
        var at: String.Index? = from, tries = 0, cut = false, spare: (JSONValue, [Issue])?
        while let start = at, tries < 40 {
            tries += 1
            var after = text.index(after: start)
            if let end = close(text, from: start) {
                let piece = String(text[start...end])
                var notes = start == text.startIndex && text.index(after: end) == text.endIndex ? [] : [Issue(.note, "", "text around the JSON was ignored")]
                var value = try? JSONValue(data: Data(piece.utf8))
                if value == nil { value = try? JSONValue(data: Data(tidy(piece).utf8)); notes.append(Issue(.note, "", "small mistakes in the JSON were fixed: quotes, commas or comments")) }
                if let value, looksRight(value) {
                    if isFile(value) { return .success((value, notes)) }
                    spare = spare ?? (value, notes)
                    after = text.index(after: end)
                }
            } else if !cut, spare == nil { cut = true }
            at = text[after...].firstIndex { $0 == "{" || $0 == "[" }
        }
        if let spare { return .success(spare) }
        if cut { return .failure(Issue(.problem, "", "the JSON stops before it is finished. it was probably cut off when it was copied")) }
        let why = reason(tidy(String(text[from...])), text[..<from].count { $0 == "\n" })
        return .failure(Issue(.problem, "", "the JSON has a mistake that can't be fixed safely" + (why.map { ": \($0)" } ?? "")))
    }

    private static func looksRight(_ v: JSONValue) -> Bool {
        switch v { case .object(let o): !o.isEmpty; case .array(let a): a.contains { if case .object = $0 { true } else { false } }; default: false }
    }

    private static func isFile(_ v: JSONValue) -> Bool {
        guard case .object(let o) = v else { return false }
        return o["format"] != nil || ItemKind.allCases.contains { o[$0.plural] != nil }
    }

    private static func reason(_ s: String, _ before: Int) -> String? {
        do { _ = try JSONValue(data: Data(s.utf8)); return nil } catch { return (error as? JSONMistake).map { "\($0.text), near line \($0.line + before)" } }
    }

    /// The bracket that closes the one at `start`, ignoring brackets inside text.
    private static func close(_ s: String, from start: String.Index) -> String.Index? {
        var depth = 0, inText = false, escaped = false, i = start
        while i < s.endIndex {
            let c = s[i]
            if inText { if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inText = false } }
            else if c == "\"" { inText = true } else if c == "{" || c == "[" { depth += 1 } else if c == "}" || c == "]" { depth -= 1; if depth == 0 { return i } }
            i = s.index(after: i)
        }
        return nil
    }

    static func tidy(_ s: String) -> String {
        var source = Array(s)
        // Curly quotes only stand for straight ones when no straight ones hold the text together.
        if !source.contains("\"") { source = source.map { "“”„".contains($0) ? "\"" : $0 } }
        else if source.contains("“") { source = curlyKeys(source) }
        var out: [Character] = [], inText = false, escaped = false, i = 0
        while i < source.count {
            let c = source[i]
            if inText {
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inText = false }
                if c == "\n" { out += ["\\", "n"] } else { out.append(c) }
            } else if c == "\"" { inText = true; out.append(c) }
            else if c == "/", i + 1 < source.count, source[i + 1] == "/" { while i < source.count, source[i] != "\n" { i += 1 }; continue }
            else if c == "/", i + 1 < source.count, source[i + 1] == "*" { i += 2; while i + 1 < source.count, !(source[i] == "*" && source[i + 1] == "/") { i += 1 }; i += 2; continue }
            else if c == "," {
                var j = i + 1
                while j < source.count, source[j].isWhitespace { j += 1 }
                if j < source.count, source[j] == "}" || source[j] == "]" { i += 1; continue }
                out.append(c)
            } else { out.append(c) }
            i += 1
        }
        return String(out)
    }

    /// Turns “ and ” into " where they stand outside straight quotes.
    private static func curlyKeys(_ s: [Character]) -> [Character] {
        var out = s, inText = false, escaped = false
        for i in s.indices {
            let c = s[i]
            if inText { if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inText = false } }
            else if c == "\"" { inText = true } else if "“”„".contains(c) { out[i] = "\"" }
        }
        return out
    }
}

private struct Reader {
    let library: Parcel
    let files: [String: Data]
    var plan: ImportPlan
    /// Ids an assistant made up, such as "recipe-1", each given one real id for the whole file.
    var given: [String: String] = [:]

    mutating func read(_ value: JSONValue) {
        let lists: [(ItemKind, JSONValue, String)]
        switch value {
        case .array(let items): lists = items.enumerated().compactMap { i, v in guess(v).map { ($0, v, "\($0.rawValue) \(i + 1)") } }
            if lists.isEmpty { return stop("the list doesn't hold anything this app knows") }
            plan.issues.append(Issue(.warning, "", "it doesn't say it is a “\(Format.name)” file. its items were recognized by their fields"))
        case .object(let top):
            if let format = top["format"], format.text != Format.name { return stop("it says its format is “\(format.text ?? "?")”, and this app reads “\(Format.name)”") }
            if let v = top["version"], top["format"] != nil {
                guard let n = v.number ?? v.text.flatMap(Double.init) else { return stop("its version isn't a number") }
                if n > Double(Format.version) { return stop("it was made for a newer version of this app (format \(Checker.tidy(n)), this one reads up to \(Format.version)). update the app and try again") }
            }
            var some: [(ItemKind, JSONValue, String)] = [], used: Set<String> = ["format", "version", "exported", "conventions", "picturesLeftOut", "analysis"]
            for kind in ItemKind.allCases {
                for key in top.keys.sorted() where [kind.plural, kind.rawValue].contains(key.lowercased()) {
                    used.insert(key)
                    let items = top[key]?.list ?? (top[key].map { [$0] } ?? [])
                    // A single recipe's own "coffee" is a field, not a list of coffees.
                    if top["format"] == nil, guess(value) != nil { continue }
                    some += items.enumerated().map { (kind, $1, "\(kind.rawValue) \($0 + 1)") }
                }
            }
            if some.isEmpty, top["format"] == nil, let kind = guess(value) { some = [(kind, value, kind.rawValue)] }
            else { for key in top.keys.sorted() where !used.contains(key) { plan.issues.append(Issue(.warning, key, "isn't part of the format and is left out")) } }
            if top["format"] == nil, !some.isEmpty { plan.issues.append(Issue(.warning, "", "it doesn't say it is a “\(Format.name)” file. its items were recognized by their fields")) }
            if let n = top["picturesLeftOut"]?.number, n > 0 { plan.issues.append(Issue(.note, "", "\(Checker.tidy(n)) \(n == 1 ? "picture was" : "pictures were") left out when it was made")) }
            lists = some
        default: return stop("it doesn't hold any items")
        }
        if lists.isEmpty { return stop("it doesn't hold any items") }
        if lists.count > 20_000 { return stop("it holds more items than this app can take at once") }

        // First every item is checked, then links are joined up, because an item may point to a later one.
        var checked: [(kind: ItemKind, json: JSONValue?, issues: [Issue], place: String, raw: JSONValue)] = []
        for (kind, raw, place) in lists {
            var checker = Checker()
            let shape = Shape.group(Format.fields(of: kind))
            var json = checker.check(raw, shape, at: place)
            // The analysis is made for reading. It is worked out again from the recording.
            checker.issues.removeAll { $0.place == "\(place), analysis" }
            var pictureIssues: [Issue] = []
            json = json.map { keepPictures(complete($0, shape), at: place, &pictureIssues) }
            checked.append((kind, json, checker.issues + pictureIssues, place, raw))
        }
        let all = checked.compactMap { c in c.json.map { (kind: c.kind, json: $0) } }
        for (i, c) in checked.enumerated() {
            var issues = c.issues
            var json = c.json ?? .object([:])
            let bad = c.json == nil || issues.contains { $0.level == .problem }
            var item: (any Item)?
            if !bad {
                json = join(json, kind: c.kind, all: all, at: c.place, &issues)
                do { item = try decode(json, c.kind) } catch { issues.append(Issue(.problem, c.place, "couldn't be read: \(Self.say(error))")) }
            }
            var entry = ImportPlan.Entry(id: "\(c.kind.rawValue)-\(i)", kind: c.kind, title: item?.title ?? c.raw["name"]?.text ?? c.place, status: .new, issues: issues, choice: .add, differences: [], pictures: [], hasRecording: json["recording"] != nil, item: item, json: json)
            if let item { judge(&entry, item, at: c.place) } else { entry.status = .invalid; entry.choice = .skip }
            if entry.status != .invalid, let twin = plan.entries.first(where: { $0.kind == entry.kind && $0.status != .invalid && $0.json["id"] == entry.json["id"] }) {
                entry.issues.append(Issue(.problem, c.place, "has the same id as “\(twin.title)” in this file")); entry.status = .invalid; entry.choice = .skip
            }
            plan.entries.append(entry)
        }
    }

    private mutating func stop(_ text: String) { plan.issues.append(Issue(.problem, "", text)) }

    private func guess(_ v: JSONValue) -> ItemKind? {
        guard case .object(let o) = v else { return nil }
        let keys = Set(o.keys.map { $0.lowercased() })
        if keys.contains("steps") || keys.contains("dose") && keys.contains("name") && !keys.contains("started") { return .recipe }
        if keys.contains("started") { return .brew }
        guard keys.contains("name") else { return nil }
        if !keys.isDisjoint(with: ["roaster", "variety", "bags", "producer", "process", "roasternotes", "roaster_notes"]) { return .coffee }
        if keys.contains("entries") { return .collection }
        if !keys.isDisjoint(with: ["hardness", "alkalinity", "calcium", "magnesium"]) { return .water }
        if keys.contains("burrs") { return .grinder }
        return nil
    }

    // MARK: Completing

    private mutating func realID(_ s: String) -> String {
        if let u = UUID(uuidString: s) { return u.uuidString }
        if let known = given[s] { return known }
        let new = UUID().uuidString; given[s] = new; return new
    }

    /// Gives real ids and fills what isn't a guess: ids, dates of creation, an empty setup.
    private mutating func complete(_ value: JSONValue, _ shape: Shape) -> JSONValue {
        switch (value, shape) {
        case (.string(let s), .id): return .string(realID(s))
        case (.array(let a), .list(let inner)): return .array(a.map { complete($0, inner) })
        case (.object(var o), .group(let fields)):
            for f in fields {
                if let v = o[f.key] { o[f.key] = complete(v, f.shape); continue }
                switch f.fill {
                case .newID: o[f.key] = .string(UUID().uuidString)
                case .now: o[f.key] = .string(JSON.string(.now))
                case .value(let v): o[f.key] = v
                case nil: break
                }
            }
            return .object(o)
        default: return value
        }
    }

    /// Moves pictures out of the item. One that isn't in the file and isn't in the library is dropped, out loud.
    private mutating func keepPictures(_ value: JSONValue, at place: String, _ issues: inout [Issue]) -> JSONValue {
        guard let list = value["pictures"]?.list else { return value }
        var value = value, kept: [JSONValue] = [], lost = 0, known = Set(library.pictureIDs.map(\.uuidString))
        known.formUnion(plan.pictures.keys.map(\.uuidString))
        for var p in list {
            let id = p["id"]?.text ?? UUID().uuidString
            var data: Data?
            if let file = p["file"]?.text { data = files[file] ?? files.first { $0.key.hasSuffix("/" + (file.split(separator: "/").last.map(String.init) ?? file)) }?.value }
            if data == nil, let text = p["data"]?.text { data = Data(base64Encoded: text.split(separator: ",").last.map(String.init) ?? text, options: .ignoreUnknownCharacters) }
            p["file"] = nil; p["data"] = nil
            if let data {
                if let good = data.starts(with: [0xFF, 0xD8, 0xFF]) && data.count < 6_000_000 && Pictures.isReady(data) ? data : Pictures.prepare(data), let u = UUID(uuidString: id) { plan.pictures[u] = good; kept.append(p) }
                else { issues.append(Issue(.warning, "\(place), pictures", "one picture couldn't be read and is left out")) }
            } else if known.contains(id) { kept.append(p) } else { lost += 1 }
        }
        if lost > 0 { issues.append(Issue(.warning, "\(place), pictures", "\(lost) \(lost == 1 ? "picture isn't" : "pictures aren't") in the file")) }
        value["pictures"] = kept.isEmpty ? nil : .array(kept)
        return value
    }

    // MARK: Links

    /// A link by name alone finds its item, in the file first and then in the library, when exactly one has that name.
    private func join(_ json: JSONValue, kind: ItemKind, all: [(kind: ItemKind, json: JSONValue)], at place: String, _ issues: inout [Issue]) -> JSONValue {
        func find(_ link: JSONValue?, _ target: ItemKind, _ label: String) -> JSONValue? {
            guard var link, let name = link["name"]?.text else { return link }
            func same(_ a: String?) -> Bool { a?.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            let known = all.filter { $0.kind == target }.compactMap { $0.json["id"]?.text } + library[target].map(\.id.uuidString)
            if let id = link["id"]?.text { if known.contains(id) { return link }; link["id"] = nil }
            let here = all.filter { $0.kind == target && same($0.json["name"]?.text) }.compactMap { $0.json["id"]?.text }
            let there = library[target].filter { same($0.title) && !$0.isArchived }.map(\.id.uuidString)
            if let id = here.count == 1 ? here[0] : here.isEmpty && there.count == 1 ? there[0] : nil { link["id"] = .string(id) }
            else { issues.append(Issue(.note, "\(place), \(label)", "“\(name)” isn't in your library, so only its name is kept")) }
            return link
        }
        var json = json
        func setup(_ s: JSONValue?) -> JSONValue? {
            guard var s else { return nil }
            for (key, target) in [("brewer", ItemKind.brewer), ("grinder", .grinder), ("water", .water)] { if s[key] != nil { s[key] = find(s[key], target, key) } }
            return s
        }
        switch kind {
        case .recipe:
            for (key, target) in [("coffee", ItemKind.coffee), ("parent", .recipe)] { if json[key] != nil { json[key] = find(json[key], target, key) } }
            json["setup"] = setup(json["setup"])
        case .collection:
            if let entries = json["entries"]?.list { json["entries"] = .array(entries.map { var e = $0; if e["coffee"] != nil { e["coffee"] = find(e["coffee"], .coffee, "coffee") }; return e }) }
        case .brew:
            if var c = json["coffee"], c["id"] == nil { let link = find(c, .coffee, "coffee"); c["id"] = link?["id"]; json["coffee"] = c }
        default: break
        }
        return json
    }

    private func decode(_ json: JSONValue, _ kind: ItemKind) throws -> any Item {
        func one<T: Item>(_ type: T.Type) throws -> any Item { try JSON.decoder().decode(T.self, from: json.data()) }
        if let r = json["recording"] { _ = try JSON.decoder().decode(Recording.self, from: r.data()) }
        return try one(Parcel.type(of: kind))
    }

    private static func say(_ error: any Error) -> String {
        guard let e = error as? DecodingError else { return "it has a mistake" }
        switch e {
        case .keyNotFound(let key, _): return "“\(key.stringValue)” is missing"
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): return c.codingPath.map(\.stringValue).joined(separator: ", ")
        @unknown default: return "it has a mistake"
        }
    }

    // MARK: Against the library

    private mutating func judge(_ entry: inout ImportPlan.Entry, _ item: any Item, at place: String) {
        entry.pictures = (entry.json["pictures"]?.list ?? []).compactMap { $0["id"]?.text.flatMap(UUID.init(uuidString:)) }
        if var r = item as? Recipe {
            for problem in r.problems() { entry.issues.append(Issue(.warning, place, problem)) }
            if r.water == nil, !r.method.weighsBeverage { entry.issues.append(Issue(.warning, "\(place), water", "is missing, so there is no ratio")) }
            if r.yield == nil, r.method.weighsBeverage { entry.issues.append(Issue(.warning, "\(place), yield", "is missing, so the shot has no end")) }
            // Only a person can say a recipe works.
            if r.validated, r.source.kind == .ai {
                r.validated = false; r.validationNote = nil; entry.json["validated"] = nil; entry.json["validationNote"] = nil
                entry.issues.append(Issue(.warning, "\(place), validated", "is turned off, because an assistant wrote this recipe and nobody has brewed it"))
            }
            if let parent = r.parent?.id.flatMap({ id in library.recipes.first { $0.id == id } }), parent.id != r.id {
                if r.version <= parent.version { r.version = parent.version + 1; entry.json["version"] = .number(Double(r.version)) }
                entry.differences = Comparison.changes(from: parent, to: r)
            }
            entry.item = r
        }
        guard let mine = library[entry.kind].first(where: { $0.id == item.id }) else {
            if entry.kind != .brew, library[entry.kind].contains(where: { $0.title.compare(item.title, options: .caseInsensitive) == .orderedSame }) { entry.issues.append(Issue(.note, place, "you already have one with this name. this one is added next to it")) }
            return
        }
        func bare(_ item: any Item) -> JSONValue? { var v = try? Parcel.json(item); v?["updated"] = nil; v?["created"] = nil; return v }
        if bare(mine) == bare(entry.item ?? item) { entry.status = .identical; entry.choice = .skip; return }
        entry.status = .conflict; entry.choice = .keepBoth
        // A starting recipe nobody has touched is the app's, not the person's. Theirs takes its place and keeps its name,
        // so there aren't two of it and their brews still lead to it. The other way round, theirs stays.
        if entry.kind == .recipe {
            let start = Seeds.recipes.first { $0.id == item.id }.flatMap { bare($0) }
            if start != nil, bare(mine) == start {
                entry.choice = .replace
                entry.issues.append(Issue(.warning, "", "takes the place of the starting recipe “\(mine.title)”, which you haven't changed"))
            } else if start != nil, bare(entry.item ?? item) == start {
                entry.choice = .skip
                entry.issues.append(Issue(.warning, "", "is one of the app's starting recipes. you have your own version of it, and it stays as it is"))
            }
        }
        if let a = mine as? Recipe, let b = entry.item as? Recipe { entry.differences = Comparison.changes(from: a, to: b) }
        if entry.differences.isEmpty { entry.differences = Self.differences(bare(mine), bare(entry.item ?? item)) }
    }

    private static func differences(_ a: JSONValue?, _ b: JSONValue?) -> [Comparison.Row] {
        guard case .object(let a)? = a, case .object(let b)? = b else { return [] }
        func say(_ v: JSONValue?) -> String? {
            switch v { case nil, .null?: nil; case .bool(let b)?: b ? "yes" : "no"; case .number(let n)?: Checker.tidy(n); case .string(let s)?: s; case .array(let l)?: "\(l.count)"; case .object(let o)?: o["name"]?.text ?? "as it is" }
        }
        return Set(a.keys).union(b.keys).sorted().filter { a[$0] != b[$0] }.map { key in
            var values = [say(a[key]), say(b[key])]
            if values[0] == values[1] { values[1] = values[1] == "as it is" ? "changed" : (values[1] ?? "") + ", changed" }
            return Comparison.Row(name: key, values: values)
        }
    }
}
