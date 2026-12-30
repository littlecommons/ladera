import Foundation
import Testing
@testable import Model

@Suite struct PresetTests {
    @Test func everyIdIsItsOwn() {
        let ids = Preset.all.map(\.id) + Classic.all.map(\.id) + Classic.all.flatMap { $0.recipe.steps.map(\.id) }
        #expect(Set(ids).count == ids.count)
        #expect(Set(Preset.all.map(\.name)).count == Preset.all.count)
    }

    @Test(arguments: ["breville", "sage", "SES920", "breville dual"]) func brevilleIsFoundByBothNames(_ words: String) {
        #expect(Preset.machines.contains { $0.name == "Breville Dual Boiler" && $0.matches(words) })
        #expect(!Preset.machines.contains { $0.name == "Decent DE1" && $0.matches(words) })
    }

    @Test func whatTheOwnerSaid() throws {
        func machine(_ name: String) throws -> Abilities { try #require((Preset.machines.first { $0.name == name }?.item as? Brewer)?.abilities) }
        #expect(try machine("Flair 58 Plus 2").most == 120)
        for p in Preset.machines where p.name.hasPrefix("Breville") { #expect(try !machine(p.name).takesSensor) }
        #expect(Classic.shots.first { $0.recipe.name == "soup" }?.recipe.source.credit == "popularized by the Espresso Aficionados Discord and Lance Hedrick")
    }

    @Test(arguments: Classic.all.map(\.recipe)) func everyClassicCanBeFollowed(_ r: Recipe) {
        #expect(r.problems().isEmpty, "\(r.name): \(r.problems())")
        #expect(r.stepsFitKind)
        #expect(r.steps.compactMap(\.target).last == r.output)
        #expect(!r.validated)
        for (a, b) in zip(r.plan(), r.plan().dropFirst()) { #expect(b.to >= a.to) }
    }

    @Test func aMachineThatCantSetPressureSaysSo() throws {
        let bambino = try #require(Preset.machines.first { $0.name == "Breville Bambino Plus" }?.item as? Brewer)
        let shots = Dictionary(uniqueKeysWithValues: Classic.shots.map { ($0.recipe.name, bambino.misfits($0.recipe)) })
        #expect(shots["classic 1:2"] == [])
        #expect(shots["turbo"]?.count == 1 && shots["soup"]?.count == 1)
        let flair = try #require(Preset.machines.first { $0.name == "Flair Classic" }?.item as? Brewer)
        #expect(flair.misfits(Classic.shots[2].recipe).contains { $0.contains("40 ml") })
    }

    @Test func oneThatIsThereAlreadyIsFound() throws {
        let preset = try #require(Preset.grinders.first { $0.name == "DF83V" })
        #expect(preset.mine(in: [Grinder(name: "DF54")]) == nil)
        var g = Grinder(name: "mine, SSP"); g.model = "df83v"
        #expect(preset.mine(in: [Brewer(name: "DF83V"), g])?.id == g.id)
    }

    @Test func whatIsAlwaysUsedComesAlongAndGoesAgain() {
        var feeder = Accessory(name: "feeder", use: .slowFeeder), screen = Accessory(name: "screen", use: .puckScreen), other = Accessory(name: "other")
        let grinder = UUID(), machine = UUID()
        feeder.setting = "4"; feeder.goesWith = [Link(id: grinder, name: "g")]; feeder.isUsual = true
        screen.goesWith = [Link(id: machine, name: "m")]; screen.isUsual = true; other.goesWith = [Link(id: machine, name: "m")]
        let all = [feeder, screen, other]; var s = Setup()
        s.addUsual([grinder, machine], from: all)
        #expect(s.slowFeeding?.setting == "4" && s.accessories.map(\.name) == ["screen"])
        s.addUsual([grinder, machine], from: all); #expect(s.accessories.count == 1)
        s.add(other); s.removeUsual(of: machine, from: all); #expect(s.accessories.map(\.name) == ["other"])
        s.removeUsual(of: grinder, from: all); #expect(s.slowFeeding == nil)
    }
}
