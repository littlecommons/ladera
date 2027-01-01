import Model
import Foundation

/// JSON as a plain value, so a file can be checked and repaired before it becomes an item.
public enum JSONValue: Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(data: Data) throws {
        var parser = JSONParser(bytes: [UInt8](data))
        self = try parser.whole()
    }

    public func data(pretty: Bool = false) throws -> Data {
        var out: [UInt8] = []
        write(&out, pretty ? 0 : nil)
        return Data(out)
    }

    private func write(_ out: inout [UInt8], _ depth: Int?) {
        func line(_ d: Int?) { if let d { out.append(10); out += repeatElement(32, count: d * 2) } }
        switch self {
        case .null: out += "null".utf8
        case .bool(let b): out += (b ? "true" : "false").utf8
        // Swift writes the shortest text that reads back as exactly the same number.
        case .number(let n): out += (n.isFinite ? n == n.rounded() && abs(n) < 1e15 ? "\(Int(n))" : "\(n)" : "null").utf8
        case .string(let s): Self.write(s, &out)
        case .array(let a):
            if a.isEmpty { out += "[]".utf8; return }
            out.append(91)
            for (i, v) in a.enumerated() { if i > 0 { out.append(44) }; line(depth.map { $0 + 1 }); v.write(&out, depth.map { $0 + 1 }) }
            line(depth); out.append(93)
        case .object(let o):
            if o.isEmpty { out += "{}".utf8; return }
            // Readings are many and small. One to a line keeps files readable.
            let flat = depth == nil || o.count <= 5 && o.values.allSatisfy { if case .number = $0 { true } else { false } }
            let inner = flat ? nil : depth.map { $0 + 1 }
            out.append(123)
            for (i, k) in o.keys.sorted().enumerated() {
                if i > 0 { out.append(44); if flat, depth != nil { out.append(32) } }
                line(inner); Self.write(k, &out); out.append(58); if depth != nil { out.append(32) }
                o[k]!.write(&out, inner)
            }
            if !flat { line(depth) }
            out.append(125)
        }
    }

    private static func write(_ s: String, _ out: inout [UInt8]) {
        out.append(34)
        for b in s.utf8 {
            switch b {
            case 34: out += [92, 34]
            case 92: out += [92, 92]
            case 10: out += [92, 110]
            case 13: out += [92, 114]
            case 9: out += [92, 116]
            case 0..<32: out += String(format: "\\u%04x", b).utf8
            default: out.append(b)
            }
        }
        out.append(34)
    }

    public subscript(key: String) -> JSONValue? {
        get { if case .object(let o) = self { o[key] } else { nil } }
        set { if case .object(var o) = self { o[key] = newValue; self = .object(o) } }
    }
    public var text: String? { if case .string(let s) = self { s } else { nil } }
    public var list: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    public var number: Double? { if case .number(let n) = self { n } else { nil } }

    /// Changes every text in it, however deep.
    func mapText(_ change: (String) -> String) -> JSONValue {
        switch self {
        case .string(let s): .string(change(s))
        case .array(let a): .array(a.map { $0.mapText(change) })
        case .object(let o): .object(o.mapValues { $0.mapText(change) })
        default: self
        }
    }

    var kindName: String {
        switch self { case .null: tr("nothing"); case .bool: tr("yes or no"); case .number: tr("a number"); case .string(let s): tr("the text “\(s.prefix(40))”"); case .array: tr("a list"); case .object: tr("a group of fields") }
    }
}

public struct JSONMistake: Error, Equatable, Sendable {
    public var line: Int
    public var text: String
}

/// Foundation's own reader changes the last digits of some numbers and can't say which line is wrong, so this one is ours.
struct JSONParser {
    let bytes: [UInt8]
    var i = 0
    init(bytes: [UInt8]) { self.bytes = bytes; if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 } }

    func mistake(_ text: String) -> JSONMistake { JSONMistake(line: 1 + bytes[..<min(i, bytes.count)].reduce(0) { $0 + ($1 == 10 ? 1 : 0) }, text: text) }

    mutating func whole() throws -> JSONValue {
        let v = try value(0); space()
        guard i == bytes.count else { throw mistake(tr("there is something after the end")) }
        return v
    }

    private mutating func space() { while i < bytes.count, [32, 10, 13, 9].contains(bytes[i]) { i += 1 } }
    private mutating func take(_ b: UInt8) -> Bool { space(); if i < bytes.count, bytes[i] == b { i += 1; return true }; return false }

    private mutating func value(_ depth: Int) throws -> JSONValue {
        guard depth < 64 else { throw mistake(tr("it is nested too deeply")) }
        space()
        guard i < bytes.count else { throw mistake(tr("it stops too early")) }
        switch bytes[i] {
        case 123:
            i += 1; var o: [String: JSONValue] = [:]
            if take(125) { return .object(o) }
            repeat {
                space()
                guard i < bytes.count, bytes[i] == 34 else { throw mistake(tr("a field name in quotes should be here")) }
                let key = try string()
                guard take(58) else { throw mistake(tr("a colon is missing after “\(key)”")) }
                guard o[key] == nil else { throw mistake(tr("“\(key)” is there twice")) }
                o[key] = try value(depth + 1)
            } while take(44)
            guard take(125) else { throw mistake(tr("a comma or } is missing")) }
            return .object(o)
        case 91:
            i += 1; var a: [JSONValue] = []
            if take(93) { return .array(a) }
            repeat { a.append(try value(depth + 1)) } while take(44)
            guard take(93) else { throw mistake(tr("a comma or ] is missing")) }
            return .array(a)
        case 34: return .string(try string())
        default:
            let start = i
            while i < bytes.count, ![44, 93, 125, 32, 10, 13, 9].contains(bytes[i]) { i += 1 }
            let word = String(decoding: bytes[start..<i], as: UTF8.self)
            switch word {
            case "true": return .bool(true)
            case "false": return .bool(false)
            case "null": return .null
            default:
                // Double also reads words like nan and hex, which JSON doesn't have.
                guard word.utf8.allSatisfy({ (48...57).contains($0) || [43, 45, 46, 69, 101].contains($0) }), let n = Double(word), n.isFinite else { i = start; throw mistake(tr("“\(word.prefix(30))” isn't a value")) }
                return .number(n)
            }
        }
    }

    private mutating func string() throws -> String {
        i += 1
        var out: [UInt8] = []
        func hex(_ at: Int) -> UInt32? { at + 4 <= bytes.count ? UInt32(String(decoding: bytes[at..<(at + 4)], as: UTF8.self), radix: 16) : nil }
        while i < bytes.count {
            let b = bytes[i]
            if b == 34 { i += 1; return String(decoding: out, as: UTF8.self) }
            if b < 32 { throw mistake(tr("a text isn't closed")) }
            if b != 92 { out.append(b); i += 1; continue }
            guard i + 1 < bytes.count else { break }
            i += 2
            switch bytes[i - 1] {
            case 34: out.append(34)
            case 92: out.append(92)
            case 47: out.append(47)
            case 110: out.append(10)
            case 116: out.append(9)
            case 114: out.append(13)
            case 98: out.append(8)
            case 102: out.append(12)
            case 117:
                guard var code = hex(i) else { throw mistake(tr("a \\u is wrong")) }
                i += 4
                if (0xD800..<0xDC00).contains(code), i + 6 <= bytes.count, bytes[i] == 92, bytes[i + 1] == 117, let low = hex(i + 2), (0xDC00..<0xE000).contains(low) { code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00); i += 6 }
                out += String(Unicode.Scalar(code).map(Character.init) ?? "\u{FFFD}").utf8
            default: throw mistake(tr("a backslash is in the wrong place"))
            }
        }
        throw mistake(tr("a text isn't closed"))
    }
}
