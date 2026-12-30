import Foundation
import Testing
@testable import Devices

private func bookoo(type: UInt8 = 0x0B, ms: Int = 0, grams: Int = 0, sign: Character = "+", flow: Int = 0, battery: UInt8 = 80) -> Data {
    var p: [UInt8] = [0x03, type, UInt8(ms >> 16), UInt8(ms >> 8 & 255), UInt8(ms & 255), 1, sign.asciiValue!, UInt8(grams >> 16), UInt8(grams >> 8 & 255), UInt8(grams & 255),
                      Character("+").asciiValue!, UInt8(flow >> 8), UInt8(flow & 255), battery, 0, 50, 1, 0, 0]
    p.append(p.reduce(0, ^)); return Data(p)
}
private func pressure(_ hundredths: Int, battery: UInt8 = 90) -> Data { Data([0x02, 0x1B, 0, 0, UInt8(hundredths >> 8), UInt8(hundredths & 255), battery, 0, 0, 0]) }
private func version(_ n: UInt16) -> Data { var p = [UInt8](repeating: 0, count: 19); p[0] = 3; p[1] = 0x0C; p[2] = UInt8(n >> 8); p[3] = UInt8(n & 255); p.append(p.reduce(0, ^)); return Data(p) }

struct TimemoreTests {
    /// Recorded from a real DOT, firmware v1.0.4, by dot remote.
    let recorded = Data([0xA5, 0x5A, 1, 1, 0, 9, 0xFF, 0xFF, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0])

    @Test func `a packet recorded from a real DOT is read`() {
        var a = TimemoreAdapter(firmware: "v1.0.4")
        #expect(a.receive(recorded, at: 0) == [.weight(grams: -3.2, flow: 0, deviceTime: 0)])
    }
    @Test func `other firmware must have a real checksum`() {
        var a = TimemoreAdapter(firmware: "v1.0.5")
        #expect(a.receive(recorded, at: 0).isEmpty && a.rejected == 1)
    }
    @Test func `the published checksum vector holds`() { #expect(ScaleProtocol.crc16("123456789".utf8) == 0x4B37) }
    @Test(arguments: 1..<17) func `a packet split in two is read once`(split: Int) {
        var a = TimemoreAdapter(firmware: "v1.0.4")
        #expect((a.receive(recorded.prefix(split), at: 0) + a.receive(recorded.dropFirst(split), at: 0)).count == 1)
        #expect(a.rejected == 0)
    }
    @Test func `ounces are never read as grams`() {
        var a = TimemoreAdapter(firmware: "v1.0.4")
        #expect(a.receive(Data([0xA5, 0x5A, 1, 6, 0, 1, 1, 0, 0]), at: 0) == [.wrongUnit])
        #expect(a.receive(recorded, at: 0) == [.wrongUnit])
    }
    @Test func `commands match the published frames`() {
        let tare = Array(TimemoreAdapter(firmware: nil).data(for: .tare)!)
        #expect(tare.prefix(6) == [0xA5, 0x5A, 3, 0x0D, 0, 0])
        #expect(TimemoreAdapter(firmware: nil).questions.allSatisfy { $0[2] == 2 })
    }
}

struct BookooTests {
    @Test func `weight, flow, time and battery are read`() {
        var a = BookooScaleAdapter(isUltra: true)
        #expect(a.receive(bookoo(ms: 28_400, grams: 3650, flow: 213), at: 0) == [.battery(percent: 80), .weight(grams: 36.5, flow: 2.13, deviceTime: 28.4)])
        #expect(a.receive(bookoo(grams: 1234, sign: "-"), at: 1).last == .weight(grams: -12.34, flow: 0, deviceTime: 0))
    }
    @Test(arguments: 1..<20) func `noise, damage and split packets are survived`(split: Int) {
        var a = BookooScaleAdapter(isUltra: true)
        var bad = bookoo(ms: 1000, grams: 500); let good = bad; bad[8] ^= 1
        #expect(a.receive(Data([0xFF, 0x03]) + bad, at: 0).isEmpty && a.rejected == 1)
        let r = a.receive(good.prefix(split), at: 0) + a.receive(good.dropFirst(split), at: 0)
        #expect(r.filter { if case .weight = $0 { true } else { false } }.count == 1)
    }
    @Test func `the timer is worked out from its value`() {
        var a = BookooScaleAdapter(isUltra: true)
        func state(_ ms: Int, _ t: Double) -> TimerState? { a.receive(bookoo(ms: ms), at: t).compactMap { if case .timer(let s) = $0 { s } else { nil } }.last }
        #expect(state(0, 0) == nil); #expect(state(0, 1.3) == .reset); #expect(state(100, 1.4) == .running); #expect(state(5000, 6.3) == nil)
        #expect(state(5000, 7.6) == .paused); #expect(state(0, 7.7) == .reset)
    }
    @Test func `the stop condition is written the way each firmware expects`() {
        var a = BookooScaleAdapter(isUltra: true)
        #expect(a.automaticStop(whenServerIsLifted: true, forRatioMode: true) == nil)
        #expect(a.receive(version(312), at: 0) == [.firmware(Firmware(bookoo: 312))])
        #expect(a.automaticStop(whenServerIsLifted: true, forRatioMode: true) == Data([3, 0x0A, 0x0B, 1, 0, 3 ^ 0x0A ^ 0x0B ^ 1]))
        _ = a.receive(version(403), at: 0)
        #expect(a.automaticStop(whenServerIsLifted: true, forRatioMode: true) == Data([3, 0x0A, 0x0B, 2, 2, 3 ^ 0x0A ^ 0x0B]))
        _ = a.receive(version(324), at: 0); #expect(a.automaticStop(whenServerIsLifted: true, forRatioMode: false) == nil)
        _ = a.receive(version(0x0403), at: 0); #expect(a.firmware?.parts == nil && a.automaticStop(whenServerIsLifted: true, forRatioMode: false) == nil)
    }
    @Test func `automatic events are read`() {
        var p: [UInt8] = [3, 0x0D, 1, 0, 0x27, 0x10, UInt8(ascii: "+"), 0, 0x0E, 0x42, UInt8(ascii: "+"), 0, 200, 0, 0, 0, 0, 0, 0]; p.append(p.reduce(0, ^))
        var a = BookooScaleAdapter(isUltra: true)
        #expect(a.receive(Data(p), at: 0) == [.automatic(AutomaticEvent(state: .started, deviceTime: 10, grams: 36.5, result: 2))])
    }
    @Test func `commands match the published bytes`() {
        let a = BookooScaleAdapter(isUltra: true)
        #expect(a.data(for: .tare) == Data([3, 0x0A, 1, 0, 0, 8]) && a.data(for: .resetTimer) == Data([3, 0x0A, 6, 0, 0, 0x0F]) && a.questions == [Data([3, 0x0A, 0x0A, 0, 0, 3])])
        #expect(BookooScaleAdapter(isUltra: false).questions.isEmpty)
    }
}

struct PressureTests {
    @Test func `pressure is read in bar`() {
        var a = BookooPressureAdapter()
        #expect(a.receive(pressure(612) + pressure(0), at: 0) == [.battery(percent: 90), .pressure(bar: 6.12), .battery(percent: 90), .pressure(bar: 0)])
    }
    @Test func `impossible pressure is refused, and the next packet still read`() {
        var a = BookooPressureAdapter()
        #expect(a.receive(pressure(9000) + pressure(200), at: 0).last == .pressure(bar: 2) && a.rejected == 1)
    }
    @Test(arguments: 1..<10) func `a split packet is read once`(split: Int) {
        var a = BookooPressureAdapter(); let p = pressure(600)
        #expect((a.receive(p.prefix(split), at: 0) + a.receive(p.dropFirst(split), at: 0)).count == 2)
    }
    @Test func `commands match the published bytes`() {
        #expect(BookooPressureAdapter().data(for: .startExtraction) == Data([2, 0x0C, 1, 0, 0, 0, 0x0F]))
        #expect(BookooPressureAdapter().data(for: .stopExtraction) == Data([2, 0x0C, 0, 0, 0, 0, 0x0E]))
        #expect(BookooPressureAdapter().data(for: .tare) == nil)
    }
}

struct RecognitionTests {
    @Test func `devices are told apart, and headphones are ignored`() {
        #expect(DeviceModel.recognize(name: "BOOKOO_EM 12", services: []) == .bookooEspressoMonitor)
        #expect(DeviceModel.recognize(name: nil, services: ["0FFF"]) == .bookooEspressoMonitor)
        #expect(DeviceModel.recognize(name: "bookoo_sc_u 1", services: []) == .bookooUltra)
        #expect(DeviceModel.recognize(name: "TIMEMORE_Dot", services: ["FFF0"]) == .timemoreDot)
        #expect(DeviceModel.recognize(name: "headphones", services: ["180F"]) == nil)
    }
    @Test func `the measured packet rate comes from arrival times`() {
        var log = PacketLog(limit: 100)
        for i in 0..<300 { log.add(.init(time: Double(i) / 10, device: "a", bytes: [1, 0xAB])) }
        #expect(log.entries.count <= 110 && abs(log.rate(of: "a")! - 10) < 0.01 && log.rate(of: "b") == nil)
        #expect(log.csv.hasSuffix("29.9000,a,from device,01 AB\n"))
    }
}
