import Foundation
import Model
import Testing

@Suite struct Finding {
    func brew(_ coffee: String, _ method: BrewMethod = .pourOver, rating: Double? = nil, grinder: Grinder? = nil) -> Brew {
        var b = Brew(); b.coffee = BrewCoffee(name: coffee); b.method = method; b.grinder = grinder
        if let rating { b.tasting = Tasting(); b.tasting?.enjoyment = rating }
        return b
    }

    @Test func everythingThatIsSetHasToFit() {
        let mill = Grinder(name: "Example Grinder"), all = [brew("a", rating: 8, grinder: mill), brew("a", .espresso, rating: 9), brew("b", rating: 4, grinder: mill), brew("b")]
        func found(_ change: (inout BrewFilter) -> Void) -> [Int] { var f = BrewFilter(); change(&f); return all.indices.filter { f.fits(all[$0]) } }
        #expect(found { _ in } == [0, 1, 2, 3])
        #expect(found { $0.isShot = true } == [1]); #expect(found { $0.isShot = false } == [0, 2, 3])
        #expect(found { $0.liked = 7 } == [0, 1]); #expect(found { $0.isFavorite = true }.isEmpty)
        #expect(found { $0.grinder = Link(id: mill.id, name: "renamed since") } == [0, 2])
        #expect(found { $0.coffee = Link(name: "a"); $0.isShot = false } == [0])
        #expect(BrewFilter.coffees(in: all).map(\.name) == ["a", "b"]); #expect(BrewFilter.grinders(in: all).map(\.name) == ["Example Grinder"])
    }

    @Test func eachWordCanBeSomewhereElse() {
        var b = brew("Example Lot", .espresso); b.brewer = Brewer(name: "Test Lever", use: .espresso); b.water = Water(name: "Soft"); b.recipe = Recipe(name: "slow one", dose: 18)
        var c = Coffee(name: "Example Lot"); c.country = "Perú"; c.process = "washed"
        #expect(b.matches("")); #expect(b.matches("  ")); #expect(b.matches("lever soft")); #expect(b.matches("LOT slow"))
        #expect(!b.matches("lever hard")); #expect(!b.matches("peru")); #expect(b.matches("peru washed", coffee: c))
    }
}
