// Weight decoding started from dot remote (ScaleCore/BookooScale.swift), MIT, © may-blackberryn.
// Protocols: https://github.com/BooKooCode/OpenSource (MIT), Ultra document of 8 December 2026.
// None of it has been tried here with a real BOOKOO device yet.
import Foundation

func xor(_ bytes: some Sequence<UInt8>) -> UInt8 { bytes.reduce(0, ^) }

public struct BookooScaleAdapter: DeviceAdapter {
    public private(set) var rejected = 0
    public private(set) var firmware: Firmware?
    let isUltra: Bool
    private var buffer: [UInt8] = []
    private var timer = TimerWatcher()
    private static let length = 20
    private static let types: Set<UInt8> = [0x0B, 0x0C, 0x0D, 0x0F]

    public init(isUltra: Bool) { self.isUltra = isUltra }

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [Reading] {
        buffer += data
        var readings: [Reading] = []
        while buffer.count >= 2 {
            guard buffer[0] == 0x03, Self.types.contains(buffer[1]) else { buffer.removeFirst(); continue }
            guard buffer.count >= Self.length else { break }
            let packet = Array(buffer.prefix(Self.length))
            guard xor(packet) == 0 else { rejected += 1; buffer.removeFirst(); continue }
            buffer.removeFirst(Self.length)
            readings += decode(packet, at: time)
        }
        return readings
    }

    private func wide(_ p: [UInt8], _ i: Int) -> Double { Double(Int(p[i]) << 16 | Int(p[i + 1]) << 8 | Int(p[i + 2])) }
    private func short(_ p: [UInt8], _ i: Int) -> Double { Double(Int(p[i]) << 8 | Int(p[i + 1])) }
    private func sign(_ byte: UInt8) -> Double { byte == UInt8(ascii: "-") ? -1 : 1 }

    private mutating func decode(_ p: [UInt8], at time: TimeInterval) -> [Reading] {
        switch p[1] {
        case 0x0B:
            // Always grams: the unit byte only says what the scale shows.
            let seconds = wide(p, 2) / 1000
            var readings: [Reading] = []
            if p[13] <= 100 { readings.append(.battery(percent: Int(p[13]))) }
            if let state = timer.observe(seconds, at: time) { readings.append(.timer(state)) }
            readings.append(.weight(grams: sign(p[6]) * wide(p, 7) / 100, flow: sign(p[10]) * short(p, 11) / 100, deviceTime: seconds))
            return readings
        case 0x0C:
            let version = Firmware(bookoo: UInt16(p[2]) << 8 | UInt16(p[3]))
            firmware = version
            return [.firmware(version)]
        case 0x0D:
            guard let state = AutomaticEvent.State(rawValue: p[2]) else { return [] }
            return [.automatic(AutomaticEvent(state: state, deviceTime: wide(p, 3) / 1000, grams: sign(p[6]) * wide(p, 7) / 100,
                                              result: sign(p[10]) * short(p, 11) / 100))]
        default: return []
        }
    }

    /// Only the Ultra documents asking for its version (3.0.4 and later). Older ones don't answer.
    public var questions: [Data] { isUltra ? [Self.packet(0x0A)] : [] }

    public func data(for command: Command) -> Data? {
        switch command {
        // The same bytes on every documented version. What differs is when the scale obeys them, so the app
        // watches the readings for the effect and never assumes it.
        case .tare: Self.packet(0x01)
        case .startTimer: Self.packet(0x04)
        case .pauseTimer: Self.packet(0x05)
        case .resetTimer: Self.packet(0x06)
        case .tareAndStart: Self.packet(0x07)
        case .startExtraction, .stopExtraction: nil
        }
    }

    /// The automatic stop condition has two formats that must not be mixed: before firmware 4 the condition comes
    /// first, from 4.0.0 the mode does. Without a known version there is no safe choice, so there is no packet.
    public func automaticStop(whenServerIsLifted: Bool, forRatioMode: Bool) -> Data? {
        guard isUltra, let new = firmware?.isAtLeast(4, 0, 0) else { return nil }
        if new { return Self.packet(0x0B, forRatioMode ? 2 : 1, whenServerIsLifted ? 2 : 0) }
        // 3.2.x betas are documented with neither format.
        guard firmware?.isAtLeast(3, 1, 3) == false else { return nil }
        return Self.packet(0x0B, whenServerIsLifted ? 1 : 0, 0)
    }

    static func packet(_ action: UInt8, _ a: UInt8 = 0, _ b: UInt8 = 0) -> Data {
        let bytes: [UInt8] = [0x03, 0x0A, action, a, b]
        return Data(bytes + [xor(bytes)])
    }
}

/// Pressure packets have no checksum: the last byte is documented as zero. Only their fixed shape and a
/// believable range can be checked.
public struct BookooPressureAdapter: DeviceAdapter {
    public private(set) var rejected = 0
    private var buffer: [UInt8] = []
    static let header: [UInt8] = [0x02, 0x1B]
    private static let length = 10
    /// Bar. No espresso maker this app is for goes near it.
    static let highest = 25.0

    public init() {}

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [Reading] {
        buffer += data
        var readings: [Reading] = []
        while buffer.count >= 2 {
            guard buffer[0] == Self.header[0], buffer[1] == Self.header[1] else { buffer.removeFirst(); continue }
            guard buffer.count >= Self.length else { break }
            let p = Array(buffer.prefix(Self.length))
            let bar = Double(Int(p[4]) << 8 | Int(p[5])) / 100
            guard bar <= Self.highest, p[6] <= 100 else { rejected += 1; buffer.removeFirst(); continue }
            buffer.removeFirst(Self.length)
            readings += [.battery(percent: Int(p[6])), .pressure(bar: bar)]
        }
        return readings
    }

    public var questions: [Data] { [] }

    public func data(for command: Command) -> Data? {
        switch command {
        case .startExtraction: Data([0x02, 0x0C, 0x01, 0, 0, 0, 0x0F])
        case .stopExtraction: Data([0x02, 0x0C, 0x00, 0, 0, 0, 0x0E])
        default: nil
        }
    }
}

/// Works out whether a timer runs from the values it shows. From dot remote (ScaleCore/StreamingScale.swift).
struct TimerWatcher: Sendable {
    private var value: Double?
    private var changedAt: TimeInterval = 0
    private(set) var state: TimerState?

    mutating func observe(_ seconds: Double, at time: TimeInterval) -> TimerState? {
        defer { value = seconds }
        let before = state
        guard let value else { changedAt = time; return nil }
        if seconds > value { changedAt = time; state = .running }
        else if seconds < value { changedAt = time; if seconds < 1 { state = .reset } }
        else if time - changedAt >= 1.2 { state = seconds < 1 ? .reset : .paused }
        return state == before ? nil : state
    }
}
