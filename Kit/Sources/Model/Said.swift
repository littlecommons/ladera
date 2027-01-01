import Foundation

/// A text with gaps in it. Its English words are also the name it is looked up by: "pour to %@ g".
public struct Said: ExpressibleByStringInterpolation, Sendable {
    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", gaps: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) { key.reserveCapacity(literalCapacity + 2 * interpolationCount) }
        public mutating func appendLiteral(_ s: String) { key += s }
        public mutating func appendInterpolation<T>(_ v: T) { key += "%@"; gaps.append(String(describing: v)) }
    }
    let key: String, gaps: [String]
    public init(stringLiteral s: String) { key = s; gaps = [] }
    public init(stringInterpolation i: StringInterpolation) { key = i.key; gaps = i.gaps }

    /// Puts what belongs in the gaps there: "%@" one after the other, or "%2$@" where another language wants another order.
    func filled(_ words: String) -> String {
        guard !gaps.isEmpty else { return words }
        var out = "", rest = words[...], next = 0
        while let at = rest.firstIndex(of: "%") {
            out += rest[..<at]; rest = rest[at...]
            if rest.hasPrefix("%@") { if gaps.indices.contains(next) { out += gaps[next] }; next += 1; rest = rest.dropFirst(2) }
            else if let d = rest.dropFirst().first?.wholeNumberValue, rest.dropFirst(2).hasPrefix("$@") { if gaps.indices.contains(d - 1) { out += gaps[d - 1] }; rest = rest.dropFirst(4) }
            else { out += "%"; rest = rest.dropFirst() }
        }
        return out + rest
    }
}

/// The language the app speaks, and how numbers are written in it. It follows the phone, and the person can choose another one
/// for ladera in the Settings app. Outside an app, as in a test, it is English unless someone says otherwise.
public struct Tongue: Sendable {
    public let code: String, locale: Locale
    let table: [String: String]
    public init(code: String, locale: Locale, table: [String: String] = [:]) { 
        self.code = code; self.locale = locale
        // "0.4 g" in the words themselves is written like every other number. A version such as 2.1.2 is none.
        guard !code.hasPrefix("en"), let mark = locale.decimalSeparator, mark != "." else { self.table = table; return }
        self.table = table.mapValues { words in
            guard words.contains(where: \.isNumber) else { return words }
            return words.replacing(/\d+(?:\.\d+)+/) { m in m.0.count { $0 == "." } == 1 ? m.0.replacing(".", with: mark) : m.0 }
        }
    }

    public static let english = Tongue(code: "en", locale: Locale(identifier: "en_US_POSIX"))
    /// What the app's own folder brings along.
    static let own: Tongue = {
        guard Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "es") != nil else { return english }
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let table = code == "en" ? [:] : Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: code).flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
        return Tongue(code: code, locale: .current, table: table)
    }()
    /// The Spanish that comes along, also while the app speaks English. Nil outside an app.
    private static let brought: Tongue? = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "es")
        .flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] }.map { Tongue(code: "es", locale: Locale(identifier: "es"), table: $0) }
    /// Every language the app can speak, to recognize what it wrote itself in another one.
    public static var all: [Tongue] { [english] + (others ?? brought.map { [$0] } ?? []) }
    /// For tests, which have no app around them.
    @TaskLocal public static var others: [Tongue]?
    @TaskLocal public static var chosen: Tongue?
    public static var now: Tongue { chosen ?? own }
    /// The same words with numbers as a spreadsheet expects them in a file with commas between the columns.
    public var withPoints: Tongue { Tongue(code: code, locale: Self.english.locale, table: table) }
    public static var isSpanish: Bool { now.code.hasPrefix("es") }
}

/// Every text a person can see or hear goes through here. `tools/words.py` finds them and says what has no Spanish yet.
/// The second words are for English that is two things in Spanish: `tr("brew", "verb")`.
public func tr(_ s: Said, _ which: StaticString? = nil) -> String {
    let table = Tongue.now.table
    if table.isEmpty { return s.filled(s.key) }
    return s.filled(table[which.map { "\(s.key) (\($0))" } ?? s.key] ?? s.key)
}

/// The word for one of the format's choices, which stays English in files: `tr(choice: kind.rawValue)`.
public func tr(choice: String) -> String { Tongue.now.table["\(choice) (choice)"] ?? choice }

public extension String {
    /// A setting of a grinder or feeder is text, because dials differ. When it is nothing but a number it is kept with a point,
    /// so a file says the same everywhere, and shown the way the person writes numbers.
    var shownSetting: String { wholeMatch(of: /(\d+)[.,](\d*)/).map { "\($0.1)\(Tongue.now.locale.decimalSeparator ?? ".")\($0.2)" } ?? self }
    var keptSetting: String { wholeMatch(of: /(\d+),(\d*)/).map { "\($0.1).\($0.2)" } ?? self }
}
