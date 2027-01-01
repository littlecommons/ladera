import Foundation
import Model

/// A whole copy of everything as one file, the same kind that "share everything" makes and that an import reads.
/// It is written piece by piece, so hundreds of pictures never have to be in memory together.
public enum Backup {
    /// A copy this app wrote, by the name it has in the person's folder.
    public struct Made: Codable, Hashable, Sendable {
        public var name: String, at: Date, size, items: Int
        public init(name: String, at: Date, size: Int, items: Int) { self.name = name; self.at = at; self.size = size; self.items = items }
    }
    public static let kept = 3
    /// From here on once a day is enough, because each copy is sent to the cloud whole.
    static let large = 50_000_000

    /// - Parameters:
    ///   - links: the person's links with their secret keys.
    ///   - recording: the readings of a brew as they are stored.
    ///   - picture: a picture as it is stored.
    public static func write(_ parcel: Parcel, links: [MyLink] = [], to url: URL, on date: Date = .now, recording: (UUID) async throws -> Data?, picture: (UUID) async throws -> Data?) async throws {
        var zip = try Zip.Writer(url), files: [UUID: String] = [:], missing = 0
        for id in Set(parcel.pictureIDs).sorted(by: { $0.uuidString < $1.uuidString }) {
            try Task.checkCancellation()
            guard let data = try await picture(id) else { missing += 1; continue }
            files[id] = Exporter.path(id, data); try zip.add(files[id]!, data)
        }
        var top = try Exporter.document(Parcel(), readings: .all, picturesInside: true, on: date)
        if missing > 0 { top["picturesLeftOut"] = .number(Double(missing)) }
        if !links.isEmpty { top[MyLink.field] = try MyLink.json(links) }
        var text = try top.data(); text.removeLast()
        for kind in ItemKind.allCases where !parcel[kind].isEmpty {
            text += Data(",\"\(kind.plural)\":[".utf8)
            for (i, item) in parcel[kind].enumerated() {
                try Task.checkCancellation()
                var value = try Parcel.json(item)
                if let shown = value["pictures"]?.list {
                    value["pictures"] = .array(shown.map { p in var p = p; if let file = p["id"]?.text.flatMap(UUID.init(uuidString:)).flatMap({ files[$0] }) { p["file"] = .string(file) }; return p })
                }
                if i > 0 { text += Data(",".utf8) }
                var one = try value.data()
                // The readings go in just as they are stored. Taking them apart first would need far more memory and time.
                if kind == .brew, let r = try await recording(item.id) { one.removeLast(); one += Data(",\"recording\":".utf8); one += r; one += Data("}".utf8) }
                text += one
            }
            text += Data("]".utf8)
        }
        text += Data("}".utf8)
        try zip.add("export.json", text)
        try zip.finish()
        // A copy nobody can open would be worse than none.
        let made = try Zip.Archive(Data(contentsOf: url, options: .mappedIfSafe))
        guard try made.file("export.json") == text, made.names.count == files.count + 1 else { throw ZipError.damaged }
    }

    /// Whether anything changed since the last copy, and whether it is time for another.
    public static func isDue(changed: Date?, last: Made?, now: Date = .now) -> Bool {
        guard let last else { return true }
        guard let changed, changed > last.at else { return false }
        return last.size < large || now.timeIntervalSince(last.at) > 20 * 3600 || now < last.at
    }

    /// What to call the next copy, and which older ones can go. One for each day is kept, the last three. A file that this
    /// app didn't write is never replaced, and when suddenly less than half is left, neither is any of the older copies.
    public static func next(_ app: String, on device: String, day: Day, items: Int, made: [Made], there: Set<String>) -> (name: String, old: [String]) {
        let hasShrunk = made.last.map { $0.items >= 10 && items * 2 < $0.items } ?? false
        let base = "\(app) \(device) \(day)"
        var name = "\(base).zip", n = 2
        // Only today's own last one is written over.
        if let last = made.last?.name, last.hasPrefix(base), !hasShrunk { name = last } else {
            let taken = there.union(made.map(\.name))
            while taken.contains(name) { name = "\(base) \(n).zip"; n += 1 }
        }
        let others = made.map(\.name).filter { $0 != name }
        return (name, hasShrunk ? [] : Array(others.dropLast(kept - 1)))
    }
}
