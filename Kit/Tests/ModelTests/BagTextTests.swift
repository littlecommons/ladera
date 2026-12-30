import Foundation
@testable import Model
import Testing

struct BagTextTests {
    let today = Day(year: 2026, month: 12, day: 29)

    @Test func `a plain bag is read without any headings`() {
        let b = BagText([.init("Sample Roasters", size: 5), .init("Test Lot Cedro", size: 7), .init("Colombia, Huila", size: 4), .init("washed, Caturra", size: 4), .init("1750 masl", size: 4), .init("plum, panela", size: 4), .init("roasted 18.12.2026", size: 3), .init("250 g", size: 4)], today: today)
        #expect(b.roaster == "Sample Roasters" && b.name == "Test Lot Cedro" && b.country == "Colombia" && b.region == "Huila")
        #expect(b.process == "washed" && b.variety == "Caturra" && b.altitude == Span(1750, 1750) && b.notes == ["plum", "panela"])
        #expect(b.roasted == Day(year: 2026, month: 12, day: 18) && b.grams == 250 && b.rest.isEmpty)
    }

    @Test func `headings can stand beside or above what they name`() {
        let b = BagText(["ORIGIN", "Yirgacheffe, Ethiopia", "Producer: Made Up Person", "Varietal", "Pink Bourbon", "Process: Anaerobic Natural", "Elevation 1,900-2,100m", "Tasting notes: jasmine / honey / black tea", "Roast date: Dec 3, 2026", "Best before 03.12.2027", "Net Wt 8.8 oz"].map { .init($0) }, today: today)
        #expect(b.country == "Ethiopia" && b.region == "Yirgacheffe" && b.producer == "Made Up Person" && b.variety == "Pink Bourbon")
        #expect(b.process == "anaerobic natural" && b.altitude == Span(1900, 2100) && b.notes == ["jasmine", "honey", "black tea"])
        #expect(b.roasted == Day(year: 2026, month: 12, day: 3) && b.grams == 249 && b.name == nil)
    }

    @Test func `what isn't clear stays with the person`() {
        #expect(BagText.day(in: "03/04/2026", today: today) == nil)
        #expect(BagText.day(in: "01/12/2026", today: today) == nil)
        #expect(BagText.day(in: "18/12/2026", today: today) == Day(year: 2026, month: 12, day: 18))
        #expect(BagText.day(in: "18.12.2027", today: today) == nil)
        let b = BagText([.init("Big Name", size: 9), .init("brewed with care", size: 2), .init("Best before 18.12.2026", size: 2), .init("filter", size: 3)], today: today)
        #expect(b.name == "Big Name" && b.rest == ["brewed with care", "filter"] && b.roasted == nil && b.notes.isEmpty)
    }

    @Test func `nothing already written is replaced`() {
        var c = Coffee(name: "Mine"), bag = Bag(grams: 100); c.country = "Kenya"
        BagText(["Other", "Colombia", "250 g", "washed"].map { .init($0) }, today: today).fill(&c, &bag)
        #expect(c.name == "Mine" && c.country == "Kenya" && bag.grams == 100 && c.process == "washed")
    }
}
