// Copied from dot remote (ScaleCore/ScaleProtocol.swift), MIT, © may-blackberryn.
// Checked there against recordings from a real Timemore DOT (TES017), firmware v1.0.4.
// Protocol: https://github.com/TIMEMORE-COFFEE/open-scale-protocol (CC BY 4.0).
// Left out here: names, units and any command this app never sends.

import Foundation

public enum PacketError: Error, Equatable, Sendable {
    case invalidHeader
    case invalidLength
    case invalidOpcode
    case checksum(expected: UInt16, received: UInt16)
    case invalidPayload
}

public enum PacketIntegrity: String, Sendable {
    case verified
    case unavailable
}

public struct ScaleFrame: Equatable, Sendable {
    public let opcode: UInt8
    public let command: UInt8
    public let payload: [UInt8]
    public let integrity: PacketIntegrity
}

public enum WeightUnit: UInt8, Sendable {
    case grams = 0
    case ounces = 1
}

public enum ScaleTimerState: UInt8, Sendable {
    case running = 1
    case paused = 2
    case reset = 3
}

public struct ScaleMeasurement: Equatable, Sendable {
    public let weightCounts: Int32
    public let flowCounts: Int16
    public let elapsedSeconds: UInt16
    public let overloaded: Bool
}

public enum ScaleEvent: Equatable, Sendable {
    case measurement(ScaleMeasurement)
    case battery(percent: UInt8, bars: UInt8)
    case unit(WeightUnit)
    case timer(ScaleTimerState)
    case deviceName(String)
    case acknowledgement(command: UInt8, succeeded: Bool)
    case unsupported(opcode: UInt8, command: UInt8)
}

public enum StateQuery: UInt8, CaseIterable, Sendable {
    case timer = 0x02
    case battery = 0x05
    case unit = 0x06
    case name = 0x0C
}

public enum ScaleControl: String, CaseIterable, Sendable {
    case tare, start, pause, reset
}

/// Outbound packets are typed state queries or named controls.
/// There is no raw opcode or command-byte initializer.
public enum ScaleRequest: Equatable, Sendable {
    case read(StateQuery)
    case control(ScaleControl)

    public var opcode: UInt8 {
        switch self {
        case .read: 2
        case .control: 3
        }
    }

    public var command: UInt8 {
        switch self {
        case .read(let query): query.rawValue
        case .control(.tare): 0x0D
        case .control: 0x02
        }
    }

    public var data: Data {
        let payload: [UInt8] = switch self {
        case .control(.start): [1]
        case .control(.pause): [2]
        case .control(.reset): [3]
        default: []
        }
        var bytes: [UInt8] = [0xA5, 0x5A, opcode, command, 0, UInt8(payload.count)]
        bytes += payload
        let crc = ScaleProtocol.crc16(bytes)
        bytes += [UInt8(crc >> 8), UInt8(truncatingIfNeeded: crc)]
        return Data(bytes)
    }

    public func matches(_ frame: ScaleFrame) -> Bool {
        frame.opcode == opcode && frame.command == command
    }
}

public enum ScaleProtocol {
    public static func crc16(_ bytes: some Sequence<UInt8>) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                crc = crc & 1 == 1 ? (crc >> 1) ^ 0xA001 : crc >> 1
            }
        }
        return crc
    }

    public static func parse(_ bytes: [UInt8], allowZeroCRC: Bool = false) throws(PacketError) -> ScaleFrame {
        guard bytes.count >= 8, bytes[0] == 0xA5, bytes[1] == 0x5A else {
            throw .invalidHeader
        }
        let length = Int(bytes[4]) << 8 | Int(bytes[5])
        guard bytes.count == length + 8, length <= 256 else { throw .invalidLength }
        guard (1...3).contains(bytes[2]) else { throw .invalidOpcode }
        let expected = crc16(bytes.dropLast(2))
        let actual = UInt16(bytes[bytes.count - 2]) << 8 | UInt16(bytes[bytes.count - 1])
        let reserved = allowZeroCRC && actual == 0 && expected != actual
        guard expected == actual || reserved else { throw .checksum(expected: expected, received: actual) }
        return ScaleFrame(opcode: bytes[2], command: bytes[3], payload: Array(bytes[6..<(6 + length)]),
                          integrity: reserved ? .unavailable : .verified)
    }

    public static func decode(_ frame: ScaleFrame) throws(PacketError) -> ScaleEvent {
        let p = frame.payload
        if frame.opcode == 3 {
            guard p.count == 1, p[0] <= 1 else { throw .invalidPayload }
            return .acknowledgement(command: frame.command, succeeded: p[0] == 1)
        }
        switch frame.command {
        case 1 where frame.opcode == 1:
            guard p.count == 9 else { throw .invalidPayload }
            let unsignedWeight = UInt32(p[0]) << 24 | UInt32(p[1]) << 16 | UInt32(p[2]) << 8 | UInt32(p[3])
            let flow = Int16(bitPattern: UInt16(p[4]) << 8 | UInt16(p[5]))
            let seconds = UInt16(p[6]) << 8 | UInt16(p[7])
            guard (0...999).contains(flow), seconds <= 3599, p[8] <= 1 else { throw .invalidPayload }
            return .measurement(ScaleMeasurement(weightCounts: Int32(bitPattern: unsignedWeight), flowCounts: flow,
                                            elapsedSeconds: seconds, overloaded: p[8] == 1))
        case 2:
            guard p.count == 1, let state = ScaleTimerState(rawValue: p[0]) else { throw .invalidPayload }
            return .timer(state)
        case 5:
            guard p.count == 2, p[1] <= 100 else { throw .invalidPayload }
            return .battery(percent: p[1], bars: p[0])
        case 6:
            guard p.count == 1, let unit = WeightUnit(rawValue: p[0]) else { throw .invalidPayload }
            return .unit(unit)
        case 0x0C where frame.opcode == 2:
            guard let name = String(bytes: p, encoding: .utf8), !name.isEmpty else { throw .invalidPayload }
            return .deviceName(name)
        default:
            return .unsupported(opcode: frame.opcode, command: frame.command)
        }
    }
}

/// Bounded stream parser for fragmented and coalesced BLE notifications.
public struct PacketStream: Sendable {
    public var allowZeroCRC: Bool
    public private(set) var rejectedPackets = 0
    public private(set) var lastError: PacketError?
    private var buffer: [UInt8] = []

    public init(allowZeroCRC: Bool = false) {
        self.allowZeroCRC = allowZeroCRC
    }

    public mutating func receive(_ data: Data) -> [ScaleFrame] {
        buffer.append(contentsOf: data)
        var frames: [ScaleFrame] = []
        while !buffer.isEmpty {
            guard let start = headerIndex(from: 0) else {
                buffer = buffer.last == 0xA5 ? [0xA5] : []
                break
            }
            if start > 0 { buffer.removeFirst(start) }
            guard buffer.count >= 6 else { break }
            let opcode = buffer[2], command = buffer[3]
            let length = Int(buffer[4]) << 8 | Int(buffer[5])
            let fixedLength = opcode == 3 ? 1 : [UInt8(1): 9, 2: 1, 5: 2, 6: 1][command]
            guard (1...3).contains(opcode), length <= 256,
                  fixedLength == nil || fixedLength == length else {
                reject(.invalidLength)
                buffer.removeFirst()
                continue
            }
            let total = length + 8
            guard buffer.count >= total else {
                // Only a fully CRC-verified later frame can supersede an
                // incomplete frame; a header inside valid payload is harmless.
                if let later = completeVerifiedFrameAfterPrefix() {
                    reject(.invalidLength)
                    buffer.removeFirst(later)
                    continue
                }
                break
            }
            do {
                let frame = try ScaleProtocol.parse(Array(buffer.prefix(total)), allowZeroCRC: allowZeroCRC)
                frames.append(frame)
                buffer.removeFirst(total)
            } catch {
                reject(error)
                buffer.removeFirst()
            }
        }
        return frames
    }

    private func headerIndex(from offset: Int) -> Int? {
        guard buffer.count >= offset + 2 else { return nil }
        return (offset..<(buffer.count - 1)).first { buffer[$0] == 0xA5 && buffer[$0 + 1] == 0x5A }
    }

    private func completeVerifiedFrameAfterPrefix() -> Int? {
        var offset = 2
        while let next = headerIndex(from: offset), buffer.count >= next + 8 {
            let count = 8 + (Int(buffer[next + 4]) << 8 | Int(buffer[next + 5]))
            if count <= 264, buffer.count >= next + count,
               (try? ScaleProtocol.parse(Array(buffer[next..<(next + count)]))) != nil { return next }
            offset = next + 2
        }
        return nil
    }

    private mutating func reject(_ error: PacketError) {
        rejectedPackets += 1
        lastError = error
    }
}
