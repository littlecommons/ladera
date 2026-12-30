import Foundation
import Testing
@testable import Devices

private func bytes(_ s: String) -> Data { Data(s.split(whereSeparator: \.isWhitespace).map { UInt8($0, radix: 16)! }) }

/// The bytes are the examples in the maker's own description.
struct DiFluidTests {
    @Test func `one test, as published, becomes one strength`() {
        var a = DiFluidMeterAdapter()
        #expect(a.receive(bytes("DF DF 03 00 03 00 0B 00 CF"), at: 0).isEmpty)
        #expect(a.receive(bytes("DF DF 03 00 03 00 00 00 C4"), at: 1).isEmpty)
        #expect(a.receive(bytes("DF DF 03 00 06 01 03 17 03 14 01 FA"), at: 1).isEmpty)
        #expect(a.receive(bytes("DF DF 03 00 07 02 00 4F 00 02 09 3D 61"), at: 1) == [.strength(percent: 0.79)])
        #expect(a.rejected == 0)
    }
    @Test func `a result that comes before the end waits for it`() {
        var a = DiFluidMeterAdapter()
        #expect(a.receive(bytes("DF DF 03 00 03 00 0B 00 CF DF DF 03 00 07 02 03 2B 00 02 0E 55 5D"), at: 0).isEmpty)
        #expect(a.receive(bytes("DF DF 03 00 03 00 00 00 C4"), at: 1) == [.strength(percent: 8.11)])
    }
    @Test func `two tests one after the other are two results, each told once`() {
        var a = DiFluidMeterAdapter(); let one = bytes("DF DF 03 00 03 00 0B 00 CF DF DF 03 00 03 00 00 00 C4 DF DF 03 00 07 02 00 4F 00 02 09 3D 61")
        #expect(a.receive(one + one, at: 0) == [.strength(percent: 0.79), .strength(percent: 0.79)])
    }
    @Test func `an average below zero is no strength, and its single results aren't told`() {
        var a = DiFluidMeterAdapter()
        let all = "DF DF 03 01 03 00 04 00 C9 DF DF 03 01 03 00 05 00 CA DF DF 03 01 06 01 03 20 03 1C 01 0C DF DF 03 01 07 02 FF F9 00 02 08 A6 73 DF DF 03 01 07 03 FF F9 FF FF E4 44 EA DF DF 03 01 07 04 03 21 03 1B 01 03 13"
        #expect(a.receive(bytes(all), at: 0).isEmpty)
        #expect(a.receive(bytes("DF DF 03 01 03 00 06 00 CB"), at: 1) == [.strengthTrouble(.outOfRange)] && a.rejected == 0)
    }
    @Test func `no liquid is said, and a calibration isn't a strength`() {
        var a = DiFluidMeterAdapter()
        #expect(a.receive(bytes("DF DF 03 FE 02 02 03 C6"), at: 0) == [.strengthTrouble(.noLiquid)])
        // Calibration start, finished, and its result of zero.
        #expect(a.receive(bytes("DF DF 03 02 03 00 0C 00 D2 DF DF 03 02 03 00 01 00 C7 DF DF 03 02 07 02 00 00 00 02 08 A6 7C"), at: 0).isEmpty && a.rejected == 0)
    }
    @Test(arguments: 1..<13) func `a split message is read once, and a damaged one never`(split: Int) {
        var a = DiFluidMeterAdapter(); let p = bytes("DF DF 03 00 07 02 00 4F 00 02 09 3D 61")
        _ = a.receive(bytes("DF DF 03 00 03 00 00 00 C4"), at: 0)
        #expect((a.receive(p.prefix(split), at: 0) + a.receive(p.dropFirst(split), at: 0)).count == 1)
        var b = DiFluidMeterAdapter(), broken = p; broken[split - 1] ^= 0x10
        _ = b.receive(bytes("DF DF 03 00 03 00 00 00 C4"), at: 0)
        #expect(b.receive(broken, at: 0).isEmpty)
    }
    @Test func `it is known by its name, never told anything, and its service alone says nothing`() {
        #expect(DeviceModel.recognize(name: "DiFluid R2 1234", services: ["00FF"]) == .difluidR2)
        #expect(DeviceModel.recognize(name: nil, services: ["00FF"]) == nil)
        #expect(DeviceModel.recognize(name: "DiFluid Microbalance", services: ["00EE"]) == nil)
        #expect(DiFluidMeterAdapter().questions.isEmpty && Command.allCases.allSatisfy { DiFluidMeterAdapter().data(for: $0) == nil })
        #expect(DeviceModel.difluidR2.gatt.commands == nil && !DeviceModel.difluidR2.weighs && !DeviceModel.difluidR2.measuresPressure)
    }
}
