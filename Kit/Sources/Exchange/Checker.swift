import Foundation
import Model

/// Something to tell the person about a file they are importing.
public struct Issue: Hashable, Sendable {
    public enum Level: Int, Comparable, Sendable { case note, warning, problem; public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue } }
    public var level: Level
    /// Where, such as "recipe 1, step 3, flow".
    public var place: String
    public var text: String
    public init(_ level: Level, _ place: String, _ text: String) { self.level = level; self.place = place; self.text = text }
}

/// Checks a value against the format and tidies what is harmless: "15 g" becomes 15, snake_case becomes camelCase.
/// It never guesses a missing value, and says everything it changed or didn't understand.
struct Checker {
    var issues: [Issue] = []

    private static func plain(_ key: String) -> String { key.lowercased().filter { $0.isLetter || $0.isNumber } }

    mutating func check(_ value: JSONValue, _ shape: Shape, at place: String) -> JSONValue? {
        switch shape {
        case .text:
            switch value {
            case .string(let s): return .string(s)
            case .number(let n): return .string(Self.tidy(n))
            default: return fail(place, tr("should be text, not \(value.kindName)"))
            }
        case .number(let range, let unit): return number(value, range, unit, at: place)
        case .whole(let range):
            guard let v = number(value, range, nil, at: place), case .number(let n) = v else { return nil }
            if n != n.rounded() { return fail(place, tr("should be a whole number, not \(Self.said(n))")) }
            return v
        case .flag:
            switch value {
            case .bool: return value
            case .string(let s) where ["true", "yes"].contains(s.lowercased()): return .bool(true)
            case .string(let s) where ["false", "no"].contains(s.lowercased()): return .bool(false)
            default: return fail(place, tr("should be true or false, not \(value.kindName)"))
            }
        case .day:
            guard let s = value.text else { return fail(place, tr("should be a day such as 2026-12-29")) }
            guard let day = Day(s) else { return fail(place, tr("“\(s)” isn't a day. write it as 2026-12-29")) }
            return .string(day.description)
        case .moment:
            guard let s = value.text, let date = JSON.date(s) else { return fail(place, tr("should be a date and time such as 2026-12-29T18:30:00Z")) }
            return .string(JSON.string(date))
        case .id:
            switch value { case .string: return value; case .number(let n): return .string(Self.tidy(n)); default: return fail(place, tr("should be an id")) }
        case .choice(let all):
            guard let s = value.text else { return fail(place, tr("should be one of: \(all.joined(separator: ", "))")) }
            if let match = all.first(where: { Self.plain($0) == Self.plain(s) }) { return .string(match) }
            return fail(place, tr("“\(s)” isn't one of: \(all.joined(separator: ", "))"))
        case .list(let inner):
            guard let items = value.list else {
                // A single thing where a list belongs is clear enough.
                if case .object = value { return check(.array([value]), shape, at: place) }
                if case .text = inner, let s = value.text { note(place, tr("read as a list, split at commas")); return .array(s.split(separator: ",").map { .string($0.trimmingCharacters(in: .whitespaces)) }) }
                return fail(place, tr("should be a list, not \(value.kindName)"))
            }
            return .array(items.enumerated().compactMap { i, v in check(v, inner, at: "\(place) \(i + 1)") })
        case .group(let fields): return group(value, fields, at: place)
        }
    }

    private mutating func group(_ value: JSONValue, _ fields: [Field], at place: String) -> JSONValue? {
        // {"grinder": "DF83V"} for a link is clear enough.
        if case .string(let s) = value, fields.contains(where: { $0.key == "name" && $0.required }), fields.count == 2 { return .object(["name": .string(s)]) }
        // A flow or curve written as one number.
        if case .number(let n) = value, fields.first?.key == "target" { return .object(["target": .number(n)]) }
        if case .number(let n) = value, fields.first?.key == "along" { return .object(["along": .string("time"), "points": .array([.object(["at": .number(0), "value": .number(n)])])]) }
        if case .number(let n) = value, fields.first?.key == "low" { return .object(["low": .number(n), "high": .number(n)]) }
        guard case .object(let given) = value else { return fail(place, tr("should be a group of fields, not \(value.kindName)")) }
        if fields.isEmpty { return nil }
        var out: [String: JSONValue] = [:], used: Set<String> = []
        for field in fields {
            let spot = place.isEmpty ? field.key : "\(place), \(field.key)"
            guard let key = given[field.key] != nil ? field.key : given.keys.sorted().first(where: { !used.contains($0) && Self.plain($0) == Self.plain(field.key) }), let v = given[key], v != .null else {
                if given[field.key] != nil { used.insert(field.key) }
                if field.required { issues.append(Issue(.problem, spot, tr("is missing"))) }
                continue
            }
            used.insert(key)
            if let good = check(v, field.shape, at: spot) { out[field.key] = good }
        }
        for key in given.keys.sorted() where !used.contains(key) && given[key] != .null {
            issues.append(Issue(.warning, place.isEmpty ? key : "\(place), \(key)", tr("isn't part of the format and is left out")))
        }
        return .object(out)
    }

    private mutating func number(_ value: JSONValue, _ range: ClosedRange<Double>?, _ unit: String?, at place: String) -> JSONValue? {
        var n: Double
        switch value {
        case .number(let v): n = v
        case .string(let s):
            // A number with its own unit is fine. A different unit is not: 200 °F must never become 200 °C.
            let text = s.trimmingCharacters(in: .whitespaces)
            if unit == "s", let m = text.wholeMatch(of: #/([0-9]{1,3}):([0-5][0-9])/#), let a = Double(m.1), let b = Double(m.2) { note(place, tr("“\(text)” read as \(Self.said(a * 60 + b)) seconds")); return number(.number(a * 60 + b), range, unit, at: place) }
            guard let m = text.wholeMatch(of: #/([-+]?[0-9]+(?:[.,][0-9]+)?)\s*(.*)/#), let v = Double(m.1.replacing(",", with: ".")) else {
                return fail(place, tr("should be a number\(unit.map { tr(" in \($0)") } ?? ""), not “\(text.prefix(40))”"))
            }
            let suffix = String(m.2).lowercased()
            let allowed = unit.map { u in [u.lowercased()] + (["g": ["gr", "grams", "gram"], "s": ["sec", "secs", "seconds", "second"], "°C": ["c", "ºc", "celsius", "degrees c"], "g/s": ["grams per second"], "cm": ["centimeters"], "rpm": [], "bar": ["bars"], "mg/L": ["ppm"], "m": ["masl", "meters"]][u] ?? []) } ?? []
            guard suffix.isEmpty || allowed.contains(suffix) else { return fail(place, tr("“\(text)” should be a number\(unit.map { tr(" in \($0)") } ?? "")")) }
            if !suffix.isEmpty { note(place, tr("“\(text)” read as \(Self.said(v))")) }
            n = v
        default: return fail(place, tr("should be a number, not \(value.kindName)"))
        }
        guard n.isFinite else { return fail(place, tr("isn't a number")) }
        if let range, !range.contains(n) { return fail(place, tr("\(Self.said(n)) is outside \(Self.said(range.lowerBound)) to \(Self.said(range.upperBound))\(unit.map { " \($0)" } ?? "")")) }
        if n == 0 { n = 0 }
        return .number(n)
    }

    /// The same for a person to read.
    private static func said(_ n: Double) -> String { Words.number(n, 6) }
    static func tidy(_ n: Double) -> String { n == n.rounded() && abs(n) < 1e15 ? "\(Int(n))" : "\(n)" }
    private mutating func fail(_ place: String, _ text: String) -> JSONValue? { issues.append(Issue(.problem, place, text)); return nil }
    private mutating func note(_ place: String, _ text: String) { issues.append(Issue(.note, place, text)) }
}
