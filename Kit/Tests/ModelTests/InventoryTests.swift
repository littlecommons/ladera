import Foundation
import Testing
@testable import Model

struct InventoryTests {
    let roast = Day("2026-11-01")!

    @Test func `a bag divided into doses keeps the total`() throws {
        var bag = Bag(roasted: roast, grams: 250)
        try bag.divide(into: 10, of: 15, style: .dose, on: Day("2026-11-10")!, freeze: true)
        #expect(bag.loose == 100)
        #expect(bag.remaining == 250)
        #expect(bag.containers.count == 10)
        #expect(bag.containers.allSatisfy { bag.isFrozen($0.id) })
        #expect(!bag.isFrozen())
    }

    @Test func `a bag can't give more than it has`() throws {
        var bag = Bag(grams: 100)
        #expect(throws: InventoryProblem.notEnough(available: 100)) { try bag.divide(into: 7, of: 15, style: .dose, freeze: false) }
        #expect(bag.containers.isEmpty)
        #expect(throws: InventoryProblem.invalidAmount) { try bag.divide(into: 1, of: .nan, style: .dose, freeze: false) }
    }

    @Test func `brewing a frozen dose empties only that dose, once`() throws {
        var coffee = Coffee(name: "x"), bag = Bag(roasted: roast, grams: 250)
        try bag.divide(into: 2, of: 15, style: .dose, on: Day("2026-11-10")!, freeze: true)
        let dose = bag.containers[0], brew = UUID()
        coffee.bags = [bag]
        coffee.recordBrew(brew, grams: 15, bag: bag.id, container: dose.id)
        coffee.recordBrew(brew, grams: 15, bag: bag.id, container: dose.id)
        #expect(coffee.bags[0].left(in: dose) == 0)
        #expect(coffee.remaining == 235)
        coffee.recordBrew(brew, grams: nil, bag: bag.id, container: dose.id)
        #expect(coffee.remaining == 250)
        let used = BrewCoffee(coffee, bag: coffee.bags[0], container: dose.id, on: Day("2026-12-01")!)
        #expect(used.fromFrozen && used.daysSinceRoast == 30 && used.daysFrozen == 21)
    }

    @Test func `days in the freezer are told apart, and never counted twice`() {
        let spans = [Freeze(from: Day("2026-11-11")!, to: Day("2026-11-21")!), Freeze(from: Day("2026-11-15")!, to: Day("2026-11-25")!), Freeze(from: Day("2026-12-01")!)]
        let age = Age(roasted: roast, frozen: spans, on: Day("2026-12-11")!)!
        #expect(age.total == 40 && age.frozen == 24 && age.outside == 16 && age.isFrozen)
        #expect(Age(roasted: nil, frozen: spans) == nil)
        #expect(Age(roasted: Day("2027-01-01")!, frozen: [], on: roast) == nil)
    }

    @Test func `doses taken from a frozen bag remember its time in the freezer`() throws {
        var bag = Bag(roasted: roast, grams: 200)
        try bag.setFrozen(true, container: nil, on: Day("2026-11-05")!)
        try bag.divide(into: 1, of: 20, style: .tube, on: Day("2026-11-15")!, freeze: false)
        #expect(bag.age(of: bag.containers[0].id, on: Day("2026-11-20")!)?.frozen == 10)
        #expect(bag.age(of: nil, on: Day("2026-11-20")!)?.frozen == 15)
        try bag.setFrozen(false, container: nil, on: Day("2026-11-20")!)
        #expect(!bag.isFrozen())
        #expect(throws: InventoryProblem.datesOutOfOrder) { try bag.setFrozen(true, container: nil, on: Day("2026-11-10")!) }
    }

    @Test(arguments: [(true, 250.0 - 5), (false, 250.0 - 15)]) func `removing a container puts the rest back or not`(back: Bool, left: Double) throws {
        var bag = Bag(grams: 250)
        try bag.divide(into: 1, of: 15, style: .tube, freeze: false)
        let id = bag.containers[0].id
        bag.uses.append(Use(grams: 5, reason: .brew, container: id))
        try bag.remove(container: id, puttingBack: back)
        #expect(bag.remaining == left && bag.loose == left && bag.containers.isEmpty)
    }

    @Test func `a correction sets what is left and keeps the history`() throws {
        var bag = Bag(grams: 250)
        bag.uses.append(Use(grams: 15, reason: .brew))
        try bag.correct(container: nil, to: 200)
        #expect(bag.loose == 200 && bag.uses.count == 2)
        var unknown = Bag()
        #expect(unknown.remaining == nil)
        unknown.uses.append(Use(grams: 15, reason: .brew))
        #expect(unknown.remaining == nil)
        try unknown.correct(container: nil, to: 80)
        #expect(unknown.loose == 80)
    }

    @Test(arguments: ["2026-02-30", "2026-13-01", "26-01-01", "yesterday", ""]) func `days that don't exist are refused`(text: String) { #expect(Day(text) == nil) }
    @Test func `days count over a leap year`() { #expect(Day("2028-02-28")!.days(until: Day("2028-03-01")!) == 2); #expect(Day("2026-12-31")!.adding(days: 1) == Day("2027-01-01")) }
}

struct RecipeTests {
    @Test func `the two first recipes are exactly as written`() {
        let r = Seeds.recipes
        #expect(r.allSatisfy { $0.problems().isEmpty && $0.dose == 15 && $0.water == 240 && $0.ratio == 16 && $0.time == Span(150, 195) })
        #expect(r.map(\.name) == ["three clear pours", "sweet and slow"] && r.allSatisfy { $0.coffee == nil })
        #expect(r[0].temperature == 98 && r[0].setup.grind == "58" && r[0].validated)
        #expect(r[1].temperature == 92 && r[1].setup.grind == "57" && !r[1].validated && r[1].source.kind == .ai)
        func pours(_ r: Recipe) -> [[Double]] { r.plan().filter { $0.step.kind == .pour }.map { [$0.start, $0.end, $0.to, $0.step.flow!.target] } }
        #expect(pours(r[0]) == [[0, 10, 50, 5], [40, 60, 150, 5], [70, 88, 240, 5]])
        #expect(pours(r[1]) == [[0, 10, 50, 5], [45, 65, 150, 5], [75, 93, 240, 5]])
        func swirls(_ r: Recipe) -> [Double] { r.steps.filter { $0.kind == .handsOn }.map { $0.start! } }
        #expect(swirls(r[0]) == [10, 88] && swirls(r[1]) == [10, 93])
    }

    @Test func `missing times are worked out from flow and weight`() {
        var r = Recipe(name: "x", dose: 15); r.water = 100
        var a = Step(.pour, target: 40); a.flow = FlowTarget(4)
        var b = Step(.pour, target: 100); b.flow = FlowTarget(6)
        r.steps = [a, Step(.wait, duration: 20), b, Step(.drawdown)]
        #expect(r.plan().map(\.start) == [0, 10, 30, 40])
        #expect(r.problems().isEmpty)
    }

    @Test func `impossible recipes say what is wrong`() {
        var r = Recipe(name: " ", dose: 0); r.water = 300; r.temperature = 300
        r.steps = [Step(.pour, start: 10, target: 100), Step(.pour, start: 5, target: 50), Step(.pour), Step(.handsOn)]
        #expect(r.problems().count >= 7)
    }

    @Test func `a new version is a whole recipe that points to the old one`() {
        let old = Seeds.recipes[0], new = old.nextVersion()
        #expect(new.id != old.id && new.version == 2 && new.parent?.id == old.id && !new.validated && new.steps.count == old.steps.count && new.setup == old.setup)
    }

    @Test func `a curve follows its points`() {
        let c = Curve([.init(0, 2), .init(10, 6), .init(10, 5), .init(20, 3)])
        #expect(c.value(at: -1) == 2 && c.value(at: 5) == 4 && c.value(at: 15) == 4 && c.value(at: 99) == 3)
        #expect(Curve([]).value(at: 1) == nil)
    }

    @Test func `extraction needs a measured strength and a weighed cup`() {
        var b = Brew(); b.dose = 15; b.finalWeight = 240; b.tds = 1.4
        #expect(b.extraction == nil)
        b.beverage = 210
        #expect(abs(b.extraction! - 19.6) < 0.001)
        b.beverage = nil; b.method = .soup; b.finalWeight = 45; b.tds = 6
        #expect(abs(b.extraction! - 18) < 0.001)
    }
}
