import Foundation
import Testing
@testable import Exchange
@testable import Model

/// The example the owner gave: a Flair 58 Plus 2 with a step-down basket, a paper and a honeycomb screen, at three lights.
private func preset(_ all: [Preset], _ name: String) throws -> any Item { try #require(all.first { $0.name == name }).item }
private func machine(_ name: String) throws -> Brewer { try #require(try preset(Preset.machines, name) as? Brewer) }
private func thing(_ name: String) throws -> Accessory { try #require(try preset(Preset.accessories, name) as? Accessory) }

private func made() throws -> Recipe {
    let flair = try machine("Flair 58 Plus 2")
    var r = Recipe.starter(.espresso)
    r.name = "deep and narrow"; r.dose = 18; r.yield = 45; r.temperature = 93
    r.setup.brewer = Link(id: flair.id, name: flair.name)
    r.setup.put(try thing("step-down basket"), .basket); r.setup.put(try thing("49 mm paper filter"), .under); r.setup.put(try thing("honeycomb screen"), .top)
    r.machineNotes = ["turn it up to three lights"]
    r.steps[0].machineNote = "lift the lever slowly until water shows"
    return r
}

@Suite struct MachineTests {
    @Test func theMachinesOwnWordsComeWithTheRealTemperature() throws {
        let r = try made(), flair = try machine("Flair 58 Plus 2")
        let lines = r.ready(on: flair)
        #expect(lines.map(\.text) == ["turn it up to three lights", "water from the kettle at 93 °C", "step-down basket", "49 mm paper filter", "honeycomb screen"])
        #expect(lines.map(\.detail) == ["about 95 °C", nil, "58 to 49 mm", "under the coffee", "on top of the coffee, 58 mm"])
    }

    @Test func fixedStepsTakeTheNearestAndSaySo() throws {
        var r = try made(); r.machineNotes = []
        let flair = try machine("Flair 58 Plus 2")
        #expect(r.ready(on: flair).first == ReadyLine(.heat, "heat it to three lights", "about 95 °C, its nearest to 93 °C"))
        #expect(r.ready(on: flair, temperature: 90).first == ReadyLine(.heat, "heat it to two lights", "about 90 °C"))
        r.setup.heatLevel = "one light"
        #expect(r.ready(on: flair).first == ReadyLine(.heat, "heat it to one light", "about 85 °C"))
        // A Flair somebody added before the app knew about the lights.
        var old = flair; old.id = UUID(); old.abilities?.levels = nil; old.abilities?.takesKettle = nil
        #expect(old.heatLevels.count == 3 && old.takesKettle)
        old.abilities?.levels = []
        #expect(old.heatLevels.isEmpty)
    }

    @Test func aMachineWithoutTemperatureIsNotAskedForOne() throws {
        let r = try made()
        var other = Brewer(name: "my machine", use: .espresso)
        #expect(r.ready(on: other).first == ReadyLine(.heat, "set it to 93 °C", "if this machine can be set"))
        other.abilities = Abilities()
        #expect(!r.ready(on: other).contains { $0.kind == .heat || $0.kind == .kettle || $0.kind == .note })
        other.abilities?.setsTemperature = true
        #expect(r.ready(on: other).first == ReadyLine(.heat, "set it to 93 °C"))
        other.abilities?.temperature = Span(80, 90)
        #expect(r.ready(on: other).first == ReadyLine(.heat, "set it to 90 °C", "its nearest to 93 °C"))
        #expect(r.ready(on: nil).allSatisfy { [.basket, .under, .top].contains($0.kind) })
    }

    @Test func notesHoldOnlyForTheirMachine() throws {
        let r = try made()
        let flair = try machine("Flair 58 Plus 2"), box = try machine("Breville Bambino Plus")
        #expect(r.notesHold(on: flair) && !r.notesHold(on: box) && !r.notesHold(on: nil))
        var mine = Brewer(name: "my lever", use: .espresso); mine.model = "flair 58 plus 2"
        #expect(r.notesHold(on: mine))
    }

    @Test func anotherMachineGetsItsOwnVersionAndTheRecipeStays() throws {
        let r = try made(), flair = try machine("Flair 58 Plus 2")
        var other = Brewer(name: "my machine", use: .espresso); other.basket = "58 mm"
        var can = Abilities(); can.setsTemperature = true; can.setsPressure = false; can.most = 60; other.abilities = can
        var now = r.setup; now.accessories.removeAll { $0.part == .basket }
        let told = r.differences(on: other, with: now, made: flair)
        #expect(told.contains(.init(.known, "the coffee is 58 mm wide here, not 49 mm")))
        #expect(told.contains(.init(.calculated, "the same coffee lies about 29% less deep")))
        #expect(told.contains { $0.basis == .guess && $0.text.contains("finer") })
        let (new, lines) = r.adapted(to: other, with: now, made: flair, keepsDepth: true)
        // 18 g × (58 / 49)² = 25.2 g, and the cup is held to what the machine makes.
        #expect(new.yield == 60 && abs(new.dose - 24) < 0.1 && lines.contains { $0.text.contains("60 ml at most") })
        #expect(new.steps.allSatisfy { $0.pressure == nil })
        // A 49 mm paper doesn't cover a 58 mm basket.
        #expect(new.setup.parts(.under).first?.diameter == 58 && new.setup.parts(.under).first?.id == nil && new.setup.parts(.top).first?.name == "honeycomb screen")
        #expect(new.madeFor?.id == flair.id && new.machineNotes == r.machineNotes && !new.notesHold(on: other) && new.notesHold(on: flair))
        let same = r.adapted(to: other, with: now, made: flair, keepsDepth: false)
        #expect(same.recipe.dose == 18 && same.recipe.yield == 45 && same.lines.contains { $0.basis == .guess && $0.text.contains("finer") })
        // As a variation it holds only what differs, and comes back the same.
        var v = Variation(of: r); v.name = "for my machine"; v.take(new, over: r)
        let back = r.with(v)
        #expect(back.dose == new.dose && back.setup == new.setup && back.steps.allSatisfy { $0.pressure == nil })
        #expect(back.madeFor?.id == flair.id && !back.notesHold(on: other))
    }

    @Test func aVariationWithItsOwnNotesBelongsToItsMachine() throws {
        let r = try made(), other = try machine("Breville Bambino Plus")
        var v = Variation(of: r); v.name = "bambino"; v.setup.brewer = Link(id: other.id, name: other.name); v.machineNotes = ["run a blank shot first"]
        let new = r.with(v)
        #expect(new.notesHold(on: other) && new.machineNotes == ["run a blank shot first"] && new.steps.allSatisfy { $0.machineNote == nil })
        #expect(r.changes(to: new).contains { $0.name == "on the machine" })
        #expect(v.undoing(FieldChange("on the machine", from: nil, to: nil), over: r).machineNotes == nil)
    }

    @Test func onlyOneBasketAndNoUsualOneOverTheRecipes() throws {
        var s = Setup(); let flair = try machine("Flair 58 Plus 2")
        s.put(try thing("58 mm basket"), .basket); s.put(try thing("step-down basket"), .basket)
        #expect(s.parts(.basket).map(\.name) == ["step-down basket"] && s.basket?.bed == 49)
        var usual = try thing("Flair 58 high-flow basket"); usual.isUsual = true; usual.goesWith = [Link(id: flair.id, name: flair.name)]
        s.addUsual([flair.id], from: [usual])
        #expect(s.parts(.basket).map(\.name) == ["step-down basket"])
        var empty = Setup(); empty.addUsual([flair.id], from: [usual]); #expect(empty.basket?.name == "Flair 58 high-flow basket")
        // The same screen can lie under and on top.
        var screen = Setup(); let mesh = try thing("58 mm puck screen"); screen.put(mesh, .under); screen.put(mesh, .top); screen.put(mesh, .top)
        #expect(screen.parts(.under).count == 1 && screen.parts(.top).count == 1)
        var small = Setup(); small.put(try thing("S Works step-down 58/49-20"), .basket)
        #expect(small.doubt(dose: 18) == "18 g is more than S Works step-down 58/49-20 is made for, 8 to 15 g" && small.doubt(dose: 14) == nil)
    }

    @Test func aBasketThatDoesNotFitNeverVanishesFromItsOwnRecipe() throws {
        var r = try made(); let box = try machine("Breville Bambino Plus")
        #expect(!r.ready(on: box).contains { $0.kind == .basket } && r.differences(on: box, with: r.setup, made: nil).contains { $0.text.contains("doesn't go in") })
        r.setup.brewer = Link(id: box.id, name: box.name)
        #expect(r.ready(on: box).first { $0.kind == .basket }?.detail == "58 to 49 mm, may not go in, this machine takes 54 mm")
    }

    @Test func itTravelsAndOlderFilesStillOpen() throws {
        let r = try made(), flair = try machine("Flair 58 Plus 2")
        var p = Parcel(); p.recipes = [r]
        let plan = Importer.plan(try Exporter.json(p), into: Parcel())
        let back = try #require(plan.entries.compactMap { $0.item as? Recipe }.first)
        #expect(back.machineNotes == r.machineNotes && back.steps[0].machineNote == r.steps[0].machineNote)
        // Nobody here has these things, so their names, sizes and places come along without a link.
        #expect(back.setup.accessoryRows.map(\.value) == r.setup.accessoryRows.map(\.value) && back.setup.basket?.bed == 49)
        #expect(back.ready(on: flair) == r.ready(on: flair))
        let old = try JSON.decoder().decode(Recipe.self, from: Data(#"{"id":"00000000-C0FF-4EE0-8000-000000000999","name":"old","method":"espresso","dose":18,"yield":36,"setup":{"filter":"paper on top","brewer":{"name":"Flair 58 Plus 2"}},"steps":[],"source":{"kind":"personal"},"version":1,"created":"2026-01-01T00:00:00Z","updated":"2026-01-01T00:00:00Z"}"#.utf8))
        #expect(old.setup.filter == "paper on top" && old.machineNotes.isEmpty && !old.isParticular)
        #expect(Exporter.markdown(r).contains("on the Flair 58 Plus 2") && Exporter.markdown(r).contains("- under the coffee: 49 mm paper filter"))
    }
}
