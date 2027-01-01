import Brewing
import Foundation
import Model
import Storage

/// Reads a file, a zip or pasted text, says everything it found, and changes nothing until told to.
public struct ImportPlan: Sendable {
    public enum Status: Equatable, Sendable {
        case new, identical
        /// The library has it, without the graph or the pictures that are here.
        case grows
        /// The library has another one with the same id.
        case conflict
        /// A variation whose recipe has to be pointed out first.
        case needsRecipe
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
        /// Recipes a variation could belong to, when the file doesn't make that clear.
        public var candidates: [Link] = []
        public var choices: [Choice] {
            switch status { case .new, .grows: [.add, .skip]; case .identical, .invalid, .needsRecipe: [.skip]; case .conflict: [.keepBoth, .replace, .skip] }
        }
    }

    public var entries: [Entry] = []
    /// About the file as a whole.
    public var issues: [Issue] = []
    public var pictures: [UUID: Data] = [:]
    /// Readings that came in files of their own, by brew.
    var recordings: [UUID: Data] = [:]
    /// Pictures that are still in the file, and where. Only for another app's folder and for large files. There can be hundreds, so each is opened when it is
    /// saved and not before.
    var photos: [UUID: String] = [:]
    var album: Zip.Archive?
    /// Whether the other app has graphs or pictures and this file has none of them.
    public var isPartial = false
    /// The other app this comes from.
    public var origin: String?
    /// How many of its coffees were bought more than once and could be one coffee with several bags.
    public var twins = 0

    /// Links the person made that this phone doesn't have, with their keys. Only a complete copy holds any.
    public var links: [MyLink] = []
    public var takesLinks = true

    public var canImport: Bool { entries.contains { $0.choice != .skip } || takesLinks && !links.isEmpty }
    public var problems: [Issue] { issues.filter { $0.level == .problem } + entries.flatMap { $0.issues.filter { $0.level == .problem } } }

    /// Everything that stopped it, to give back to whoever wrote the file.
    public var report: String {
        tr("This file could not be imported completely. Please fix these problems and send the whole file again, in the same format:\n\n")
            + problems.map { "- \($0.place.isEmpty ? "file" : $0.place): \($0.text)" }.joined(separator: "\n") + "\n"
    }

    /// The photos of everything that was chosen. Each has to be opened and stored by itself, before `changes`.
    public var chosenPhotos: [UUID] {
        var seen: Set<UUID> = []
        return entries.filter { $0.choice != .skip }.flatMap(\.pictures).filter { photos[$0] != nil && seen.insert($0).inserted }
    }
    /// One of them, made ready like any picture someone adds, or nil when it can't be read.
    public func photo(_ id: UUID) -> Data? { autoreleasepool { photos[id].flatMap { try? album?.file($0) }.flatMap { Pictures.isReady($0) ? $0 : Pictures.prepare($0) } } }

    /// The changes to store, all of them or none.
    /// - Parameter lost: photos that couldn't be read. Their items come without them.
    public func changes(without lost: Set<UUID> = []) throws -> [Change] {
        var renamed: [String: String] = [:]
        for e in entries where e.choice == .keepBoth { for id in Self.ownIDs(e.json, .group(Format.fields(of: e.kind))) { renamed[id] = UUID().uuidString } }
        // Photos are stored before, under the id they have.
        for id in photos.keys { renamed[id.uuidString] = nil }
        var out: [Change] = takesLinks ? try links.map { .putFact($0.fact, try JSON.encoder().encode($0)) } : []
        for e in entries where e.choice != .skip && [.new, .grows, .conflict].contains(e.status) && !isOrphan(e) {
            var json = e.json.mapText { renamed[$0] ?? $0 }
            if !lost.isEmpty, let shown = json["pictures"]?.list {
                let left = shown.filter { p in p["id"]?.text.flatMap(UUID.init(uuidString:)).map(lost.contains) != true }
                json["pictures"] = left.isEmpty ? nil : .array(left)
            }
            let recording = json["recording"]; json["recording"] = nil
            func put<T: Item>(_ type: T.Type) throws { out.append(try .save(Self.settled(JSON.decoder().decode(T.self, from: json.data())))) }
            try put(Parcel.type(of: e.kind))
            if let recording, let id = json["id"]?.text.flatMap(UUID.init(uuidString:)) { out.append(try .save(JSON.decoder().decode(Recording.self, from: recording.data()), for: id)) }
            else if let own = e.item?.id, let recording = recordings[own], e.hasRecording, let id = json["id"]?.text.flatMap(UUID.init(uuidString:)) { out.append(.putRecording(id, recording)) }
            for p in e.pictures { if let data = pictures[p] { out.append(.putPicture(renamed[p.uuidString].flatMap(UUID.init(uuidString:)) ?? p, data)) } }
        }
        return out
    }

    /// Someone may write only the list of what ends a stage. The older fields then say the same.
    static func settled<T: Item>(_ item: T) -> T {
        func tidy(_ steps: [Step]) -> [Step] { steps.map { var s = $0; s.settle(); return s } }
        if var r = item as? Recipe { r.steps = tidy(r.steps); return r as? T ?? item }
        if var v = item as? Variation { v.ownSteps = tidy(v.ownSteps); return v as? T ?? item }
        return item
    }

    /// A variation whose recipe is in this file but isn't being added. It says nothing without it.
    public func isOrphan(_ e: Entry) -> Bool {
        guard e.kind == .variation, let base = (e.item as? Variation)?.base.id else { return false }
        return entries.contains { $0.kind == .recipe && $0.item?.id == base && $0.choice == .skip && $0.status != .identical && $0.status != .conflict }
    }

    /// The person says which recipe a variation belongs to.
    public mutating func choose(_ recipe: Recipe, for entry: Entry.ID) {
        guard let i = entries.firstIndex(where: { $0.id == entry }), entries[i].kind == .variation else { return }
        entries[i].json["base"] = .object(["id": .string(recipe.id.uuidString), "name": .string(recipe.name)])
        entries[i].issues.removeAll { $0.place.hasSuffix(", base") }
        entries[i].settle(over: recipe)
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

private extension ImportPlan {
    /// An item of another app that was brought over before is the person's own by now. It only gets what it never had:
    /// its graph, and its pictures when it has none.
    mutating func compare(_ i: Int, with library: Parcel, _ measured: Set<UUID>) {
        guard let item = entries[i].item else { return }
        if recordings[item.id] != nil { entries[i].hasRecording = true }
        guard entries[i].status == .conflict || entries[i].status == .identical, let mine = library[entries[i].kind].first(where: { $0.id == item.id }) else { return }
        entries[i].choice = .skip
        func bare(_ item: any Item) -> JSONValue? { var v = try? Parcel.json(item); for key in ["updated", "created", "pictures", "duration"] { v?[key] = nil }; return v }
        if bare(mine) == bare(item) { entries[i].status = .identical }
        let graph = recordings[item.id] != nil && !measured.contains(item.id), shown = mine.shownPictures.isEmpty ? item.shownPictures : []
        guard graph || !shown.isEmpty, var json = try? Parcel.json(mine) else { entries[i].hasRecording = false; return }
        if !shown.isEmpty { json["pictures"] = entries[i].json["pictures"] }
        if graph, (mine as? Brew)?.duration == 0 { json["duration"] = entries[i].json["duration"] }
        json["updated"] = .string(JSON.string(.now))
        guard let grown = try? JSON.decoder().decode(Parcel.type(of: entries[i].kind), from: json.data()) else { return }
        entries[i].status = .grows; entries[i].choice = .add; entries[i].differences = []; entries[i].issues = []
        entries[i].json = json; entries[i].item = grown; entries[i].title = grown.title
        entries[i].pictures = shown.map(\.id); entries[i].hasRecording = graph
    }
}

extension ImportPlan.Entry {
    /// Finds the steps a variation names in its recipe, and works out what it changes.
    mutating func settle(over recipe: Recipe, given: [String: String] = [:]) {
        let place = id.replacing("-", with: " ")
        var lost: [String] = []
        if let list = json["steps"]?.list {
            json["steps"] = .array(list.map { c in
                var c = c
                guard let s = c["step"]?.text else { return c }
                func plain(_ t: String?) -> String? { t?.lowercased().trimmingCharacters(in: .whitespaces) }
                let named = recipe.steps.filter { plain($0.name) == plain(s) }
                let found = recipe.steps.first { $0.id == UUID(uuidString: given[s] ?? s) } ?? Int(s).flatMap { recipe.steps.indices.contains($0 - 1) ? recipe.steps[$0 - 1] : nil }
                    // A pour and the wait after it may share a name. What is changed says which is meant.
                    ?? (named.count > 1 ? named.first { ($0.kind == .pour) == (c["target"] != nil || c["flow"] != nil || c["height"] != nil) } : named.first)
                if let found { c["step"] = .string(found.id.uuidString) } else { lost.append(s) }
                return c
            })
        }
        issues += lost.map { Issue(.problem, "\(place), steps", tr("“\($0)” isn't a step of “\(recipe.name)”")) }
        guard lost.isEmpty, let v = try? JSON.decoder().decode(Variation.self, from: json.data()) else { if lost.isEmpty { issues.append(Issue(.problem, place, tr("couldn't be read"))) }; status = .invalid; choice = .skip; return }
        let whole = recipe.with(v)
        for problem in whole.problems() where !recipe.problems().contains(problem) { issues.append(Issue(.warning, place, problem)) }
        item = v; title = v.title; candidates = []
        differences = recipe.changes(to: whole).map { Comparison.Row(name: $0.name, values: [$0.from, $0.to]) }
        if v.isPlain { issues.append(Issue(.note, place, tr("changes nothing in “\(recipe.name)”"))) }
        if status == .needsRecipe { status = .new; choice = .add }
    }
}

public enum Importer {
    /// A zip is read piece by piece, so it may be much larger than text.
    public static let sizeLimit = 2000 * 1024 * 1024
    static let textLimit = 300 * 1024 * 1024
    /// More than this isn't opened at once.
    static let small = 100 * 1024 * 1024

    /// - Parameter joining: only for a file of another app where every purchase is a coffee: makes them bags of one.
    /// - Parameter measured: brews in the library that have readings.
    /// - Parameter links: the links this phone already has. A file never changes one of them.
    public static func plan(_ data: Data, into library: Parcel, joining: Bool = false, measured: Set<UUID> = [], links: Set<String> = []) -> ImportPlan {
        var p = plan(data, into: library, joining: joining, measured: measured, small: small)
        p.links.removeAll { links.contains($0.id) }
        return p
    }
    static func plan(_ data: Data, into library: Parcel, joining: Bool = false, measured: Set<UUID> = [], small: Int) -> ImportPlan {
        var plan = ImportPlan()
        guard data.count <= (Zip.isZip(data) ? sizeLimit : textLimit) else { plan.issues = [Issue(.problem, "", tr("the file is too big"))]; return plan }
        var files: [String: Data] = [:], text = data, folder: BeanconquerorFolder?
        if Zip.isZip(data) {
            do {
                let zip = try Zip.Archive(data)
                if !zip.contains("export.json") { folder = try BeanconquerorFolder(zip) }
                if let folder { text = try folder.lists.file(folder.main) ?? Data() } else {
                    if zip.size > small {
                        plan.album = zip
                        for name in zip.names where name.lowercased().hasSuffix(".json") { files[name] = try zip.file(name) }
                    } else { files = try Zip.read(data) }
                    guard let main = files["export.json"] ?? files.filter({ $0.key.lowercased().hasSuffix(".json") }).min(by: { $0.key.count < $1.key.count })?.value else {
                        plan.issues = [Issue(.problem, "", tr("the zip has no export.json in it"))]; return plan
                    }
                    text = main
                }
            } catch {
                plan.issues = [Issue(.problem, "", error as? ZipError == .tooBig ? tr("the zip holds too much") : tr("the zip is damaged"))]; return plan
            }
        }
        var found: JSONValue
        switch Repair.read(text) {
        case .failure(let issue): plan.issues = [issue]; return plan
        case .success(let read): found = read.value; plan.issues = read.notes
        }
        if Beanconqueror.isOne(found) {
            do {
                if let folder { found = try folder.whole(found) }
                let theirs = Beanconqueror(found, joining: joining, folder: folder)
                plan.issues += theirs.issues; plan.origin = Beanconqueror.name; plan.twins = theirs.twins; plan.isPartial = theirs.isPartial
                plan.recordings = theirs.recordings; plan.photos = theirs.photos; plan.album = folder?.zip
                found = try Exporter.document(theirs.parcel, readings: .none, picturesInside: false, on: .now)
                found["picturesLeftOut"] = nil
            } catch { plan.issues = [Issue(.problem, "", tr("a part of it is damaged"))]; return plan }
        }
        var reader = Reader(library: library, files: files, plan: plan)
        reader.read(found)
        plan = reader.plan
        // What is already here may have been changed since. A second import only brings what is new.
        if plan.origin != nil { for i in plan.entries.indices { plan.compare(i, with: library, measured) } }
        return plan
    }
}

/// Finds the JSON in what people really paste: fenced blocks, a sentence before it, curly quotes, trailing commas.
enum Repair {
    struct Failure: Error { var issue: Issue }
    enum Outcome { case success((value: JSONValue, notes: [Issue])), failure(Issue) }

    static func read(_ data: Data) -> Outcome {
        if let v = try? JSONValue(data: data) { return .success((v, [])) }
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return .failure(Issue(.problem, "", tr("this isn't text or a zip, so there is nothing to read"))) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        if text.isEmpty { return .failure(Issue(.problem, "", tr("it is empty"))) }
        guard let from = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return .failure(Issue(.problem, "", tr("there is no JSON in it"))) }
        // Prose may use brackets too, and may quote a small piece before the whole file, so the first that looks
        // like a file wins, and otherwise the first that holds anything.
        var at: String.Index? = from, tries = 0, cut = false, spare: (JSONValue, [Issue])?
        while let start = at, tries < 40 {
            tries += 1
            var after = text.index(after: start)
            if let end = close(text, from: start) {
                let piece = String(text[start...end])
                var notes = start == text.startIndex && text.index(after: end) == text.endIndex ? [] : [Issue(.note, "", tr("text around the JSON was ignored"))]
                var value = try? JSONValue(data: Data(piece.utf8))
                if value == nil { value = try? JSONValue(data: Data(tidy(piece).utf8)); notes.append(Issue(.note, "", tr("small mistakes in the JSON were fixed: quotes, commas or comments"))) }
                if let value, looksRight(value) {
                    if isFile(value) { return .success((value, notes)) }
                    spare = spare ?? (value, notes)
                    after = text.index(after: end)
                }
            } else if !cut, spare == nil { cut = true }
            at = text[after...].firstIndex { $0 == "{" || $0 == "[" }
        }
        if let spare { return .success(spare) }
        if cut { return .failure(Issue(.problem, "", tr("the JSON stops before it is finished. it was probably cut off when it was copied"))) }
        let why = reason(tidy(String(text[from...])), text[..<from].count { $0 == "\n" })
        return .failure(Issue(.problem, "", tr("the JSON has a mistake that can't be fixed safely") + (why.map { ": \($0)" } ?? "")))
    }

    private static func looksRight(_ v: JSONValue) -> Bool {
        switch v { case .object(let o): !o.isEmpty; case .array(let a): a.contains { if case .object = $0 { true } else { false } }; default: false }
    }

    private static func isFile(_ v: JSONValue) -> Bool {
        guard case .object(let o) = v else { return false }
        return o["format"] != nil || ItemKind.allCases.contains { o[$0.plural] != nil }
    }

    private static func reason(_ s: String, _ before: Int) -> String? {
        do { _ = try JSONValue(data: Data(s.utf8)); return nil } catch { return (error as? JSONMistake).map { tr("\($0.text), near line \($0.line + before)") } }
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
            if lists.isEmpty { return stop(tr("the list doesn't hold anything this app knows")) }
            plan.issues.append(Issue(.warning, "", tr("it doesn't say it is a “\(Format.name)” file. its items were recognized by their fields")))
        case .object(let top):
            if let format = top["format"], format.text != Format.name { return stop(tr("it says its format is “\(format.text ?? "?")”, and this app reads “\(Format.name)”")) }
            if let v = top["version"], top["format"] != nil {
                guard let n = v.number ?? v.text.flatMap(Double.init) else { return stop(tr("its version isn't a number")) }
                if n > Double(Format.version) { return stop(tr("it was made for a newer version of this app (format \(Checker.tidy(n)), this one reads up to \(Format.version)). update the app and try again")) }
            }
            var some: [(ItemKind, JSONValue, String)] = [], used: Set<String> = ["format", "version", "exported", "conventions", "picturesLeftOut", "analysis", MyLink.field]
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
            else { for key in top.keys.sorted() where !used.contains(key) { plan.issues.append(Issue(.warning, key, tr("isn't part of the format and is left out"))) } }
            if top["format"] == nil, !some.isEmpty { plan.issues.append(Issue(.warning, "", tr("it doesn't say it is a “\(Format.name)” file. its items were recognized by their fields"))) }
            plan.links = MyLink.read(top[MyLink.field])
            if let n = top["picturesLeftOut"]?.number, n > 0 { plan.issues.append(Issue(.note, "", tr("\(Checker.tidy(n)) \(n == 1 ? tr("picture was") : tr("pictures were")) left out when it was made"))) }
            lists = some
        default: return stop(tr("it doesn't hold any items"))
        }
        if lists.isEmpty { return stop(tr("it doesn't hold any items")) }
        if lists.count > 20_000 { return stop(tr("it holds more items than this app can take at once")) }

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
        splitAccessories(&checked)
        let all = checked.compactMap { c in c.json.map { (kind: c.kind, json: $0) } }
        for (i, c) in checked.enumerated() {
            var issues = c.issues
            var json = c.json ?? .object([:])
            let bad = c.json == nil || issues.contains { $0.level == .problem }
            var item: (any Item)?
            if !bad {
                json = join(json, kind: c.kind, all: all, at: c.place, &issues)
                // A variation names steps of a recipe that has to be found first.
                if c.kind != .variation { do { item = try decode(json, c.kind) } catch { issues.append(Issue(.problem, c.place, tr("couldn't be read: \(Self.say(error))"))) } }
            }
            var entry = ImportPlan.Entry(id: "\(c.kind.rawValue)-\(i)", kind: c.kind, title: item?.title ?? c.raw["name"]?.text ?? c.place, status: .new, issues: issues, choice: .add, differences: [], pictures: [], hasRecording: json["recording"] != nil, item: item, json: json)
            if c.kind == .variation, !bad {
                if json["name"]?.text ?? "" == "" { entry.title = json["number"]?.number.map { tr("day \(Checker.tidy($0))") } ?? json["coffee"]?["name"]?.text ?? "variation" }
                findRecipe(&entry, all: all, at: c.place)
            }
            if entry.status == .needsRecipe || entry.status == .invalid { plan.entries.append(entry); continue }
            if let item = entry.item { judge(&entry, item, all: all, at: c.place) } else { entry.status = .invalid; entry.choice = .skip }
            if entry.status != .invalid, let twin = plan.entries.first(where: { $0.kind == entry.kind && $0.status != .invalid && $0.json["id"] == entry.json["id"] }) {
                entry.issues.append(Issue(.problem, c.place, tr("has the same id as “\(twin.title)” in this file"))); entry.status = .invalid; entry.choice = .skip
            }
            plan.entries.append(entry)
        }
    }

    /// Files of version 1 name a slow feeder and other accessories in words, on the grinder or brewer.
    private func splitAccessories(_ checked: inout [(kind: ItemKind, json: JSONValue?, issues: [Issue], place: String, raw: JSONValue)]) {
        func same(_ a: String?, _ b: String) -> Bool { a?.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        for i in checked.indices {
            guard var json = checked[i].json, let id = json["id"]?.text, let name = json["name"]?.text else { continue }
            var words: [(String, Accessory.Use)] = []
            if checked[i].kind == .grinder, let s = json["slowFeeder"]?.text { words = [(s, .slowFeeder)]; json["slowFeeder"] = nil }
            if checked[i].kind == .brewer { words = (json["accessories"]?.list ?? []).compactMap(\.text).map { ($0, .other) }; json["accessories"] = nil }
            guard !words.isEmpty else { continue }
            checked[i].json = json
            for (w, use) in words where !w.isEmpty && !library.accessories.contains(where: { same($0.name, w) }) && !checked.contains(where: { $0.kind == .accessory && same($0.json?["name"]?.text, w) }) {
                var a = Accessory(name: w, use: use); a.goesWith = [Link(id: UUID(uuidString: id), name: name)]; a.isUsual = use == .other
                if let j = try? Parcel.json(a) { checked.append((.accessory, j, [Issue(.note, "accessory", tr("was part of “\(name)” in an older file. now it is a thing of its own"))], "accessory", j)) }
            }
        }
    }

    /// The recipe a variation changes: the one with its id, or the only one with its name. Otherwise the person is asked.
    private func findRecipe(_ entry: inout ImportPlan.Entry, all: [(kind: ItemKind, json: JSONValue)], at place: String) {
        let name = entry.json["base"]?["name"]?.text ?? ""
        func same(_ a: String) -> Bool { a.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        let inFile = all.filter { $0.kind == .recipe }.compactMap { try? JSON.decoder().decode(Recipe.self, from: $0.json.data()) }
        let newest = library.newestRecipes
        if let id = entry.json["base"]?["id"]?.text.flatMap(UUID.init(uuidString:)), let r = inFile.first(where: { $0.id == id }) ?? library.recipes.first(where: { $0.id == id }) { return entry.settle(over: r, given: given) }
        let here = inFile.filter { same($0.name) }, there = newest.filter { same($0.name) }
        let found = here.isEmpty ? there : here
        if found.count == 1 { entry.json["base"] = .object(["id": .string(found[0].id.uuidString), "name": .string(found[0].name)]); return entry.settle(over: found[0], given: given) }
        entry.status = .needsRecipe; entry.choice = .skip
        entry.candidates = (found.isEmpty ? newest : found).map { Link(id: $0.id, name: $0.version > 1 ? tr("\($0.name), version \($0.version)") : $0.name) }
        entry.issues.append(Issue(.warning, "\(place), base", found.isEmpty ? tr("you have no recipe called “\(name)”. say which one it changes") : tr("you have \(found.count) recipes called “\(name)”. say which one it changes")))
    }

    private mutating func stop(_ text: String) { plan.issues.append(Issue(.problem, "", text)) }

    private func guess(_ v: JSONValue) -> ItemKind? {
        guard case .object(let o) = v else { return nil }
        let keys = Set(o.keys.map { $0.lowercased() })
        if keys.contains("base") { return .variation }
        if keys.contains("steps") || keys.contains("dose") && keys.contains("name") && !keys.contains("started") { return .recipe }
        if keys.contains("started") { return .brew }
        guard keys.contains("name") else { return nil }
        if !keys.isDisjoint(with: ["roaster", "variety", "bags", "producer", "process", "roasternotes", "roaster_notes"]) { return .coffee }
        if keys.contains("entries") { return .collection }
        if !keys.isDisjoint(with: ["hardness", "alkalinity", "calcium", "magnesium"]) { return .water }
        if keys.contains("burrs") { return .grinder }
        if keys.contains("abilities") { return .brewer }
        if keys.contains("grams") { return .vessel }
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
        known.formUnion(plan.pictures.keys.map(\.uuidString)); known.formUnion(plan.photos.keys.map(\.uuidString))
        for var p in list {
            let id = p["id"]?.text ?? UUID().uuidString
            var data: Data?
            if let file = p["file"]?.text { data = files[file] ?? files.first { $0.key.hasSuffix("/" + (file.split(separator: "/").last.map(String.init) ?? file)) }?.value }
            // In a large file it is only looked for now, and opened when it is saved.
            if data == nil, let file = p["file"]?.text, let album = plan.album, album.contains(file), let u = UUID(uuidString: id) { plan.photos[u] = file; p["file"] = nil; p["data"] = nil; kept.append(p); continue }
            if data == nil, let text = p["data"]?.text { data = Data(base64Encoded: text.split(separator: ",").last.map(String.init) ?? text, options: .ignoreUnknownCharacters) }
            p["file"] = nil; p["data"] = nil
            if let data {
                if let good = Pictures.isReady(data) ? data : Pictures.prepare(data), let u = UUID(uuidString: id) { plan.pictures[u] = good; kept.append(p) }
                else { issues.append(Issue(.warning, "\(place), pictures", tr("one picture couldn't be read and is left out"))) }
            } else if known.contains(id) { kept.append(p) } else { lost += 1 }
        }
        if lost > 0 { issues.append(Issue(.warning, "\(place), pictures", tr("\(lost) \(lost == 1 ? tr("picture isn't") : tr("pictures aren't")) in the file"))) }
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
            else { issues.append(Issue(.note, "\(place), \(label)", tr("“\(name)” isn't in your library, so only its name is kept"))) }
            return link
        }
        var json = json
        func setup(_ s: JSONValue?) -> JSONValue? {
            guard var s else { return nil }
            for (key, target) in [("brewer", ItemKind.brewer), ("grinder", .grinder), ("water", .water)] { if s[key] != nil { s[key] = find(s[key], target, key) } }
            // A basket or a paper by its name is the person's own when they have one of that name.
            if let used = s["accessories"]?.list { s["accessories"] = .array(used.map { u in find(u, .accessory, "accessories") ?? u }) }
            return s
        }
        switch kind {
        case .recipe:
            for (key, target) in [("coffee", ItemKind.coffee), ("parent", .recipe), ("madeFor", .brewer)] { if json[key] != nil { json[key] = find(json[key], target, key) } }
            json["setup"] = setup(json["setup"])
        case .variation:
            for (key, target) in [("coffee", ItemKind.coffee), ("collection", .collection)] { if json[key] != nil { json[key] = find(json[key], target, key) } }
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
        func one<T: Item>(_ type: T.Type) throws -> any Item { try ImportPlan.settled(JSON.decoder().decode(T.self, from: json.data())) }
        if let r = json["recording"] { _ = try JSON.decoder().decode(Recording.self, from: r.data()) }
        return try one(Parcel.type(of: kind))
    }

    private static func say(_ error: any Error) -> String {
        guard let e = error as? DecodingError else { return tr("it has a mistake") }
        switch e {
        case .keyNotFound(let key, _): return tr("“\(key.stringValue)” is missing")
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): return c.codingPath.map(\.stringValue).joined(separator: ", ")
        @unknown default: return tr("it has a mistake")
        }
    }

    // MARK: Against the library

    private mutating func judge(_ entry: inout ImportPlan.Entry, _ item: any Item, all: [(kind: ItemKind, json: JSONValue)], at place: String) {
        entry.pictures = (entry.json["pictures"]?.list ?? []).compactMap { $0["id"]?.text.flatMap(UUID.init(uuidString:)) }
        if var r = item as? Recipe {
            for problem in r.problems() { entry.issues.append(Issue(.warning, place, problem)) }
            if r.water == nil, !r.method.weighsBeverage { entry.issues.append(Issue(.warning, "\(place), water", tr("is missing, so there is no ratio"))) }
            if r.yield == nil, r.method.weighsBeverage { entry.issues.append(Issue(.warning, "\(place), yield", tr("is missing, so the shot has no end"))) }
            // Only a person can say a recipe works.
            if r.validated, r.source.kind == .ai {
                r.validated = false; r.validationNote = nil; entry.json["validated"] = nil; entry.json["validationNote"] = nil
                entry.issues.append(Issue(.warning, "\(place), validated", tr("is turned off, because an assistant wrote this recipe and nobody has brewed it")))
            }
            if let parent = r.parent?.id.flatMap({ id in library.recipes.first { $0.id == id } }), parent.id != r.id {
                if r.version <= parent.version { r.version = parent.version + 1; entry.json["version"] = .number(Double(r.version)) }
                entry.differences = Comparison.changes(from: parent, to: r)
            }
            entry.item = r
        }
        guard let mine = library[entry.kind].first(where: { $0.id == item.id }) else {
            if entry.kind != .brew, library[entry.kind].contains(where: { $0.title.compare(item.title, options: .caseInsensitive) == .orderedSame }) { entry.issues.append(Issue(.note, place, tr("you already have one with this name. this one is added next to it"))) }
            return
        }
        // What a variation changes in its recipe is worth more than what changed in the file.
        let isVariation = item is Variation
        func bare(_ item: any Item) -> JSONValue? { Parcel.bare(item) }
        // A link to something that is gone lost its id when the file was read. That alone is no difference.
        let theirs = bare(entry.item ?? item)
        func isSame(_ other: any Item) -> Bool {
            guard let v = bare(other) else { return false }
            var unsaid: [Issue] = []
            return v == theirs || join(v, kind: entry.kind, all: all, at: "", &unsaid) == theirs
        }
        if isSame(mine) { entry.status = .identical; entry.choice = .skip; return }
        entry.status = .conflict; entry.choice = .keepBoth
        // A starting recipe nobody has touched is the app's, not the person's. Theirs takes its place and keeps its name,
        // so there aren't two of it and their brews still lead to it. The other way round, theirs stays.
        if entry.kind == .recipe {
            let starts = Seeds.everywhere.filter { $0.id == item.id }, isMineUntouched = (mine as? Recipe).map(Parcel.isUntouched) ?? false
            // The same starting recipe in another language is nothing new.
            if isMineUntouched, starts.contains(where: isSame) { entry.status = .identical; entry.choice = .skip; return }
            if isMineUntouched {
                entry.choice = .replace
                entry.issues.append(Issue(.warning, "", tr("takes the place of the starting recipe “\(mine.title)”, which you haven't changed")))
            } else if starts.contains(where: isSame) {
                entry.choice = .skip
                entry.issues.append(Issue(.warning, "", tr("is one of the app's starting recipes. you have your own version of it, and it stays as it is")))
            }
        }
        if let a = mine as? Recipe, let b = entry.item as? Recipe { entry.differences = Comparison.changes(from: a, to: b) }
        if isVariation, let a = mine as? Variation, let b = entry.item as? Variation, let r = library.recipes.first(where: { $0.id == a.base.id }) {
            entry.differences = r.with(a).changes(to: r.with(b)).map { Comparison.Row(name: $0.name, values: [$0.from, $0.to]) }
        }
        if entry.differences.isEmpty { entry.differences = Self.differences(bare(mine), bare(entry.item ?? item)) }
    }

    private static func differences(_ a: JSONValue?, _ b: JSONValue?) -> [Comparison.Row] {
        guard case .object(let a)? = a, case .object(let b)? = b else { return [] }
        func say(_ v: JSONValue?) -> String? {
            switch v { case nil, .null?: nil; case .bool(let b)?: b ? tr("yes") : tr("no"); case .number(let n)?: Words.number(n, 3); case .string(let s)?: s; case .array(let l)?: "\(l.count)"; case .object(let o)?: o["name"]?.text ?? tr("as it is") }
        }
        return Set(a.keys).union(b.keys).sorted().filter { a[$0] != b[$0] }.map { key in
            var values = [say(a[key]), say(b[key])]
            if values[0] == values[1] { values[1] = values[1] == tr("as it is") ? tr("changed") : (values[1] ?? "") + tr(", changed") }
            return Comparison.Row(name: key, values: values)
        }
    }
}
