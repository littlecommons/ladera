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

    @Test func `decaf, the roast and what it is for are read when the bag says them clearly`() {
        func read(_ lines: String...) -> BagText { BagText(lines.map { .init($0) }, today: today) }
        let a = read("Big Name", "Decaf", "medium-light roast", "roasted for espresso", "Colombia"); #expect(a.decaf && a.roast == .mediumLight && a.meant == .espresso && a.process == nil && a.rest.isEmpty && a.name == "Big Name")
        #expect(read("Roast: Medium").roast == .medium && read("Roast level", "dark").roast == .dark && read("omni roast").meant == .both && read("dark roast for filter").meant == .filter)
        // Words that could be something else stay with the person.
        #expect(read("Name", "dark chocolate, medium body").roast == nil && read("Light Roasters Co").roast == nil && read("Name", "espresso").meant == nil && !read("Name", "washed").decaf)
        #expect(read("roast date 18.12.2026").roasted != nil && read("Decaf Huila, washed").decaf)
        var c = Coffee(name: "Mine"), bag = Bag(); c.roast = .dark; a.fill(&c, &bag); #expect(c.decaf && c.roast == .dark && c.meant == .espresso)
    }

    @Test func `a blend keeps its parts and an older coffee has none`() throws {
        var c = Coffee(name: "Blend"); c.parts = [BlendPart(country: "Colombia", share: 60), BlendPart()]; c.parts[0].process = "washed"; c.roast = .medium
        let back = try JSON.decoder().decode(Coffee.self, from: JSON.encoder().encode(c)); #expect(back.parts == c.parts && back.roast == .medium && !back.decaf)
        #expect(c.parts[0].words == "60 % Colombia, washed" && c.parts[1].isEmpty)
        let plain = String(decoding: try JSON.encoder().encode(Coffee(name: "x")), as: UTF8.self); #expect(!plain.contains("parts") && !plain.contains("decaf") && !plain.contains("roast\""))
    }

    @Test func `the brew liked most is the latest of the best, and never a pretend one`() {
        let id = UUID()
        func brew(_ e: Double?, _ day: Double, shot: Bool = false, simulated: Bool = false) -> Brew { var b = Brew(); b.coffee = BrewCoffee(name: "x"); b.coffee?.id = id; b.method = shot ? .espresso : .pourOver; b.started = Date(timeIntervalSince1970: day * 86400); b.simulated = simulated; if let e { b.tasting = Tasting(); b.tasting?.enjoyment = e }; return b }
        let all = [brew(8, 1), brew(8, 3), brew(6, 4), brew(nil, 5), brew(10, 6, simulated: true), brew(4, 7, shot: true)]
        #expect(all.liked(with: id, isShot: false)?.id == all[1].id && all.liked(with: id, isShot: true) == nil && all.liked(with: UUID(), isShot: false) == nil)
    }
}
