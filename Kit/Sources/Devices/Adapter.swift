import Foundation

/// What a device said, already decoded. Grams, bar and seconds only.
public enum Reading: Equatable, Sendable {
    /// Flow is the scale's own figure. Device time is the scale's own timer, in seconds.
    case weight(grams: Double, flow: Double?, deviceTime: Double?)
    case pressure(bar: Double)
    /// Dissolved coffee, from a meter, once its test is over.
    case strength(percent: Double)
    case strengthTrouble(StrengthTrouble)
    case overloaded
    case battery(percent: Int)
    case firmware(Firmware)
    case timer(TimerState)
    case automatic(AutomaticEvent)
    case acknowledged(command: UInt8, succeeded: Bool)
    /// The scale is set to a unit this app doesn't read weights in.
    case wrongUnit
}

public enum StrengthTrouble: String, Sendable { case noLiquid, outOfRange, failed }

public enum TimerState: String, Sendable { case running, paused, reset }

/// BOOKOO Ultra, firmware 4 and later (and 3.2.4 beta).
public struct AutomaticEvent: Equatable, Sendable {
    public enum State: UInt8, Sendable { case stopped, started, ready, exitReady, exitDone }
    public var state: State
    public var deviceTime, grams, result: Double
}

/// A version as the device gave it. Compared only when it could be read as numbers.
public struct Firmware: Equatable, Sendable {
    public var raw: String
    public var parts: [Int]?

    public init(text: String) {
        raw = text
        let numbers = text.drop { !$0.isNumber }.split(separator: ".").map { Int($0) }
        parts = numbers.count >= 2 && numbers.allSatisfy { $0 != nil } ? numbers.compactMap { $0 } : nil
    }

    /// BOOKOO sends one 16-bit number and doesn't publish how it maps to "4.0.3". Three decimal digits is the
    /// likely reading, so 403 is taken as 4.0.3. Anything else stays unknown and nothing is assumed from it.
    public init(bookoo number: UInt16) {
        if (100...999).contains(number) {
            let n = Int(number)
            parts = [n / 100, n / 10 % 10, n % 10]
            raw = "\(n / 100).\(n / 10 % 10).\(n % 10)"
        } else { raw = "0x" + String(number, radix: 16, uppercase: true); parts = nil }
    }

    public func isAtLeast(_ other: Int...) -> Bool? { parts.map { !$0.lexicographicallyPrecedes(other) } }
}

public enum Command: String, CaseIterable, Sendable { case tare, startTimer, pauseTimer, resetTimer, tareAndStart, startExtraction, stopExtraction }

public struct GATT: Equatable, Sendable {
    public var service, readings: String
    /// Nil when the device is only listened to.
    public var commands: String?
}

public enum DeviceModel: String, CaseIterable, Sendable {
    case timemoreDot, bookooUltra, bookooMini, bookooEspressoMonitor, difluidR2

    public var gatt: GATT {
        switch self {
        case .timemoreDot: GATT(service: "FFF0", readings: "FFF1", commands: "FFF2")
        case .bookooUltra, .bookooMini: GATT(service: "0FFE", readings: "FF11", commands: "FF12")
        case .bookooEspressoMonitor: GATT(service: "0FFF", readings: "FF02", commands: "FF01")
        case .difluidR2: GATT(service: "00FF", readings: "AA01")
        }
    }
    public var name: String {
        switch self {
        case .timemoreDot: "Timemore Black Mirror DOT"
        case .bookooUltra: "BOOKOO Themis Ultra"
        case .bookooMini: "BOOKOO Themis Mini"
        case .bookooEspressoMonitor: "BOOKOO Espresso Monitor"
        case .difluidR2: "DiFluid R2 Extract"
        }
    }
    public var measuresPressure: Bool { self == .bookooEspressoMonitor }
    public var measuresStrength: Bool { self == .difluidR2 }
    public var weighs: Bool { !measuresPressure && !measuresStrength }

    /// Works out what a device is from what it advertises, or nil for anything else. BOOKOO's documents don't
    /// give the advertised names, so the service decides and the name only helps to tell the two scales apart.
    public static func recognize(name: String?, services: [String]) -> DeviceModel? {
        let name = (name ?? "").uppercased(), services = services.map { $0.uppercased() }
        if name.hasPrefix("BOOKOO_EM") || services.contains("0FFF") { return .bookooEspressoMonitor }
        if name.hasPrefix("BOOKOO_SC") || services.contains("0FFE") { return name.contains("MINI") ? .bookooMini : .bookooUltra }
        if name.contains("TIMEMORE") || services.contains("FFF0") { return .timemoreDot }
        // Many devices use its service, so only the name counts.
        if name.hasPrefix("DIFLUID R2") { return .difluidR2 }
        return nil
    }

    public func adapter(firmware: String? = nil) -> any DeviceAdapter {
        switch self {
        case .timemoreDot: TimemoreAdapter(firmware: firmware)
        case .bookooUltra: BookooScaleAdapter(isUltra: true)
        case .bookooMini: BookooScaleAdapter(isUltra: false)
        case .bookooEspressoMonitor: BookooPressureAdapter()
        case .difluidR2: DiFluidMeterAdapter()
        }
    }
}

/// Turns one kind of device's packets into readings. It knows nothing about Bluetooth or brewing.
public protocol DeviceAdapter: Sendable {
    /// Packets that failed their checks. They never become readings.
    var rejected: Int { get }
    mutating func receive(_ data: Data, at time: TimeInterval) -> [Reading]
    /// Asks for state once connected. None of these change anything on the device.
    var questions: [Data] { get }
    /// Nil when this device, or the firmware it runs, doesn't document the command.
    func data(for command: Command) -> Data?
}

public struct TimemoreAdapter: DeviceAdapter {
    private var stream: PacketStream
    private var inGrams = true
    public var rejected: Int { stream.rejectedPackets }

    /// Firmware v1.0.4 leaves the checksum at zero. Only that version is let through without one.
    public init(firmware: String?) { stream = PacketStream(allowZeroCRC: firmware == "v1.0.4") }

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [Reading] {
        stream.receive(data).flatMap { frame -> [Reading] in
            guard let event = try? ScaleProtocol.decode(frame) else { return [] }
            switch event {
            case .measurement(let m):
                guard inGrams else { return [.wrongUnit] }
                if m.overloaded { return [.overloaded] }
                return [.weight(grams: Double(m.weightCounts) / 10, flow: Double(m.flowCounts) / 10, deviceTime: Double(m.elapsedSeconds))]
            case .battery(let percent, _): return [.battery(percent: Int(percent))]
            case .unit(let unit): inGrams = unit == .grams; return inGrams ? [] : [.wrongUnit]
            case .timer(let state): return [.timer(state == .running ? .running : state == .paused ? .paused : .reset)]
            case .acknowledgement(let command, let ok): return [.acknowledged(command: command, succeeded: ok)]
            case .unsupported, .deviceName: return []
            }
        }
    }

    public var questions: [Data] { [StateQuery.unit, .battery, .timer].map { ScaleRequest.read($0).data } }

    public func data(for command: Command) -> Data? {
        switch command {
        case .tare: ScaleRequest.control(.tare).data
        case .startTimer: ScaleRequest.control(.start).data
        case .pauseTimer: ScaleRequest.control(.pause).data
        case .resetTimer: ScaleRequest.control(.reset).data
        case .tareAndStart, .startExtraction, .stopExtraction: nil
        }
    }
}
