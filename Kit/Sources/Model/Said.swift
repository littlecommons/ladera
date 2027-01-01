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
    public init(code: String, locale: Locale, table: [String: String] = [:]) { self.code = code; self.locale = locale; self.table = table }

    public static let english = Tongue(code: "en", locale: Locale(identifier: "en_US_POSIX"))
    /// What the app's own folder brings along.
    static let own: Tongue = {
        guard Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "es") != nil else { return english }
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let table = code == "en" ? [:] : Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: code).flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
        return Tongue(code: code, locale: .current, table: table)
    }()
    @TaskLocal public static var chosen: Tongue?
    public static var now: Tongue { chosen ?? own }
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
public func tr(choice: String) -> String { Tongue.now.table[choice] ?? choice }
