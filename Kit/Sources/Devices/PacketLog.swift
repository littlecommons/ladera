import Foundation

/// Raw Bluetooth packets as they came, for finding out what a device really sends.
public struct PacketLog: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        /// Seconds on the phone's steady clock.
        public var time: TimeInterval
        public var device: String
        public var sent: Bool
        public var bytes: [UInt8]
        public init(time: TimeInterval, device: String, sent: Bool = false, bytes: [UInt8]) { self.time = time; self.device = device; self.sent = sent; self.bytes = bytes }
    }
    public private(set) var entries: [Entry] = []
    public let limit: Int
    public init(limit: Int = 20_000) { self.limit = limit }

    public mutating func add(_ entry: Entry) {
        entries.append(entry)
        if entries.count > limit + limit / 10 { entries.removeFirst(entries.count - limit) }
    }
    public mutating func clear() { entries = [] }

    /// time,device,direction,hex
    public var csv: String {
        "seconds,device,direction,bytes\n" + entries.map { "\(String(format: "%.4f", $0.time)),\(CSVText.quoted($0.device)),\($0.sent ? "to device" : "from device"),\($0.bytes.map { String(format: "%02X", $0) }.joined(separator: " "))" }.joined(separator: "\n") + "\n"
    }

    /// Packets a second over the last few seconds, as measured rather than as promised.
    public func rate(of device: String, over seconds: TimeInterval = 5) -> Double? {
        let mine = entries.suffix(2000).filter { $0.device == device && !$0.sent }
        guard let last = mine.last else { return nil }
        let recent = mine.filter { last.time - $0.time <= seconds }
        guard recent.count > 2, let first = recent.first, last.time > first.time else { return nil }
        return Double(recent.count - 1) / (last.time - first.time)
    }
}

enum CSVText {
    static func quoted(_ s: String) -> String { s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
}
