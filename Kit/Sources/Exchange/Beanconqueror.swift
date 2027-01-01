import CryptoKit
import Foundation
import Model

/// Reads what someone exported from Beanconqueror and says the same in this app's own words. What comes out goes
/// through the same checks and the same preview as any other file.
///
/// Only the names of the fields are known here. No code, words or lists of Beanconqueror are used, because its
/// license doesn't allow that. In its files a zero and an empty text mean that nobody filled something in.
struct Beanconqueror {
    static let name = "Beanconqueror"

    /// What the file holds, in this app's words.
    var parcel = Parcel()
    var issues: [Issue] = []
    /// Coffees that were bought more than once, each time written down as a coffee of its own.
    var twins = 0
    /// Readings of the brews, ready to be stored.
    var recordings: [UUID: Data] = [:]
    /// Which file of the folder each picture is. They are only opened once someone wants them.
    var photos: [UUID: String] = [:]
    /// Whether this is the list alone, and the whole folder would have graphs or pictures.
    var isPartial = false

    static func isOne(_ v: JSONValue) -> Bool {
        guard case .object(let o) = v, o["format"] == nil else { return false }
        return o["BREWS"]?.list != nil && o["BEANS"]?.list != nil || o["PREPARATION"]?.list != nil && o["MILL"]?.list != nil
    }

    // MARK: Reading

    /// How each brewer works, as the file says it.
    private var styles: [UUID: String] = [:]
    private let folder: BeanconquerorFolder?
    private var places: [String: (coffee: UUID, bag: UUID, container: UUID?)] = [:]
    /// Things that were left out or need a word, counted, so a long history doesn't become a long list of notes.
    private var pictures = 0, extra = 0, graphs = 0, damaged = 0, other = 0, flavors = 0, untimed = 0, millilitres = 0, unclear = 0

    /// - Parameter joining: puts purchases of the same coffee together as bags of one.
    /// - Parameter folder: the zip it came in. Without one there is only the list itself.
    init(_ file: JSONValue, joining: Bool, folder: BeanconquerorFolder?) {
        self.folder = folder
        // The settings can hold keys and tokens. The highest rating is all that is ever read from them.
        let settings = file["SETTINGS"]?.list?.first
        let top = settings?.amount("brew_rating") ?? 5, beanTop = settings?.amount("bean_rating") ?? 5

        for m in file["MILL"]?.list ?? [] { grinder(m) }
        for p in file["PREPARATION"]?.list ?? [] { brewer(p) }
        for w in file["WATER"]?.list ?? [] { water(w) }
        let brews = file["BREWS"]?.list ?? []
        coffees(file["BEANS"]?.list ?? [], uses: Dictionary(grouping: brews) { $0.said("bean") ?? "" }, joining: joining, top: beanTop)
        for b in brews { brew(b, top: top) }

        func note(_ n: Int, _ one: String, _ many: String, _ level: Issue.Level = .note) { if n > 0 { issues.append(Issue(level, "", n == 1 ? one : "\(n) \(many)")) } }
        if folder == nil, brews.count == 500 || file["BEANS"]?.list?.count == 500 { issues.append(Issue(.warning, "", tr("it stops at exactly 500, so there may be more in the other files of the zip. choose the whole zip instead"))) }
        note(graphs, tr("one brew has a graph that isn't in this file"), tr("brews have a graph that isn't in this file"), .warning)
        note(damaged, tr("one graph couldn't be read. its brew comes without it"), tr("graphs couldn't be read. their brews come without them"), .warning)
        note(pictures, tr("one picture isn't in this file"), tr("pictures aren't in this file"), .warning)
        note(extra, tr("one picture is left out, because water has none here and equipment has one each"), tr("pictures are left out, because water has none here and equipment has one each"))
        note(other, tr("one graph also held temperatures or other readings, which have no place here"), tr("graphs also held temperatures or other readings, which have no place here"))
        isPartial = graphs + pictures > 0 && recordings.isEmpty && photos.isEmpty && damaged == 0
        note(flavors, tr("one flavor picked from Beanconqueror's own list is left out. flavors you typed yourself are here"), tr("flavors picked from Beanconqueror's own list are left out. flavors you typed yourself are here"), .warning)
        note(unclear, tr("one shot only has an amount that can be water or coffee. it's in its notes"), tr("shots only have an amount that can be water or coffee. it's in their notes"))
        note(untimed, tr("one brew has no time"), tr("brews have no time"))
        note(millilitres, tr("one amount was in millilitres and counts as grams"), tr("amounts were in millilitres and count as grams"))
        let roasting = ["GREEN_BEANS", "ROASTING_MACHINES"].reduce(0) { $0 + (file[$1]?.list?.count ?? 0) }
        note(roasting, tr("one thing for roasting at home is left out"), tr("things for roasting at home are left out"))
    }

    private func id(_ v: JSONValue, _ what: String) -> UUID { v["config"]?.said("uuid").map { UUID(uuidString: $0) ?? Self.derived($0, what) } ?? Self.derived("\(v)", what) }
    /// The same every time, so importing twice finds what is already here.
    static func derived(_ from: String, _ what: String) -> UUID {
        let b = Array(SHA256.hash(data: Data("\(from.lowercased())/\(what)".utf8)).prefix(16))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6] & 0x0F | 0x80, b[7], b[8] & 0x3F | 0x80, b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
    private func made(_ v: JSONValue) -> Date { v["config"]?.amount("unix_timestamp").map(Date.init(timeIntervalSince1970:)) ?? Date(timeIntervalSince1970: 0) }
    /// The pictures of one thing, the first one first. A path is only a place to look, and it isn't kept.
    private mutating func shown(_ v: JSONValue, most: Int = .max) -> [Picture] {
        var out: [Picture] = []
        for path in v["attachments"]?.list?.compactMap(\.text) ?? [] where !path.isEmpty {
            guard let file = folder?.place(of: path) else { pictures += 1; continue }
            guard out.count < most else { extra += 1; continue }
            let id = Self.derived(path, "picture")
            photos[id] = file; out.append(Picture(id: id))
        }
        return out
    }
    private mutating func readings(_ v: JSONValue) -> Recording? {
        guard let path = v.said("flow_profile") else { return nil }
        let own = v["config"]?.said("uuid") ?? ""
        guard let folder, let file = [path, "brews/\(own)_flow_profile.json", "importedGraph/\(own)_flow_profile.json"].lazy.compactMap(folder.place).first else { graphs += 1; return nil }
        guard let data = try? folder.zip.file(file), let read = BeanconquerorFolder.recording(data) else { damaged += 1; return nil }
        if read.hasMore { other += 1 }
        return read.recording
    }
    private static func lines(_ all: [String?]) -> String? { let t = all.compactMap { $0 }.joined(separator: "\n"); return t.isEmpty ? nil : t }
    private static func number(_ v: Double) -> String { Words.number(v, 2) }

    // MARK: Equipment and water

    private mutating func grinder(_ v: JSONValue) {
        var g = Grinder(name: v.said("name") ?? "grinder")
        g.id = id(v, "grinder"); g.notes = v.said("note"); g.adjustableSpeed = v.isOn("has_adjustable_speed")
        g.created = made(v); g.updated = g.created
        if v.isOn("finished") { g.archived = g.created }
        g.pictures = shown(v, most: 1).nonEmpty; parcel.grinders.append(g)
    }

    private mutating func brewer(_ v: JSONValue) {
        var b = Brewer(name: v.said("name") ?? "brewer", use: v.said("style_type") == "ESPRESSO" ? .espresso : .filter)
        b.id = id(v, "brewer"); b.notes = v.said("note"); b.created = made(v); b.updated = b.created
        if v.isOn("finished") { b.archived = b.created }
        styles[b.id] = v.said("style_type")
        b.pictures = shown(v, most: 1).nonEmpty; parcel.brewers.append(b)
        for t in v["tools"]?.list ?? [] {
            var a = Accessory(name: t.said("name") ?? "accessory")
            a.id = id(t, "accessory"); a.goesWith = [Link(id: b.id, name: b.name)]
            a.created = t["config"]?.amount("unix_timestamp") == nil ? b.created : made(t); a.updated = a.created
            if t.isOn("archived") { a.archived = a.created }
            parcel.accessories.append(a)
        }
    }

    /// Grams of each ion in a mole, and its charge.
    private static var ions: [(key: String, mole: Double, charge: Double, to: WritableKeyPath<Water, Double?>)] { [
        ("calcium", 40.078, 2, \.calcium), ("magnesium", 24.305, 2, \.magnesium), ("sodium", 22.990, 1, \.sodium), ("potassium", 39.098, 1, \.potassium),
        ("chloride", 35.45, 1, \.chloride), ("sulfate", 96.06, 2, \.sulfate),
    ] }
    /// One German degree in ppm as CaCO3, and what a mole of CaCO3 weighs.
    private static let degree = 17.848, chalk = 100.09

    private mutating func water(_ v: JSONValue) {
        var w = Water(name: v.said("name") ?? "water"), rest: [String] = []
        w.id = id(v, "water"); w.created = made(v); w.updated = w.created
        if v.isOn("finished") { w.archived = w.created }
        for i in Self.ions {
            guard let n = v.amount(i.key) else { continue }
            let unit = v.said("\(i.key)_type") ?? ""
            // Counted as CaCO3 means the same charge in chalk.
            func fromChalk(_ ppm: Double) -> Double { ppm / Self.chalk * 2 / i.charge * i.mole }
            switch unit {
            case "mg/l": w[keyPath: i.to] = n
            case "mmol/l": w[keyPath: i.to] = Self.tidy(n * i.mole)
            case "ppm as CaCO3": w[keyPath: i.to] = Self.tidy(fromChalk(n))
            case "°dH": w[keyPath: i.to] = Self.tidy(fromChalk(n * Self.degree))
            default: rest.append(tr("\(i.key) \(Self.number(n)), without a unit"))
            }
        }
        // Both share one unit here. When they differ, the ones that can be counted as CaCO3 are.
        let hard = v.amount("general_hardness").map { ($0, v.said("general_hardness_type") ?? "") }, alkaline = v.amount("total_alkalinity").map { ($0, v.said("total_alkalinity_type") ?? "") }
        let units = Set([hard?.1, alkaline?.1].compactMap { $0 }), known = ["ppm as CaCO3", "°dH"]
        if units.count == 1, let u = units.first, known.contains(u) { w.hardness = hard?.0; w.alkalinity = alkaline?.0; w.basis = u }
        else {
            for (name, value, to) in [("hardness", hard, \Water.hardness), ("alkalinity", alkaline, \Water.alkalinity)] {
                guard let (n, unit) = value else { continue }
                if known.contains(unit) { w[keyPath: to] = unit == "°dH" ? Self.tidy(n * Self.degree) : n; w.basis = known[0] }
                else { rest.append("\(name) \(Self.number(n)) \(unit == "mmol/l" || unit == "mg/l" ? unit : tr("without a unit"))") }
            }
        }
        w.dissolvedSolids = v.amount("tds")
        w.notes = Self.lines([v.said("note"), rest.isEmpty ? nil : rest.joined(separator: ", ")])
        _ = shown(v, most: 0); parcel.waters.append(w)
    }
    private static func tidy(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    // MARK: Coffees

    /// In Beanconqueror every purchase is a coffee, and so is every portion that was frozen from one.
    /// Here a coffee has bags, and what was taken from a bag into the freezer is in containers of it.
    private mutating func coffees(_ beans: [JSONValue], uses: [String: [JSONValue]], joining: Bool, top: Double) {
        var groups: [(key: String, beans: [JSONValue])] = [], at: [String: Int] = [:]
        for b in beans {
            let own = b["config"]?.said("uuid") ?? "\(id(b, "coffee"))", key = b.said("frozenGroupId") ?? own
            if let i = at[key] { groups[i].beans.append(b) } else { at[key] = groups.count; groups.append((key, [b])) }
        }
        var all = groups.map { coffee($0.key, $0.beans, uses, top) }
        func same(_ c: Coffee) -> String? { c.name.isEmpty ? nil : "\(c.name)\n\(c.roaster ?? "")".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let twice = Dictionary(grouping: all.compactMap(same)) { $0 }.filter { $0.value.count > 1 }
        twins = twice.count
        if joining {
            var joined: [Coffee] = [], first: [String: Int] = [:]
            // The first purchase gives its id, so a later file finds it again. The latest one says what the coffee is.
            for c in all.sorted(by: { $0.created < $1.created }) {
                guard let key = same(c), twice[key] != nil else { joined.append(c); continue }
                var c = c
                if let n = c.notes { c.bags[0].notes = Self.lines([c.bags[0].notes, n]); c.notes = nil }
                guard let i = first[key] else { first[key] = joined.count; joined.append(c); continue }
                let old = joined[i], own = c.id
                c.id = old.id; c.created = old.created; c.bags = old.bags + c.bags; c.favorite = c.favorite || old.favorite
                c.pictures += old.pictures.filter { p in !c.pictures.contains { $0.id == p.id } }
                joined[i] = c
                for (k, p) in places where p.coffee == own { places[k] = (old.id, p.bag, p.container) }
            }
            all = joined
        }
        parcel.coffees = all
    }

    private mutating func coffee(_ group: String, _ beans: [JSONValue], _ uses: [String: [JSONValue]], _ top: Double) -> Coffee {
        // What was never frozen by itself is the bag the portions came from. It may be gone.
        let rest = beans.count > 1 || beans[0].said("frozenGroupId") != nil ? beans.first { $0.said("frozenDate") == nil } : beans[0]
        let v = rest ?? beans[0]
        var c = Coffee(name: v.said("name") ?? v.said("roaster").map { tr("\($0) coffee") } ?? tr("coffee without a name"))
        c.id = rest.map { id($0, "coffee") } ?? Self.derived(group, "coffee")
        c.roaster = v.said("roaster"); c.created = beans.map(made).min() ?? made(v); c.updated = c.created
        c.decaf = v.isOn("decaffeinated"); c.favorite = beans.contains { $0.isOn("favourite") }; c.link = v.said("url")
        c.roasterNotes = v.said("aromatics")?.split(whereSeparator: { ",;\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } ?? []
        switch v.said("bean_roasting_type") { case "Filter": c.meant = .filter; case "Espresso": c.meant = .espresso; case "Omni": c.meant = .both; default: break }
        // Only names that mean the same everywhere become a roast level. All of them stay readable in the notes.
        let roast = v.said("roast").flatMap { $0 == "Unknown" ? nil : $0 == "Custom" ? v.said("roast_custom") : $0 }
        switch roast { case "Cinnamon Roast": c.roast = .light; case "Moderate-Light Roast": c.roast = .mediumLight; case "City roast": c.roast = .medium; case "Full City Roast": c.roast = .mediumDark; case "French Roast", "Italian Roast": c.roast = .dark; default: break }

        var origins = (v["bean_information"]?.list ?? []).map { o in (o, BlendPart(o)) }.filter { o, p in !p.isEmpty || ["farm", "farmer", "elevation", "harvest_time"].contains { o.said($0) != nil } }
        var more: [String] = []
        if origins.count == 1, v.said("beanMix") != "Blend" {
            let (o, p) = origins.removeFirst()
            c.country = p.country; c.region = p.region; c.variety = p.variety; c.process = p.process
            c.farm = o.said("farm"); c.producer = o.said("farmer"); c.harvest = o.said("harvest_time")
            if let e = o.said("elevation") { if let span = Self.metres(e) { c.altitude = span } else { more.append(tr("altitude: \(e)")) } }
        } else {
            c.parts = origins.enumerated().map { i, x in var p = x.1; p.id = Self.derived("\(c.id)", "part \(i)"); return p }
            for (o, p) in origins { let t = [o.said("farm"), o.said("farmer"), o.said("elevation").map { tr("altitude \($0)") }, o.said("harvest_time").map { tr("harvest \($0)") }].compactMap { $0 }; if !t.isEmpty { more.append("\(p.country ?? tr("part")): \(t.joined(separator: ", "))") } }
        }
        let certificates = Set((v["bean_information"]?.list ?? []).compactMap { $0.said("certification") }).sorted()
        c.notes = Self.lines([v.said("note"), roast.map { tr("roast: \($0)") }] + more + [
            certificates.isEmpty ? nil : tr("certified: \(certificates.joined(separator: ", "))"), v.said("cupping_points").map { tr("cupping points: \($0)") },
            v.amount("rating").map { tr("you gave it \(Self.number($0)) of \(Self.number(top))") },
        ])

        var bag = Bag(roasted: v.day("roastingDate"))
        bag.id = Self.derived(rest.map { "\(id($0, "coffee"))" } ?? group, "bag")
        bag.opened = v.day("openDate"); bag.purchased = v.day("buyDate")
        bag.notes = Self.lines([v.day("bestDate").map { tr("best before, as written on it: \($0)") }] + beans.map { $0.said("frozenNote") })
        let weights = beans.compactMap { $0.amount("weight") }, costs = beans.compactMap { $0.amount("cost") }
        // Freezing takes the portions off the bag's own weight, so together they are what was bought.
        if !weights.isEmpty { bag.grams = Self.tidy(weights.reduce(0, +)) }
        if !costs.isEmpty { bag.price = Self.tidy(costs.reduce(0, +)) }

        for b in beans {
            for p in shown(b) where !c.pictures.contains(where: { $0.id == p.id }) { c.pictures.append(p) }
            let key = b["config"]?.said("uuid") ?? "", brews = uses[key] ?? []
            func grams(_ u: JSONValue) -> Double? { u.amount("bean_weight_in") ?? u.amount("grind_weight") }
            let used = brews.compactMap(grams).reduce(0, +), weight = b.amount("weight") ?? (beans.count > 1 ? 0 : nil)
            let stay = b.day("frozenDate").map { f in Freeze(from: f, to: b.day("unfrozenDate").flatMap { $0 >= f ? $0 : nil }) }
            var box: UUID?
            if b.said("frozenGroupId") != nil, let stay {
                let style: Container.Style = switch b.said("frozenStorageType") { case "TUBE": .tube; case "COFFEE_JAR": .jar; case "COFFEE_BAG", "ZIP_LOCK", "VACUUM_SEALED": .bag; default: (weight ?? used) <= 30 ? .dose : .bag }
                var x = Container(style: style, grams: weight ?? used, filled: stay.from, name: b.said("frozenId"))
                x.id = id(b, "container"); x.frozen = [stay]
                bag.containers.append(x); box = x.id
            } else if let stay { bag.frozen.append(stay) }
            places[key] = (c.id, bag.id, box)
            for u in brews {
                guard let g = grams(u) else { continue }
                var x = Use(day: Day(made(u)), grams: g, reason: .brew, container: box, brew: id(u, "brew")); x.id = Self.derived("\(id(u, "brew"))", "use")
                bag.uses.append(x)
            }
            let last = brews.map { Day(made($0)) }.max() ?? Day(made(b))
            // More went out than was written down as bought, or a portion was finished with some left. Both end at nothing.
            if let left = weight.map({ $0 - used }), left < -0.05 || (b.isOn("finished") && left > 0.05 && beans.count > 1) {
                var x = Use(day: last, grams: Self.tidy(left), reason: left < 0 ? .correction : .removed, container: box); x.id = Self.derived("\(id(b, "coffee"))", "rest")
                bag.uses.append(x)
            }
            if beans.allSatisfy({ $0.isOn("finished") }) { bag.finished = max(bag.finished ?? last, last) }
        }
        bag.uses.sort { ($0.day, "\($0.id)") < ($1.day, "\($1.id)") }
        c.bags = [bag]
        return c
    }

    /// "1850", "1800-2000 m" or "1.900 masl". Anything else stays as it was written.
    static func metres(_ s: String) -> Span? {
        if s.lowercased().contains(/ft|feet/) { return nil }
        let n = s.replacing(/(\d)[.,](\d{3})(?!\d)/) { "\($0.output.1)\($0.output.2)" }.matches(of: /\d+/).compactMap { Double($0.output) }
        guard (1...2).contains(n.count), n.allSatisfy({ (100...5000).contains($0) }), let low = n.min(), let high = n.max() else { return nil }
        return Span(low, high)
    }

    // MARK: Brews

    private mutating func brew(_ v: JSONValue, top: Double) {
        var b = Brew()
        b.id = id(v, "brew"); b.started = made(v); b.created = b.started; b.updated = b.started; b.recordedIn = Self.name
        let made = v.said("method_of_preparation").flatMap { k in parcel.brewers.first { $0.id == UUID(uuidString: k) ?? Self.derived(k, "brewer") } }
        b.brewer = made; b.setup.brewer = made.map { Link(id: $0.id, name: $0.name) }
        b.grinder = v.said("mill").flatMap { k in parcel.grinders.first { $0.id == UUID(uuidString: k) ?? Self.derived(k, "grinder") } }
        b.setup.grinder = b.grinder.map { Link(id: $0.id, name: $0.name) }
        b.water = v.said("water").flatMap { k in parcel.waters.first { $0.id == UUID(uuidString: k) ?? Self.derived(k, "water") } }
        b.setup.water = b.water.map { Link(id: $0.id, name: $0.name) }
        let tools = Set((v["method_of_preparation_tools"]?.list ?? []).compactMap(\.text).map { UUID(uuidString: $0) ?? Self.derived($0, "accessory") })
        b.setup.accessories = parcel.accessories.filter { tools.contains($0.id) }.map(UsedAccessory.init)
        b.setup.grind = v.said("grind_size"); b.setup.speed = v.amount("mill_speed")
        switch made.flatMap({ styles[$0.id] }) {
        case "ESPRESSO": b.method = .espresso
        case "FULL_IMMERSION": b.method = .custom; b.methodName = "immersion"
        case "PERCOLATION": b.method = .custom; b.methodName = "percolation"
        default: b.method = .pourOver
        }

        if let p = v.said("bean").flatMap({ places[$0] }), let c = parcel.coffees.first(where: { $0.id == p.coffee }) {
            b.coffee = BrewCoffee(c, bag: c.bags.first { $0.id == p.bag }, container: p.container, on: Day(b.started))
        }
        b.dose = v.amount("grind_weight") ?? v.amount("bean_weight_in"); b.temperature = v.amount("brew_temperature")
        func seconds(_ key: String) -> Double? { let s = (v.amount(key) ?? 0) + (v.amount("\(key)_milliseconds") ?? 0) / 1000; return s > 0 ? s : nil }
        b.duration = seconds("brew_time") ?? 0
        if let r = readings(v) {
            recordings[b.id] = try? JSON.encoder().encode(r)
            if b.duration == 0 { b.duration = max(r.weight.last?.t ?? 0, r.pressure.last?.t ?? 0) }
        }
        if b.duration == 0 { untimed += 1 }

        var rest: [String] = []
        let poured = v.amount("brew_quantity"), cup = v.amount("brew_beverage_quantity")
        for (n, key) in [(poured, "brew_quantity_type"), (cup, "brew_beverage_quantity_type")] where n != nil && v.said(key)?.lowercased() == "ml" { millilitres += 1 }
        if b.method.weighsBeverage {
            b.finalWeight = cup
            if let poured { if cup == nil { unclear += 1; rest.append(tr("amount \(Self.number(poured)) g")) } else { rest.append(tr("water \(Self.number(poured)) g")) } }
        } else { b.finalWeight = poured; b.beverage = cup }
        b.tds = v.amount("tds")
        if let t = seconds("coffee_first_drip_time") { var e = BrewEvent(.firstDrip, at: t); e.id = Self.derived("\(b.id)", "drip"); b.events = [e] }

        var taste = Tasting()
        if let r = v.amount("rating"), r <= top { taste.enjoyment = Self.tidy(r / top * 10) }
        taste.words = (v["cupped_flavor"]?["custom_flavors"]?.list ?? []).compactMap(\.text).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if case .object(let picked)? = v["cupped_flavor"]?["predefined_flavors"] { flavors += picked.values.count { $0 == .bool(true) } }
        let scores = ["dry_fragrance", "wet_aroma", "brightness", "flavor", "body", "finish", "sweetness", "clean_cup", "complexity", "uniformity"].compactMap { k in v["cupping"]?.amount(k).map { "\(k.replacing("_", with: " ")) \(Self.number($0))" } }
        taste.notes = Self.lines([v["cupping"]?.said("notes"), scores.isEmpty ? nil : tr("cupping: \(scores.joined(separator: ", "))"), v.amount("rating").map { tr("\(Self.number($0)) of \(Self.number(top)) in Beanconqueror") }])
        if !taste.isEmpty { b.tasting = taste }

        if let t = seconds("coffee_blooming_time") { rest.append(tr("bloom \(Self.number(t)) s")) }
        if let t = seconds("mill_timer") { rest.append(tr("ground for \(Self.number(t)) s")) }
        if let t = seconds("brew_temperature_time") { rest.append(tr("heated for \(Self.number(t)) s")) }
        if let n = v.amount("bean_weight_in"), n != b.dose { rest.append(tr("\(Self.number(n)) g of beans went into the grinder")) }
        rest += [v.said("pressure_profile").map { tr("pressure: \($0)") }, v.said("coffee_type").map { tr("drink: \($0)") }, v.said("coffee_concentration").map { tr("concentration: \($0)") }, v.said("vessel_name").map { tr("cup: \($0)") }].compactMap { $0 }
        if v.isOn("best_brew") { rest.append(tr("marked as the best brew of this coffee")) }
        b.notes = Self.lines([v.said("note"), rest.isEmpty ? nil : rest.joined(separator: ", ")])
        b.favorite = v.isOn("favourite")
        b.pictures = shown(v)
        parcel.brews.append(b)
    }
}

private extension [Picture] { var nonEmpty: [Picture]? { isEmpty ? nil : self } }

private extension BlendPart {
    init(_ v: JSONValue) {
        self.init()
        country = v.said("country"); region = v.said("region"); variety = v.said("variety"); process = v.said("processing"); share = v.amount("percentage").flatMap { $0 <= 100 ? $0 : nil }
    }
}

private extension JSONValue {
    /// Text that somebody wrote.
    func said(_ key: String) -> String? { self[key]?.text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
    /// A number that somebody filled in. Some are kept as text.
    func amount(_ key: String) -> Double? { (self[key]?.number ?? said(key).flatMap { Double($0.replacing(",", with: ".")) }).flatMap { $0 > 0 && $0.isFinite ? $0 : nil } }
    func isOn(_ key: String) -> Bool { self[key] == .bool(true) }
    func day(_ key: String) -> Day? {
        guard let t = said(key), let d = t.count <= 10 ? Day(t) : JSON.date(t).map({ Day($0) }), d.year > 1990 else { return nil }
        return d
    }
}
