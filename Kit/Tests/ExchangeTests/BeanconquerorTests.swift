@testable import Exchange
import Brewing
import Foundation
import Model
import Testing

/// A made-up export in the shape another app writes. Nothing in it comes from a real one.
@Suite struct FromBeanconqueror {
    static func id(_ n: Int) -> String { "00000000-0000-4000-8000-" + String(repeating: "0", count: 12 - "\(n)".count) + "\(n)" }
    static func config(_ n: Int, _ day: Int = 0) -> String { "\"config\": {\"uuid\": \"\(id(n))\", \"unix_timestamp\": \(1_700_000_000 + day * 86400)}" }
    static let beans = """
    {\(config(1)), "name": "Example Washed", "roaster": "Test Roastery", "roastingDate": "2023-11-01T12:00:00.000Z", "buyDate": "", "weight": 250, "cost": 14.5, "finished": false, "decaffeinated": false, "favourite": true,
     "aromatics": "peach, jasmine", "note": "my note", "roast": "City+ Roast", "bean_roasting_type": "Omni", "beanMix": "Single Origin", "rating": 4, "url": "", "cupping_points": "86", "attachments": ["photo.jpg"],
     "bean_information": [{"country": "Colombia", "region": "", "farm": "Example Farm", "farmer": "", "elevation": "1.800-2.000 m", "harvest_time": "", "variety": "Chiroso", "processing": "washed", "certification": "", "percentage": 0}]},
    {\(config(2, 1)), "name": "Frozen One", "roaster": "Test Roastery", "roastingDate": "2023-11-02", "weight": 100, "finished": false, "decaffeinated": true, "frozenGroupId": "\(id(90))", "attachments": [], "beanMix": "Blend",
     "bean_information": [{"country": "Brazil", "percentage": 60}, {"country": "Ethiopia", "processing": "natural", "percentage": 40}]},
    {\(config(3, 2)), "name": "Frozen One", "roaster": "Test Roastery", "roastingDate": "2023-11-02", "weight": 18, "finished": true, "frozenGroupId": "\(id(90))", "frozenDate": "2023-11-05", "unfrozenDate": "2023-11-20", "frozenStorageType": "TUBE", "frozenId": "A1"},
    {\(config(4, 2)), "name": "Frozen One", "roaster": "Test Roastery", "roastingDate": "2023-11-02", "weight": 18, "finished": false, "frozenGroupId": "\(id(90))", "frozenDate": "2023-11-05", "unfrozenDate": "", "frozenStorageType": "UNKNOWN", "frozenId": "A2"},
    {\(config(5, 40)), "name": "example washed", "roaster": "Test Roastery", "roastingDate": "2023-12-20", "weight": 250, "finished": false}
    """
    static func brew(_ n: Int, day: Int = 5, _ rest: String) -> String { "{\(config(n, day)), \"mill\": \"\(id(20))\", \(rest)}" }
    static let brews = [
        brew(100, "\"bean\": \"\(id(1))\", \"method_of_preparation\": \"\(id(30))\", \"method_of_preparation_tools\": [\"\(id(32))\"], \"water\": \"\(id(40))\", \"grind_size\": \"5.2\", \"grind_weight\": 15, \"brew_temperature\": 94, \"brew_time\": 185, \"brew_time_milliseconds\": 400, \"brew_quantity\": 250, \"brew_quantity_type\": \"GR\", \"brew_beverage_quantity\": 215, \"tds\": 1.4, \"rating\": 8, \"note\": \"clean\", \"coffee_blooming_time\": 45, \"coordinates\": {\"latitude\": 12.345678, \"longitude\": 9.87}, \"flow_profile\": \"brews/x_flow_profile.json\", \"cupped_flavor\": {\"predefined_flavors\": {\"12\": true, \"40\": true}, \"custom_flavors\": [\"peach\"]}, \"cupping\": {\"body\": 7, \"sweetness\": 0, \"notes\": \"\"}"),
        brew(101, "\"bean\": \"\(id(3))\", \"method_of_preparation\": \"\(id(31))\", \"grind_weight\": 17.8, \"bean_weight_in\": 18, \"brew_time\": 0, \"brew_quantity\": 0, \"brew_beverage_quantity\": 36, \"coffee_first_drip_time\": 6, \"rating\": 0, \"tds\": 0"),
        brew(102, day: 6, "\"bean\": \"\(id(1))\", \"method_of_preparation\": \"\(id(31))\", \"grind_weight\": 18, \"brew_time\": 28, \"brew_quantity\": 40"),
    ]
    static func file(_ brews: [String] = brews, settings: String = "{\"brew_rating\": 10, \"bean_rating\": 5, \"chatgpt_api_key\": \"made-up-hidden-word\"}") -> String {
        """
        {"BREWS": [\(brews.joined(separator: ","))], "BEANS": [\(beans)], "SETTINGS": [\(settings)], "GREEN_BEANS": [],
         "MILL": [{\(config(20)), "name": "Example Grinder", "note": "", "finished": false, "has_adjustable_speed": true}],
         "PREPARATION": [{\(config(30)), "name": "V60", "style_type": "POUR OVER", "type": "V60", "finished": false, "tools": [{\(config(32)), "name": "swirl stick", "archived": false}]}, {\(config(31)), "name": "Lever", "style_type": "ESPRESSO", "finished": true, "tools": []}],
         "WATER": [{\(config(40)), "name": "Tap", "general_hardness": 4, "general_hardness_type": "°dH", "total_alkalinity": 60, "total_alkalinity_type": "ppm as CaCO3", "calcium": 1, "calcium_type": "mmol/l", "magnesium": 0, "magnesium_type": "mg/l", "sodium": 10, "sodium_type": "Unkown", "tds": 120, "tds_type": "ppm"}]}
        """
    }
    func parcel(_ p: ImportPlan) throws -> Parcel { var out = Parcel(); for e in p.entries { out.add(try #require(e.item)) }; return out }
    func brew(_ p: Parcel, _ n: Int) throws -> Brew { try #require(p.brews.first { $0.id.uuidString == Self.id(n) }) }

    @Test func everythingFindsItsPlace() throws {
        let plan = Importer.plan(text(Self.file()), into: Parcel())
        #expect(plan.problems.isEmpty, "\(problems(plan))")
        #expect(plan.origin == "Beanconqueror"); #expect(plan.canImport)
        let p = try parcel(plan)
        let c = try #require(p.coffees.first { $0.id.uuidString == Self.id(1) }), bag = c.bags[0]
        #expect(c.roasterNotes == ["peach", "jasmine"]); #expect(c.country == "Colombia"); #expect(c.farm == "Example Farm"); #expect(c.region == nil); #expect(c.altitude == Span(1800, 2000))
        #expect(c.meant == .both); #expect(c.roast == nil); #expect(c.favorite); #expect(!c.decaf)
        #expect(try #require(c.notes) == "my note\nroast: City+ Roast\ncupping points: 86\nyou gave it 4 of 5")
        #expect(bag.grams == 250); #expect(bag.price == 14.5); #expect(bag.purchased == nil); #expect(bag.remaining == 217)

        let b = try brew(p, 100)
        #expect(b.method == .pourOver); #expect(b.dose == 15); #expect(b.finalWeight == 250); #expect(b.beverage == 215); #expect(b.duration == 185.4); #expect(b.setup.grind == "5.2"); #expect(b.temperature == 94)
        #expect(b.grinder?.name == "Example Grinder"); #expect(b.brewer?.name == "V60"); #expect(b.water?.name == "Tap"); #expect(b.setup.accessories.map(\.name) == ["swirl stick"])
        #expect(b.coffee?.bag == bag.id); #expect(b.recordedIn == "Beanconqueror"); #expect(b.recipe == nil)
        #expect(b.tasting?.enjoyment == 8); #expect(b.tasting?.words == ["peach"]); #expect(try #require(b.tasting?.notes) == "cupping: body 7\n8 of 10 in Beanconqueror")
        #expect(b.notes == "clean\nbloom 45 s")
        #expect(p.brews.liked(with: c.id, isShot: false)?.id == b.id)
    }

    @Test func nothingFilledInIsNeverZero() throws {
        let p = try parcel(Importer.plan(text(Self.file()), into: Parcel())), b = try brew(p, 101)
        #expect(b.method == .espresso); #expect(b.finalWeight == 36); #expect(b.duration == 0); #expect(b.tds == nil); #expect(b.tasting == nil); #expect(b.setup.grind == nil); #expect(b.temperature == nil)
        #expect(b.events.map(\.at) == [6])
        // An old shot's one amount can be either, so it isn't shown as coffee in the cup.
        let old = try brew(p, 102)
        #expect(old.finalWeight == nil); #expect(old.notes == "amount 40 g")
    }

    @Test func numbersSayWhereTheyComeFrom() throws {
        let p = try parcel(Importer.plan(text(Self.file()), into: Parcel()))
        let without = Analysis(brew: try brew(p, 101), recording: Recording()).metrics
        #expect(!without.contains { $0.id == "time" }); #expect(without.first { $0.id == "yield" }?.how == "as it was written down in Beanconqueror"); #expect(without.first { $0.id == "firstDrip" }?.value == 6)
        #expect(Analysis(brew: try brew(p, 100), recording: Recording()).metrics.first { $0.id == "time" }?.value == 185.4)
    }

    @Test func frozenPortionsAreInTheirBag() throws {
        let p = try parcel(Importer.plan(text(Self.file()), into: Parcel()))
        #expect(p.coffees.count == 3)
        let c = try #require(p.coffees.first { $0.id.uuidString == Self.id(2) }), bag = c.bags[0]
        #expect(c.decaf); #expect(c.parts.map(\.country) == ["Brazil", "Ethiopia"]); #expect(c.parts.map(\.share) == [60, 40]); #expect(c.country == nil)
        // Freezing took the portions off the bag's weight, so together they are what was bought.
        #expect(bag.grams == 136); #expect(bag.loose == 100); #expect(bag.finished == nil)
        #expect(bag.containers.map(\.name) == ["A1", "A2"]); #expect(bag.containers.map(\.style) == [.tube, .dose])
        #expect(bag.containers[0].frozen == [Freeze(from: Day(year: 2023, month: 11, day: 5), to: Day(year: 2023, month: 11, day: 20))]); #expect(bag.containers[1].frozen[0].to == nil)
        #expect(bag.left(in: bag.containers[0]) == 0); #expect(bag.left(in: bag.containers[1]) == 18)
        #expect(try brew(p, 101).coffee?.container == bag.containers[0].id)
    }

    @Test func waterKeepsItsMeaning() throws {
        let w = try #require(try parcel(Importer.plan(text(Self.file()), into: Parcel())).waters.first)
        #expect(w.calcium == 40.08); #expect(w.magnesium == nil); #expect(w.sodium == nil); #expect(w.notes == "sodium 10, without a unit")
        #expect(w.hardness == 71.39); #expect(w.alkalinity == 60); #expect(w.basis == "ppm as CaCO3"); #expect(w.dissolvedSolids == 120)
    }

    @Test func purchasesOfOneCoffeeCanBeJoined() throws {
        let apart = Importer.plan(text(Self.file()), into: Parcel())
        #expect(apart.twins == 1)
        let p = try parcel(Importer.plan(text(Self.file()), into: Parcel(), joining: true))
        #expect(p.coffees.count == 2)
        let c = try #require(p.coffees.first { $0.id.uuidString == Self.id(1) })
        #expect(c.bags.count == 2); #expect(c.favorite); #expect(c.name == "example washed"); #expect(c.bags[0].notes?.hasPrefix("my note") == true)
        let used = p.brews.compactMap { $0.coffee?.id }, known = p.coffees.map(\.id)
        #expect(used.allSatisfy { known.contains($0) })
    }

    @Test func aSecondTimeOnlyBringsWhatIsNew() throws {
        var mine = try parcel(Importer.plan(text(Self.file()), into: Parcel()))
        let again = Importer.plan(text(Self.file()), into: mine)
        #expect(again.entries.allSatisfy { $0.status == .identical }); #expect(!again.canImport)
        // What was changed here stays as it is.
        mine.brews[0].notes = "changed here"
        let later = Importer.plan(text(Self.file(Self.brews + [Self.brew(103, day: 9, "\"grind_weight\": 12")])), into: mine)
        #expect(later.entries.filter { $0.choice != .skip }.map(\.kind) == [.brew])
        #expect(try later.changes().count == 1)
    }

    @Test func longListsGoOnInOtherFiles() throws {
        let zip = try Zip.make([("Beanconqueror.json", text(Self.file([Self.brews[0]]))), ("Beanconqueror_Brews_1.json", text("[\(Self.brews[1])]")), ("Beanconqueror_Brews_2.json", text("[\(Self.brews[2])]"))])
        #expect(try parcel(Importer.plan(zip, into: Parcel())).brews.count == 3)
        let folder = try Zip.make([("backup/Beanconqueror.json", text(Self.file([Self.brews[0]]))), ("backup/Beanconqueror_Brews_1.json", text("[\(Self.brews[1])]"))])
        #expect(try parcel(Importer.plan(folder, into: Parcel())).brews.count == 2)
        #expect(!Importer.plan(try Zip.make([("Beanconqueror.json", text(Self.file())), ("Beanconqueror_Brews_1.json", text("[{"))]), into: Parcel()).canImport)
    }

    /// Keys, tokens and places never reach anything that is shown, stored or copied.
    @Test func secretsAndPlacesStayBehind() throws {
        let plan = Importer.plan(text(Self.file()), into: Parcel()), out = String(decoding: try Exporter.json(try parcel(plan)), as: UTF8.self)
        for word in ["made-up-hidden-word", "chatgpt", "12.345678", "9.87"] { #expect(!out.contains(word)); #expect(!plan.report.contains(word)); #expect(!plan.issues.contains { $0.text.contains(word) }) }
        #expect(plan.issues.contains { $0.text.contains("one picture") }); #expect(plan.issues.contains { $0.text.contains("graph") }); #expect(plan.issues.contains { $0.text.hasPrefix("2 flavors") })
    }

    @Test func oddFilesDoNotCrash() throws {
        for s in ["{\"BREWS\": [], \"BEANS\": []}", "{\"BREWS\": [null, 3, {}], \"BEANS\": [null, {}, {\"weight\": \"12,5\"}], \"MILL\": [[]], \"PREPARATION\": [\"x\"], \"WATER\": [{}], \"SETTINGS\": \"x\"}"] { _ = Importer.plan(text(s), into: Parcel(), joining: true) }
        // Without the highest rating it is the usual 5.
        let b = try #require(try parcel(Importer.plan(text(Self.file([Self.brew(7, "\"rating\": 4")], settings: "")), into: Parcel())).brews.first)
        #expect(b.tasting?.enjoyment == 8)
    }

    @Test func manyBrewsAreReadQuickly() throws {
        let start = Date.now, plan = Importer.plan(text(Self.file((1000..<2500).map { Self.brew($0, Self.brews[0].split(separator: ", ", maxSplits: 3).last.map(String.init)!.dropLast().description) })), into: Parcel())
        #expect(plan.entries.count { $0.kind == .brew } == 1500); #expect(Date.now.timeIntervalSince(start) < 20)
    }

    @Test(arguments: ["1850", "1800-2000 m", "1.900 masl", "1,700–1,900"]) func metres(_ s: String) { #expect(Beanconqueror.metres(s) != nil) }
    @Test(arguments: ["6000 ft", "high", "1, 2, 3", ""]) func notMetres(_ s: String) { #expect(Beanconqueror.metres(s) == nil) }
}
