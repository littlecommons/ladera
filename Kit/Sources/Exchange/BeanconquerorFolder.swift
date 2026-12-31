import Foundation
import Model

/// The folder Beanconqueror keeps on the phone, compressed. Its export holds the lists, and the graphs and photos lie
/// beside it. The export alone has neither.
struct BeanconquerorFolder: Sendable {
    /// Holds the graphs and photos.
    let zip: Zip.Archive
    /// Holds the lists. The same one, or a zip inside it.
    let lists: Zip.Archive
    let main: String
    /// The folder the graphs and photos lie in, with its slash.
    private let base: String

    /// Nil when it is something else.
    init?(_ zip: Zip.Archive) throws {
        func shortest(_ fits: (Substring) -> Bool) -> String? { zip.names.filter { fits($0.split(separator: "/").last ?? "") }.min { ($0.count, $0) < ($1.count, $1) } }
        let plain = shortest { $0 == "Beanconqueror.json" }
        self.zip = zip
        // A list lying in the folder itself is what an old version left there. The zip beside it is newer.
        if let inner = shortest({ $0 == "Beanconqueror.zip" }) ?? (plain == nil ? shortest { $0.hasPrefix("Beanconqueror_") && $0.hasSuffix(".zip") } : nil) {
            do {
                let lists = try zip.file(inner).map(Zip.Archive.init)
                if let lists, let main = Self.main(in: lists) { self.lists = lists; self.main = main; base = Self.folder(of: inner); return }
            } catch { if plain == nil { throw error } }
        }
        guard let plain else { return nil }
        lists = zip; main = plain; base = Self.folder(of: plain)
    }
    private static func main(in zip: Zip.Archive) -> String? { zip.names.filter { $0.split(separator: "/").last == "Beanconqueror.json" }.min { $0.count < $1.count } }
    private static func folder(of name: String) -> String { name.lastIndex(of: "/").map { String(name[...$0]) } ?? "" }

    /// Long lists go on in files of their own, and without those brews would be lost silently.
    func whole(_ v: JSONValue) throws -> JSONValue {
        var v = v
        let folder = Self.folder(of: main)
        for (key, file) in [("BREWS", "Brews"), ("BEANS", "Beans")] {
            var all = v[key]?.list ?? [], i = 1
            while let more = try lists.file("\(folder)Beanconqueror_\(file)_\(i).json") { all += try JSONValue(data: more).list ?? []; i += 1 }
            v[key] = .array(all)
        }
        return v
    }

    /// Where a file is that an item names, or nil when it isn't here.
    func place(of path: String) -> String? {
        let path = path.split(separator: "/", omittingEmptySubsequences: true).joined(separator: "/")
        guard !path.isEmpty else { return nil }
        return zip.contains(base + path) ? base + path : zip.names.first { $0.hasSuffix("/\(path)") }
    }

    // MARK: Graphs

    /// The readings in a graph file. Only what the scale and the sensor said is taken. The flow in it was worked out
    /// by Beanconqueror, and here it comes from the weights like everywhere else.
    static func recording(_ data: Data) -> (recording: Recording, hasMore: Bool)? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func rows(_ key: String) -> [[String: Any]] { (top[key] as? [Any])?.compactMap { $0 as? [String: Any] } ?? [] }
        func number(_ v: Any?) -> Double? { ((v as? NSNumber)?.doubleValue ?? (v as? String).flatMap { Double($0) }).flatMap { $0.isFinite ? $0 : nil } }
        func read(_ key: String, _ value: String, _ sane: ClosedRange<Double>) -> [Row] {
            rows(key).compactMap { r in number(r[value]).flatMap { sane.contains($0) ? Row(clock: clock(r["timestamp"] as? String), timer: number(r["brew_time"]), value: $0) : nil } }
        }
        var weight = read("weight", "actual_weight", -20_000...20_000), pressure = read("pressureFlow", "actual_pressure", -5...100)
        guard weight.count + pressure.count > 1, weight.count + pressure.count < 200_000, let start = line(up: &weight, &pressure) else { return nil }
        var out = Recording()
        func at(_ r: Row) -> Double { ((r.clock! - start) * 1000).rounded() / 1000 }
        out.weight = weight.map { .init(t: at($0), grams: $0.value) }
        out.pressure = pressure.map { .init(t: at($0), bar: $0.value) }
        return (out, ["temperatureFlow", "waterDispensed"].contains { !rows($0).isEmpty } || (top["customMetrics"] as? [String: Any])?.isEmpty == false)
    }

    private struct Row { var clock, timer: Double?; var value: Double }

    /// Puts both lists on one clock and says when the timer was started. The time of day of each reading is exact. The
    /// timer beside it is only right to the second, because what stands after its dot is a count and not a part of one.
    private static func line(up weight: inout [Row], _ pressure: inout [Row]) -> Double? {
        let all = weight + pressure
        guard all.allSatisfy({ $0.clock != nil }), Set(all.map(\.clock)).count > 1 else {
            // Without the time of day the timer is all there is.
            func timed(_ rows: [Row]) -> [Row] { rows.compactMap { r in r.timer.map { Row(clock: $0, timer: $0, value: r.value) } } }
            weight = inOrder(timed(weight)); pressure = inOrder(timed(pressure))
            return Set((weight + pressure).map(\.clock)).count > 1 ? 0 : nil
        }
        // A brew over midnight goes on after 24:00.
        let first = [weight.first, pressure.first].compactMap { $0?.clock }, hours = 3600.0
        guard let early = first.min(), let late = first.max() else { return nil }
        let begin = late - early > 12 * hours ? late : early
        func unrolled(_ rows: [Row]) -> [Row] { rows.map { var r = $0; if r.clock! < begin - 12 * hours { r.clock! += 24 * hours }; return r } }
        weight = inOrder(unrolled(weight)); pressure = inOrder(unrolled(pressure))
        let rows = weight + pressure
        // The timer shows whole seconds that have passed, so the start is the earliest moment that fits all of them.
        return rows.map { $0.clock! - max(($0.timer ?? 0).rounded(.down), 0) }.min()
    }

    /// A reading that is older than the one before it came late and would draw a line backwards.
    private static func inOrder(_ rows: [Row]) -> [Row] {
        var out: [Row] = []
        for r in rows where out.isEmpty || r.clock! > out[out.count - 1].clock! { out.append(r) }
        return out
    }

    /// "09:12:33.480" as seconds since midnight.
    static func clock(_ s: String?) -> Double? {
        guard let parts = s?.split(separator: ":"), parts.count == 3, let h = Int(parts[0]), let m = Int(parts[1]), let s = Double(parts[2]), (0..<24).contains(h), (0..<60).contains(m), (0..<61).contains(s) else { return nil }
        return Double(h * 3600 + m * 60) + s
    }
}
