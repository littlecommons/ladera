import Foundation

/// DiFluid R2 Extract, a strength (TDS) meter. Written from the maker's published description, `docs/protocolR2.md`
/// in github.com/DiFluid/difluid-sdk-demo (MIT). It is only listened to: the person starts a test on the meter.
///
/// A message is DF DF, function, command, length, data, checksum. The checksum is the last eight bits of the sum of
/// everything before it. Numbers are big-endian, and a strength can be below zero.
public struct DiFluidMeterAdapter: DeviceAdapter {
    public private(set) var rejected = 0
    private var buffer: [UInt8] = []
    /// Read, but the meter hasn't said that the test is over.
    private var held: Reading?
    private var isOver = false, isTold = false

    public init() {}
    public var questions: [Data] { [] }
    public func data(for command: Command) -> Data? { nil }

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [Reading] {
        buffer += data
        var out: [Reading] = []
        while buffer.count >= 2 {
            guard buffer[0] == 0xDF, buffer[1] == 0xDF else { buffer.removeFirst(); continue }
            guard buffer.count >= 5 else { break }
            let length = Int(buffer[4]) + 6
            // Nothing this meter sends is nearly that long, so it isn't a message.
            guard length <= 40 else { rejected += 1; buffer.removeFirst(); continue }
            guard buffer.count >= length else { break }
            let p = Array(buffer.prefix(length))
            guard p.dropLast().reduce(UInt8(0), &+) == p.last else { rejected += 1; buffer.removeFirst(); continue }
            buffer.removeFirst(length)
            out += read(function: p[2], command: p[3], Array(p[5..<(length - 1)]))
        }
        return out
    }

    private mutating func read(function: UInt8, command: UInt8, _ d: [UInt8]) -> [Reading] {
        guard function == 3 else { return [] }
        if command == 0xFE {
            held = nil
            guard d.count >= 2 else { return [.strengthTrouble(.failed)] }
            return [.strengthTrouble(d[0] == 2 && d[1] == 3 ? .noLiquid : d[0] == 2 && d[1] == 4 ? .outOfRange : .failed)]
        }
        guard command != 0xFF, let kind = d.first else { return [] }
        switch kind {
        case 0 where d.count >= 2:
            switch d[1] {
            case 0, 6, 9:
                // The result may come before or after the word that the test is over.
                if isOver { isTold = false }
                isOver = true
                return tell()
            case 4, 7, 11, 12, 1: held = nil; isOver = false; isTold = false; return []
            default: isOver = false; return []
            }
        // In a test of several, only the average counts.
        case 2 where command != 1 && d.count >= 3, 3 where d.count >= 3:
            let percent = Double(Int16(bitPattern: UInt16(d[1]) << 8 | UInt16(d[2]))) / 100
            held = percent < 0 || percent > 30 ? .strengthTrouble(.outOfRange) : .strength(percent: percent)
            return isOver ? tell() : []
        default: return []
        }
    }

    private mutating func tell() -> [Reading] {
        guard let r = held, !isTold else { return [] }
        held = nil; isTold = true
        return [r]
    }
}
