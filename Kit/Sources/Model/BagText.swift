import Foundation

/// What a coffee bag says, from the lines of text in a picture of it. Only what it is fairly sure of gets a place;
/// the other lines are kept, so the person can say what they are.
public struct BagText: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public var text: String
        /// Height of the letters. Only the comparison between lines matters.
        public var size: Double
        public init(_ text: String, size: Double = 1) { self.text = text; self.size = size }
    }

    public var name, roaster, country, region, farm, producer, variety, process, harvest: String?
    public var altitude: Span?
    public var decaf = false
    public var roast: Roast?
    public var meant: Meant?
    public var notes: [String] = []
    public var roasted: Day?
    public var grams: Double?
    /// Lines nobody could place.
    public var rest: [String] = []

    /// - Parameter roasters: names already in the library, which are recognized wherever they are.
    public init(_ lines: [Line], roasters: [String] = [], today: Day = .today) {
        var open: [Line] = [], waiting: String?
        for line in lines {
            var text = line.text.trimmingCharacters(in: Self.edges)
            guard text.count > 1 else { continue }
            if let key = waiting {
                waiting = nil
                if Self.key(of: text) == nil, take(key, text, today) { continue }
            }
            if let (key, value) = Self.key(of: text) {
                if value.isEmpty { waiting = key; continue }
                if take(key, value, today) { continue }
            }
            if said(text) { continue }
            if altitude == nil, let (found, left) = Self.altitude(in: text) { altitude = found; text = left }
            if let (found, left) = Self.weight(in: text) { grams = grams ?? found; text = left }
            guard text.contains(where: \.isLetter) else { continue }
            if roaster == nil, let known = roasters.first(where: { Self.plain($0) == Self.plain(text) }) { roaster = known; continue }
            if roaster == nil, Self.words(text).contains(where: Self.roasterWords.contains) { roaster = text; continue }
            if place(text) { continue }
            open.append(Line(text, size: line.size))
        }
        // The largest words left are what the bag calls the coffee.
        if name == nil, let i = open.indices.max(by: { open[$0].size < open[$1].size }) { name = open.remove(at: i).text }
        rest = open.map(\.text)
    }

    /// Fills what is still empty and never writes over something.
    public func fill(_ c: inout Coffee, _ b: inout Bag) {
        if c.name.trimmingCharacters(in: .whitespaces).isEmpty { c.name = name ?? "" }
        c.roaster = c.roaster ?? roaster; c.country = c.country ?? country; c.region = c.region ?? region; c.farm = c.farm ?? farm
        c.producer = c.producer ?? producer; c.variety = c.variety ?? variety; c.process = c.process ?? process; c.harvest = c.harvest ?? harvest
        c.altitude = c.altitude ?? altitude; c.decaf = c.decaf || decaf; c.roast = c.roast ?? roast; c.meant = c.meant ?? meant; if c.roasterNotes.isEmpty { c.roasterNotes = notes }
        b.roasted = b.roasted ?? roasted; b.grams = b.grams ?? grams
    }

    // MARK: Lines that say what they are, such as "process: washed"

    private static let keys: [(String, [String])] = [
        ("roasted", ["roast date", "roasted on", "roasted", "röstdatum", "fecha de tueste", "fecha de tostado", "fecha de tostión", "tostado el", "tostado"]),
        ("level", ["roast level", "roast profile", "roast degree", "roast", "nivel de tueste", "perfil de tueste", "grado de tueste", "nivel de tostado", "nivel de tostión", "tueste", "tostión"]),
        ("notes", ["tasting notes", "flavour notes", "flavor notes", "cup notes", "tastes like", "we taste", "notes", "notas de cata", "notas de sabor", "notas de taza", "perfil de taza", "perfil de sabor", "sabores", "notas"]),
        ("country", ["country", "origin", "país", "pais", "origen"]), ("region", ["region", "región"]), ("farm", ["farm", "estate", "washing station", "finca", "hacienda", "estación de lavado"]),
        ("producer", ["producers", "producer", "produced by", "grower", "productores", "productora", "productor", "caficultora", "caficultor"]),
        ("variety", ["varieties", "variety", "varietals", "varietal", "cultivar", "variedades", "variedad", "varietales"]),
        ("process", ["processing", "process", "procesamiento", "proceso"]), ("altitude", ["altitude", "elevation", "altura", "altitud", "elevación"]), ("harvest", ["harvest", "crop", "cosecha"]),
        ("name", ["name", "coffee name", "lot", "nombre", "lote"]), ("roaster", ["roaster", "roasted by", "tostador", "tostadora", "tostado por"]),
        ("weight", ["net weight", "net wt", "weight", "peso neto", "contenido neto", "cont. neto", "peso"]),
        ("skip", ["best before", "best by", "best within", "expiry", "exp", "use by", "bb", "consumir preferentemente antes", "consumir antes", "consúmase antes", "mejor antes", "fecha de caducidad", "caducidad", "vencimiento", "vence"]),
    ]
    private static func key(of text: String) -> (String, String)? {
        let low = text.lowercased()
        // The longest word first, so "roasted by" isn't "roasted".
        let all = keys.flatMap { k in k.1.map { (k.0, $0) } }.sorted { $0.1.count > $1.1.count }
        for (key, word) in all where low.hasPrefix(word) {
            let after = text.dropFirst(word.count)
            guard after.isEmpty || !after.first!.isLetter else { continue }
            let value = after.trimmingCharacters(in: edges), hasMark = after.trimmingCharacters(in: .whitespaces).first.map { ":|-–—".contains($0) } ?? false
            // Without a colon, only things that can't be the name of a coffee.
            if value.isEmpty || hasMark || ["roasted", "altitude", "weight", "skip"].contains(key) { return (key, value) }
        }
        return nil
    }

    private mutating func take(_ key: String, _ value: String, _ today: Day) -> Bool {
        switch key {
        case "roasted": guard let d = Self.day(in: value, today: today) else { return false }; roasted = roasted ?? d
        case "level": guard said(value + " roast") else { return false }
        case "notes": let w = Self.parts(value); guard notes.isEmpty else { return false }; notes = w
        case "country": if !place(value) { country = country ?? value }
        case "region": region = region ?? value
        case "farm": farm = farm ?? value
        case "producer": producer = producer ?? value
        case "variety": variety = variety ?? value
        case "process": process = process ?? value.lowercased()
        case "altitude": guard let a = Self.altitude(in: value + " masl")?.0 ?? Self.altitude(in: value)?.0 else { return false }; altitude = altitude ?? a
        case "harvest": harvest = harvest ?? value
        case "name": guard name == nil else { return false }; name = value
        case "roaster": guard roaster == nil else { return false }; roaster = value
        case "weight": guard let g = Self.weight(in: value)?.0 else { return false }; grams = grams ?? g
        default: break
        }
        return true
    }

    /// Decaf, how dark, and what it is meant for. "Filter" alone could be anything, so it needs a second word.
    /// - Returns: whether the line says nothing else.
    private mutating func said(_ text: String) -> Bool {
        var left = Self.words(text)
        func has(_ w: [String]) -> Bool { left.indices.contains { left[$0...].starts(with: w) } }
        func drop(_ w: [String]) { if let i = left.indices.first(where: { left[$0...].starts(with: w) }) { left.removeSubrange(i..<(i + w.count)) } }
        let before = left.count
        for w in ["decaf", "decaffeinated", "descafeinado", "descafeinada", "entkoffeiniert"] where has([w]) { decaf = true; if left.count == 1 { left = [] } }
        for (w, r) in [("medium light", Roast.mediumLight), ("light medium", .mediumLight), ("medium dark", .mediumDark), ("dark medium", .mediumDark), ("light", .light), ("medium", .medium), ("dark", .dark)] {
            let w = w.split(separator: " ").map(String.init)
            if let end = ["roast", "roasted"].first(where: { has(w + [$0]) }) { roast = roast ?? r; drop(w + [end]); break }
        }
        // In Spanish the word for it comes first, and it may be a feminine one: "tueste medio", "tostión media".
        for (w, r) in [("medio claro", Roast.mediumLight), ("claro medio", .mediumLight), ("medio alto", .mediumDark), ("medio oscuro", .mediumDark), ("oscuro medio", .mediumDark), ("claro", .light), ("ligero", .light), ("medio", .medium), ("oscuro", .dark)] {
            let w = w.split(separator: " ").map(String.init), her = w.map { $0.hasSuffix("o") ? $0.dropLast() + "a" : $0 }
            let all = ["tueste", "tostado", "tostion"].flatMap { [[$0] + w, [$0] + her] } + [w + ["roast"], her + ["roast"]]
            if let found = all.first(where: has) { roast = roast ?? r; drop(found); break }
        }
        for (all, m) in [([["filter", "and", "espresso"], ["espresso", "and", "filter"], ["omni", "roast"], ["omniroast"], ["para", "filtro", "y", "espresso"], ["para", "espresso", "y", "filtro"], ["filtro", "y", "espresso"], ["espresso", "y", "filtro"]], Meant.both), ([["filter", "roast"], ["roasted", "for", "filter"], ["for", "filter"], ["tueste", "para", "filtro"], ["tostado", "para", "filtro"], ["para", "filtro"], ["para", "filtrado"]], .filter), ([["espresso", "roast"], ["roasted", "for", "espresso"], ["for", "espresso"], ["tueste", "para", "espresso"], ["tostado", "para", "espresso"], ["para", "espresso"]], .espresso)] {
            if let w = all.first(where: has) { meant = meant ?? m; drop(w); break }
        }
        return before > 0 && left.isEmpty
    }

    // MARK: Lines that don't, such as "Huila, Colombia" or "washed caturra"

    private mutating func place(_ text: String) -> Bool {
        let parts = Self.parts(text)
        if country == nil, let i = parts.firstIndex(where: { Self.countries.contains(Self.plain($0)) }), parts.count <= 3 {
            country = parts[i]
            let others = parts.indices.filter { $0 != i }.map { parts[$0] }
            if let first = others.first, region == nil { region = others.joined(separator: ", "); if Self.processes.contains(where: Self.plain(first).contains) { region = nil; process = process ?? first.lowercased() } }
            return true
        }
        let isProcess = parts.map { p in Self.words(p).contains(where: Self.processes.contains) }, isVariety = parts.map { p in Self.varieties.contains { Self.plain(p).contains($0) } }
        // Every part has to be known. "Honey" alone in a list of tastes is a taste.
        if !parts.isEmpty, zip(isProcess, isVariety).allSatisfy({ $0 || $1 }), Self.words(text).count <= 6 {
            for (i, p) in parts.enumerated() {
                if isProcess[i], isVariety[i] {
                    let w = p.split(separator: " ").map(String.init), one = w.filter { Self.processes.contains(Self.plain($0)) }, two = w.filter { !Self.processes.contains(Self.plain($0)) }
                    process = process ?? one.joined(separator: " ").lowercased(); variety = variety ?? two.joined(separator: " ")
                } else if isProcess[i] { process = process.map { "\($0), \(p.lowercased())" } ?? p.lowercased() }
                else { variety = variety.map { "\($0), \(p)" } ?? p }
            }
            return true
        }
        if notes.isEmpty, parts.count >= 2, parts.allSatisfy({ $0.split(separator: " ").count <= 3 && !$0.contains(where: \.isNumber) }) { notes = parts.map { $0.lowercased() }; return true }
        return false
    }

    // MARK: Numbers

    static func weight(in text: String) -> (Double, String)? {
        guard let m = text.firstMatch(of: #/(?i)(?:^|[^\d.,])(\d{1,4}(?:[.,]\d{1,2})?)\s?(kg|grams|gramos|gr|g|oz|lb)\b\.?(?!\s?/)/#), let n = Double(m.1.replacing(",", with: ".")) else { return nil }
        let grams = switch m.2.lowercased() { case "kg": n * 1000; case "oz": (n * 28.35).rounded(); case "lb": (n * 453.6).rounded(); default: n }
        guard (10...5000).contains(grams) else { return nil }
        return (grams, text.replacingCharacters(in: m.range, with: "").trimmingCharacters(in: edges))
    }
    static func altitude(in text: String) -> (Span, String)? {
        guard let m = text.firstMatch(of: #/(?i)(?:^|[^\d.,])(\d[.,]?\d{3}|\d{3})\s?m?(?:\s?(?:-|–|—|to|a)\s?(\d[.,]?\d{3}|\d{3}))?\s?(?:m\.?\s?a\.?\s?s\.?\s?l\.?|m\.?\s?s\.?\s?n\.?\s?m\.?|meters|metres|metros|m)(?![a-z])/#) else { return nil }
        func metres(_ s: Substring) -> Double? { Double(s.filter(\.isNumber)).flatMap { (300...3200).contains($0) ? $0 : nil } }
        guard let low = metres(m.1) else { return nil }
        return (Span(low, m.2.flatMap(metres) ?? low), text.replacingCharacters(in: m.range, with: "").trimmingCharacters(in: edges))
    }
    /// A date that can be read in one way only, and that a roast can have: not after today, and not years ago.
    static func day(in text: String, today: Day) -> Day? {
        func check(_ y: Int, _ m: Int, _ d: Int) -> Day? {
            let year = y < 100 ? 2000 + y : y
            guard let day = Day("\(year)-\(m < 10 ? "0" : "")\(m)-\(d < 10 ? "0" : "")\(d)"), day <= today, year >= today.year - 3 else { return nil }
            return day
        }
        if let m = text.firstMatch(of: #/(\d{4})[-./](\d{1,2})[-./](\d{1,2})/#) { return check(Int(m.1)!, Int(m.2)!, Int(m.3)!) }
        if let m = text.firstMatch(of: #/(\d{1,2})([-./])(\d{1,2})[-./](\d{4}|\d{2})(?!\d)/#) {
            let a = Int(m.1)!, b = Int(m.3)!, y = Int(m.4)!
            if m.2 == "." || a > 12 || a == b { return check(y, b, a) }
            if b > 12 { return check(y, a, b) }
            // 03/04 is march in one country and april in another. If one of them is still to come, it's the other.
            let one = check(y, b, a), two = check(y, a, b)
            return one != nil && two != nil ? nil : one ?? two
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let meses = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        func month(_ s: Substring) -> Int? { let m = String(s.lowercased().prefix(3)); return (months.firstIndex(of: m) ?? meses.firstIndex(of: m) ?? (m == "set" ? 8 : nil)).map { $0 + 1 } }
        if let m = text.firstMatch(of: #/(\d{1,2})(?:st|nd|rd|th)?[\s.\-/]+(?:de\s+)?([A-Za-z]{3,10})[\s.,\-/]+(?:del?\s+)?(\d{4}|\d{2})(?!\d)/#), let mm = month(m.2) { return check(Int(m.3)!, mm, Int(m.1)!) }
        if let m = text.firstMatch(of: #/([A-Za-z]{3,9})[\s.\-/]+(\d{1,2})(?:st|nd|rd|th)?[\s.,\-/]+(\d{4}|\d{2})(?!\d)/#), let mm = month(m.1) { return check(Int(m.3)!, mm, Int(m.2)!) }
        return nil
    }

    // MARK: Words

    private static let edges = CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: ":|-–—•·*,;/"))
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).trimmingCharacters(in: edges) }
    private static func words(_ s: String) -> [String] { plain(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static func parts(_ s: String) -> [String] { s.split { ",;|•·/+&".contains($0) }.map { $0.trimmingCharacters(in: edges) }.filter { !$0.isEmpty } }

    private static let roasterWords: Set = ["roasters", "roaster", "roastery", "roasting", "rosteri", "rosterei", "torrefaction", "tostadores", "tostaduria", "tostadora", "tostadoria"]
    private static let processes: Set = ["washed", "natural", "honey", "anaerobic", "carbonic", "maceration", "fermentation", "fermented", "hulled", "pulped", "thermal", "lavado", "lavada", "semilavado", "anaerobico", "anaerobica", "anaerobio", "carbonica", "maceracion", "fermentacion", "fermentado", "fermentada", "despulpado", "enmielado", "termico", "decaf", "decaffeinated", "descafeinado"]
    private static let varieties = ["caturra", "catuai", "bourbon", "typica", "gesha", "geisha", "pacamara", "maragogype", "maragogipe", "castillo", "sidra", "wush wush", "heirloom", "landrace", "74110", "74112", "74158", "74165", "kurume", "dega", "sl28", "sl34", "sl-28", "sl-34", "ruiru", "batian", "catimor", "sarchimor", "mundo novo", "pacas", "villa sarchi", "villalobos", "java", "laurina", "chiroso", "pink bourbon", "papayo", "mokka", "tabi", "sudan rume", "parainema", "marsellesa", "obata", "icatu", "acaia", "arara", "jember", "s795", "jackson", "mibirizi", "ombligon", "aji"]
    private static let countries: Set = ["etiopia", "kenia", "ruanda", "camerun", "republica dominicana", "tailandia", "papua nueva guinea", "filipinas", "republica democratica del congo", "ethiopia", "kenya", "rwanda", "burundi", "uganda", "tanzania", "congo", "dr congo", "malawi", "zambia", "zimbabwe", "cameroon", "yemen", "colombia", "brazil", "brasil", "peru", "ecuador", "bolivia", "venezuela", "guatemala", "honduras", "el salvador", "nicaragua", "costa rica", "panama", "mexico", "jamaica", "dominican republic", "haiti", "cuba", "puerto rico", "indonesia", "papua new guinea", "timor-leste", "east timor", "vietnam", "thailand", "laos", "myanmar", "china", "india", "philippines", "taiwan", "nepal", "hawaii", "australia"]
}
