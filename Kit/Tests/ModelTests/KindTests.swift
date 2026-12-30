import Foundation
import Model
import Testing

struct KindTests {
    @Test func `the list starts with four kinds`() { #expect(BrewKind.usual.map(\.words) == ["pour-over", "espresso", "SOUP shot", "turbo shot"]) }

    @Test(arguments: BrewMethod.allCases) func `every kind starts with a whole recipe of its own`(_ method: BrewMethod) {
        var r = Recipe.starter(method); r.name = "x"
        #expect(r.problems().isEmpty); #expect(r.stepsFitKind); #expect(r.steps.compactMap(\.target).last == r.output)
        #expect(r.steps.allSatisfy { ($0.kind == .stage) == method.weighsBeverage })
    }

    @Test(arguments: BrewMethod.allCases, BrewMethod.allCases) func `an untouched recipe becomes the other kind and back`(_ a: BrewMethod, _ b: BrewMethod) {
        var r = Recipe.starter(a); r.become(BrewKind(b))
        let want = Recipe.starter(b)
        #expect(r.method == b); #expect(r.dose == want.dose); #expect(r.output == want.output); #expect(r.steps.map(\.kind) == want.steps.map(\.kind)); #expect(r.steps.map(\.target) == want.steps.map(\.target))
        r.become(BrewKind(a)); #expect(r.water == Recipe.starter(a).water); #expect(r.yield == Recipe.starter(a).yield)
    }

    @Test func `what someone wrote stays when the kind changes`() {
        var r = Recipe.starter(); r.dose = 20; r.temperature = 90; r.steps[0].target = 60
        let steps = r.steps
        r.become(BrewKind(.espresso))
        #expect(r.dose == 20); #expect(r.temperature == 90); #expect(r.steps == steps); #expect(!r.stepsFitKind)
        r.startOver(); #expect(r.stepsFitKind); #expect(r.steps.last?.target == r.yield)
    }

    @Test func `own kinds are kept once, and known ones are recognised`() {
        var all = BrewKind.usual
        #expect(all.add(BrewKind(named: "aeropress", inTheCup: false)).method == .custom)
        #expect(all.add(BrewKind(named: "AeroPress", inTheCup: false)).name == "aeropress"); #expect(all.count == 5)
        #expect(all.add(BrewKind(named: "Espresso", inTheCup: true)) == BrewKind(.espresso)); #expect(all.count == 5)
        #expect(all.add(BrewKind(named: "lever profile", inTheCup: true)) == BrewKind(.lever)); #expect(all.count == 6)
    }

    @Test func `an own name travels with the recipe, and old files without one still open`() throws {
        var r = Recipe.starter(); r.name = "x"; r.become(BrewKind(named: "aeropress", inTheCup: false))
        #expect(try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(r)).brewKind.words == "aeropress")
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any]); old["methodName"] = nil
        #expect(try JSONDecoder().decode(Recipe.self, from: JSONSerialization.data(withJSONObject: old)).brewKind.words == "other")
    }
}
