// The connection steps for the DOT started from dot remote (Dot/ScaleController.swift), MIT, © may-blackberryn.
import CoreBluetooth
import Devices
import Model
import SwiftUI

/// One clock for everything: seconds since the phone was turned on, also while it sleeps. It never jumps.
nonisolated func steadyNow() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }

/// One scale or sensor, connected or not.
@Observable final class Connection: Identifiable {
    enum State: Equatable { case off, waiting, connecting, checking, live, failed(String) }
    let id: UUID
    let model: DeviceModel
    var name: String
    fileprivate(set) var state = State.off
    fileprivate(set) var grams: Double?
    fileprivate(set) var flow: Double?
    fileprivate(set) var bar: Double?
    fileprivate(set) var deviceTime: Double?
    /// What a strength meter measured since the app opened, the newest last.
    fileprivate(set) var strengths: [Strength] = []
    fileprivate(set) var strengthTrouble: StrengthTrouble?
    struct Strength: Identifiable, Hashable { let id = UUID(); let percent: Double; let at = Date.now }
    fileprivate(set) var battery: Int?
    fileprivate(set) var firmware: String?
    fileprivate(set) var timer: TimerState?
    /// What the scale's own automatic mode did last. It is shown and never steers a brew.
    fileprivate(set) var automatic: AutomaticEvent?
    fileprivate(set) var lastReading: Double?
    fileprivate(set) var isOverloaded = false
    fileprivate(set) var wrongUnit = false
    fileprivate(set) var rejected = 0
    /// What happened to the last command, in words.
    fileprivate(set) var reply: String?
    @ObservationIgnored fileprivate var peripheral: CBPeripheral?
    @ObservationIgnored fileprivate var adapter: any DeviceAdapter
    @ObservationIgnored fileprivate var commands: CBCharacteristic?
    @ObservationIgnored fileprivate var readings: CBCharacteristic?
    @ObservationIgnored fileprivate var outbox: [Data] = []
    @ObservationIgnored fileprivate var awaitingUntil: Double?
    @ObservationIgnored fileprivate var deadline: Double?
    @ObservationIgnored fileprivate var hardwareModel: String?
    @ObservationIgnored fileprivate var readsLeft = 0
    @ObservationIgnored fileprivate var checks: (command: Command, until: Double, grams: Double?)?

    init(id: UUID, model: DeviceModel, name: String) { self.id = id; self.model = model; self.name = name; adapter = model.adapter() }

    var isLive: Bool { state == .live }

    /// Whether it can be told to set itself to zero.

    var takesTare: Bool { adapter.data(for: .tare) != nil }
    func isFresh(at now: Double = steadyNow()) -> Bool { isLive && lastReading.map { now - $0 < 1.5 } ?? false }
    var status: String {
        switch state {
        case .off: tr("off")
        case .waiting: tr("waiting for it to wake up")
        case .connecting: tr("connecting")
        case .checking: tr("checking it")
        case .live: isOverloaded ? tr("too much weight on it") : wrongUnit ? tr("set it to grams") : isFresh() || model.measuresStrength ? tr("connected") : tr("connected, no readings")
        case .failed(let why): why
        }
    }
}

/// Every Bluetooth device the app talks to. Several can be connected at once.
@Observable final class Radio: NSObject {
    struct Nearby: Identifiable, Equatable { let id: UUID; let model: DeviceModel; let name: String; var signal: Int }

    private(set) var connections: [Connection] = []
    private(set) var nearby: [Nearby] = []
    private(set) var isLooking = false
    /// Why Bluetooth can't be used, when it can't.
    private(set) var trouble: String?
    private(set) var log = PacketLog()
    var isBrewing = false

    /// Readings go straight to the brew, on one clock, without waiting for a screen.
    @ObservationIgnored var onReading: ((Connection, Reading, Double) -> Void)?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var found: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var isAway = false
    private static let information = CBUUID(string: "180A"), modelNumber = CBUUID(string: "2A24"), firmwareNumber = CBUUID(string: "2A26")

    func connection(_ id: UUID?) -> Connection? { id.flatMap { id in connections.first { $0.id == id } } }

    /// The devices the person added. The permission question only comes once there is one.
    func use(_ devices: [Device]) {
        let wanted = devices.filter { !$0.isArchived && $0.peripheral != nil }
        for c in connections where !wanted.contains(where: { $0.peripheral == c.id }) { drop(c); connections.removeAll { $0.id == c.id } }
        for d in wanted {
            guard let id = d.peripheral, let model = DeviceModel(rawValue: d.model.rawValue) else { continue }
            if let c = connection(id) { c.name = d.name } else { connections.append(Connection(id: id, model: model, name: d.name)) }
        }
        if !connections.isEmpty { start(); reconnect() }
    }

    func look(_ on: Bool) {
        isLooking = on
        if on { nearby = []; start(); scan() } else { central?.stopScan() }
    }

    private func start() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)); self?.tick() }
        }
    }

    private func scan() {
        guard isLooking, central?.state == .poweredOn else { return }
        // Not every scale says what it is in its advertisement, so names are read too.
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    /// A request to connect stays open until the device wakes up, which is all that reconnecting takes.
    private func reconnect() {
        guard let central, central.state == .poweredOn, !isAway else { return }
        for c in connections where c.peripheral == nil {
            guard let p = found[c.id] ?? central.retrievePeripherals(withIdentifiers: [c.id]).first else { c.state = .waiting; continue }
            c.peripheral = p; p.delegate = self; c.state = .waiting
            central.connect(p)
        }
    }

    private func drop(_ c: Connection) {
        if let p = c.peripheral { p.delegate = nil; central?.cancelPeripheralConnection(p) }
        forget(c); c.state = .off
    }

    /// Nothing from before a break is kept: not a reading, not a command waiting to go out.
    private func forget(_ c: Connection) {
        c.peripheral = nil; c.commands = nil; c.readings = nil; c.outbox = []; c.awaitingUntil = nil; c.deadline = nil; c.readsLeft = 0; c.checks = nil
        c.grams = nil; c.flow = nil; c.bar = nil; c.deviceTime = nil; c.timer = nil; c.lastReading = nil; c.isOverloaded = false; c.wrongUnit = false
        c.adapter = c.model.adapter()
    }

    func sceneChanged(inFront: Bool) {
        if inFront { isAway = false; reconnect(); return }
        isLooking = false; central?.stopScan()
        // During a brew the phone may be locked or switched to something else and the brew goes on.
        guard !isBrewing else { return }
        isAway = true
        for c in connections { drop(c) }
    }

    // MARK: Commands

    /// Only for a device whose readings the person has compared with its own screen.
    func send(_ command: Command, to c: Connection) {
        guard c.isLive, let data = c.adapter.data(for: command) else { c.reply = tr("this device doesn't have that"); return }
        c.reply = nil; c.checks = (command, steadyNow() + 3, c.grams)
        c.outbox.append(data); drain(c)
    }

    private func drain(_ c: Connection) {
        guard let p = c.peripheral, let to = c.commands, c.awaitingUntil == nil, !c.outbox.isEmpty, p.canSendWriteWithoutResponse || to.properties.contains(.write) else { return }
        let data = c.outbox.removeFirst()
        // The DOT answers each request before it takes another.
        c.awaitingUntil = steadyNow() + (c.model == .timemoreDot ? 2 : 0.15)
        log.add(.init(time: steadyNow(), device: c.name, sent: true, bytes: [UInt8](data)))
        p.writeValue(data, for: to, type: to.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse)
    }

    private func tick() {
        let now = steadyNow()
        for c in connections {
            if let t = c.awaitingUntil, now >= t { c.awaitingUntil = nil }
            drain(c)
            if let d = c.deadline, now >= d { c.deadline = nil; again(c, tr("it didn't answer. wake it up and close other scale apps")) }
            if let x = c.checks {
                // No device's word is taken for it: the readings have to show that something happened.
                let worked: Bool? = switch x.command {
                case .tare: c.grams.map { abs($0) < 0.35 }
                case .startTimer, .tareAndStart: c.timer.map { $0 == .running }
                case .pauseTimer: c.timer.map { $0 == .paused }
                case .resetTimer: c.timer.map { $0 == .reset }
                default: nil
                }
                if worked == true { c.reply = tr("done"); c.checks = nil } else if now > x.until { c.reply = worked == nil ? tr("sent. the readings can't show if it worked") : tr("it didn't do it. some versions only obey in certain modes"); c.checks = nil }
            }
        }
    }

    private func again(_ c: Connection, _ why: String) {
        if let p = c.peripheral { p.delegate = nil; central?.cancelPeripheralConnection(p) }
        forget(c); c.state = .failed(why)
        Task { try? await Task.sleep(for: .seconds(2)); reconnect() }
    }

    private func received(_ data: Data, from c: Connection) {
        let now = steadyNow()
        log.add(.init(time: now, device: c.name, bytes: [UInt8](data)))
        for reading in c.adapter.receive(data, at: now) {
            switch reading {
            case .weight(let g, let f, let t): c.grams = g; c.flow = f; c.deviceTime = t; c.lastReading = now; c.isOverloaded = false; c.wrongUnit = false
            case .pressure(let bar): c.bar = bar; c.lastReading = now
            case .strength(let p): c.strengths.append(.init(percent: p)); c.strengths = c.strengths.suffix(12); c.strengthTrouble = nil; c.lastReading = now
            case .strengthTrouble(let t): c.strengthTrouble = t; c.lastReading = now
            case .overloaded: c.isOverloaded = true; c.grams = nil
            case .wrongUnit: c.wrongUnit = true; c.grams = nil
            case .battery(let p): if c.battery != p { c.battery = p }
            case .firmware(let v): c.firmware = v.raw
            case .timer(let s): c.timer = s
            case .automatic(let e): c.automatic = e
            case .acknowledged: break
            }
            if c.model == .timemoreDot { switch reading { case .weight, .pressure: break; default: c.awaitingUntil = nil } }
            onReading?(c, reading, now)
        }
        c.rejected = c.adapter.rejected
        drain(c)
    }

    /// Everything that has to be known before listening is known.
    private func listen(_ c: Connection) {
        guard c.state == .checking, c.readsLeft == 0, let p = c.peripheral, let from = c.readings else { return }
        if c.model == .timemoreDot {
            guard let m = c.hardwareModel, ["TES017", "TES016"].contains(m) else { return again(c, tr("this Timemore scale isn't supported yet")) }
        }
        c.adapter = c.model.adapter(firmware: c.firmware)
        p.setNotifyValue(true, for: from)
    }

    func clearLog() { log.clear() }
}

extension Radio: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: trouble = nil; scan(); reconnect(); return
        case .poweredOff: trouble = tr("bluetooth is off. turn it on in control center")
        case .unauthorized: trouble = tr("the app isn't allowed to use bluetooth. you can change that in the phone's settings")
        case .unsupported: trouble = tr("this device has no bluetooth for scales")
        default: trouble = nil
        }
        for c in connections { forget(c); c.state = .off }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        guard let model = DeviceModel.recognize(name: name, services: services) else { return }
        found[p.identifier] = p
        let item = Nearby(id: p.identifier, model: model, name: name ?? model.name, signal: rssi.intValue)
        if let i = nearby.firstIndex(where: { $0.id == item.id }) { nearby[i] = item } else { nearby.append(item) }
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard let c = connection(p.identifier) else { return central.cancelPeripheralConnection(p) }
        c.state = .checking; c.deadline = steadyNow() + 12; c.hardwareModel = nil
        p.discoverServices([CBUUID(string: c.model.gatt.service), Self.information])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: (any Error)?) {
        connection(p.identifier).map { again($0, tr("couldn't connect. close other scale apps")) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: (any Error)?) {
        guard let c = connection(p.identifier), c.peripheral === p else { return }
        forget(c); c.state = .waiting
        Task { try? await Task.sleep(for: .milliseconds(400)); reconnect() }
    }
}

extension Radio: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let c = connection(p.identifier) else { return }
        let gatt = c.model.gatt
        guard let main = p.services?.first(where: { $0.uuid == CBUUID(string: gatt.service) }) else { return again(c, tr("it doesn't offer its readings")) }
        p.discoverCharacteristics([CBUUID(string: gatt.readings)] + (gatt.commands.map { [CBUUID(string: $0)] } ?? []), for: main)
        if let info = p.services?.first(where: { $0.uuid == Self.information }) { c.readsLeft += 1; p.discoverCharacteristics([Self.modelNumber, Self.firmwareNumber], for: info) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard let c = connection(p.identifier) else { return }
        for x in service.characteristics ?? [] {
            if service.uuid == Self.information { c.readsLeft += 1; p.readValue(for: x) }
            else if x.uuid == CBUUID(string: c.model.gatt.readings) { c.readings = x }
            else if let to = c.model.gatt.commands, x.uuid == CBUUID(string: to) { c.commands = x }
        }
        if service.uuid == Self.information { c.readsLeft -= 1 } else if c.readings == nil { return again(c, tr("it doesn't offer its readings")) }
        listen(c)
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor x: CBCharacteristic, error: (any Error)?) {
        guard let c = connection(p.identifier) else { return }
        if x.uuid == Self.modelNumber || x.uuid == Self.firmwareNumber {
            let text = x.value.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            if x.uuid == Self.modelNumber { c.hardwareModel = text } else if let text, !text.isEmpty { c.firmware = text }
            c.readsLeft -= 1; listen(c)
        } else if let data = x.value, error == nil { received(data, from: c) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor x: CBCharacteristic, error: (any Error)?) {
        guard let c = connection(p.identifier) else { return }
        guard error == nil, x.isNotifying else { return again(c, tr("it wouldn't send its readings")) }
        c.state = .live; c.deadline = nil; c.outbox = c.adapter.questions; drain(c)
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { connection(p.identifier).map(drain) }
}
