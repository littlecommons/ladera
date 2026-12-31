import CoreGraphics
import Foundation
import ImageIO
import Simulation
import Testing
import UniformTypeIdentifiers
@testable import Exchange
import Model
import Storage

func seeds() -> Parcel {
    var p = Parcel()
    p.coffees = Seeds.coffees; p.recipes = Seeds.recipes; p.grinders = Seeds.grinders; p.brewers = Seeds.brewers; p.waters = Seeds.waters; p.collections = Seeds.collections; p.accessories = Seeds.accessories; p.vessels = Seeds.vessels
    // The starting recipes name no coffee. Here someone has chosen one for each.
    for i in 0..<2 { p.recipes[i].coffee = Link(id: p.coffees[i].id, name: p.coffees[i].name) }
    return p
}

func picture(_ size: Int = 300) -> Data {
    let c = CGContext(data: nil, width: size, height: size / 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 0.9, green: 0.7, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 20, y: 20, width: size / 2, height: size / 3))
    let out = NSMutableData(), d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 4.6, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
    CGImageDestinationFinalize(d)
    return out as Data
}

/// Something of every kind, with everything filled in.
func full() throws -> Parcel {
    var p = seeds()
    let result = Rehearsal.perform(Seeds.recipes[0])
    var brew = result.run.result(into: Brew()); brew.recipe = Seeds.recipes[0]; brew.dose = 15; brew.temperature = 98; brew.simulated = true
    brew.grinder = Seeds.grinders[0]; brew.brewer = Seeds.brewers[0]; brew.water = Seeds.waters[0]
    var coffee = p.coffees[0], bag = Bag(roasted: Day("2026-11-20"), grams: 250); bag.price = 28; bag.currency = "USD"
    try bag.divide(into: 3, of: 15, style: .dose, on: Day("2026-12-01")!, freeze: true, name: "dose")
    let container = bag.containers[0].id
    coffee.bags = [bag]; coffee.recordBrew(brew.id, grams: 15, bag: bag.id, container: container)
    coffee.pictures = [Picture(caption: "the bag, \"front\"")]; coffee.altitude = Span(1900, 2200)
    p.coffees[0] = coffee
    brew.coffee = BrewCoffee(coffee, bag: coffee.bags[0], container: container)
    var t = Tasting(); t[.sweetness] = 8.5; t[.clarity] = 9; t.enjoyment = 9; t.words = ["lemon", "té, limón"]; t.hot = "floral"; brew.tasting = t; brew.tds = 1.38; brew.beverage = 208
    brew.pictures = [Picture()]; brew.notes = "one of the best.\nline two, with a comma"
    p.brews = [brew]; p.recordings[brew.id] = result.run.recording
    p.brewers[0].pictures = [Picture()]
    for id in p.pictureIDs { p.pictures[id] = Pictures.prepare(picture()) }
    var shot = Recipe(name: "slow ramp", method: .espresso, dose: 18); shot.yield = 45; shot.source = Source(.ai)
    var stage = Step(.stage, name: "press", duration: 6); stage.pressure = Curve(along: .yield, [.init(0, 2), .init(20, 8.5)], tolerance: 0.4); stage.advance = .pressure; stage.advancePressure = 8
    shot.steps = [stage]; p.recipes.append(shot)
    p.devices = [Device(name: "my scale", model: .timemoreDot)]
    p.devices[0].firmware = "v1.0.4"
    // Everything a variation and the things around a brew can say.
    var v = Variation(of: p.recipes[0]); v.number = 4; v.collection = Link(id: p.collections[0].id, name: p.collections[0].name); v.coffee = Link(id: coffee.id, name: coffee.name)
    v.dose = 15.5; v.water = 250; v.temperature = 96; v.time = Span(160, 200); v.setup.grind = "56"; v.source = Source(.ai, credit: "x"); v.notes = "hotter"
    var c = StepChange(Seeds.recipes[0].steps[2].id); c.duration = 30; c.name = "long bloom"; v.steps = [c]
    var skip = StepChange(Seeds.recipes[0].steps[6].id); skip.skip = true; v.steps.append(skip)
    var whole = Variation(of: p.recipes[0]); whole.name = "one pour"; whole.ownSteps = [Step(.pour, duration: 40, target: 240)]
    p.variations = [v, whole]
    p.brews[0].variation = Link(id: v.id, name: v.title); p.brews[0].changes = [FieldChange("temperature", from: "98 °C", to: "96 °C")]
    p.brews[0].cupWeight = CupWeight(vessel: Link(id: p.vessels[0].id, name: "glass server"), full: 610, empty: 402); p.brews[0].tdsMeter = Link(id: p.accessories[2].id, name: "strength meter")
    p.brews[0].setup.slowFeeding = SlowFeeding(p.accessories[0]); p.brews[0].setup.accessories = [UsedAccessory(p.accessories[1])]
    var free = Brew(); free.method = .espresso; free.targetRatio = 2; free.dose = 18; free.setup.preinfusion = 8; free.setup.pressure = 6; p.brews.append(free)
    p.coffees[0].bags[0].color = RoastColor(value: 78, scale: "Agtron Gourmet", isGround: true, meter: Link(name: "a meter"))
    return p
}

func text(_ s: String) -> Data { Data(s.utf8) }
func problems(_ p: ImportPlan) -> String { p.problems.map { "\($0.place): \($0.text)" }.joined(separator: " | ") }

@Suite struct RoundTrips {
    @Test(arguments: [true, false]) func everythingSurvives(zipped: Bool) async throws {
        let mine = try full()
        let data = zipped ? try Exporter.zip(mine) : try Exporter.json(mine)
        let plan = Importer.plan(data, into: Parcel())
        #expect(plan.problems.isEmpty, "\(problems(plan))")
        #expect(plan.entries.count == mine.count)
        #expect(plan.entries.allSatisfy { $0.status == .new })
        #expect(plan.entries.flatMap(\.issues).filter { $0.level == .warning && !$0.place.contains("pictures") }.isEmpty)

        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        let undo = try await store.apply(try plan.changes())
        #expect(try await store.all(Recipe.self).items.sorted { $0.name < $1.name } == mine.recipes.sorted { $0.name < $1.name }.map(same))
        #expect(try await store.all(Collection.self).items == mine.collections.map(same))
        let coffees = try await store.all(Coffee.self).items
        var expected = mine.coffees.map(same)
        if !zipped { expected[0].pictures = [] }
        #expect(coffees.sorted { $0.name < $1.name } == expected.sorted { $0.name < $1.name })
        let brew = try #require(try await store.item(Brew.self, mine.brews[0].id))
        #expect(brew.variation == mine.brews[0].variation && brew.changes == mine.brews[0].changes && brew.cupWeight == mine.brews[0].cupWeight && brew.setup == mine.brews[0].setup && brew.tdsMeter == mine.brews[0].tdsMeter)
        #expect(try await store.item(Brew.self, mine.brews[1].id)?.targetRatio == 2)
        #expect(try await store.all(Variation.self).items.sorted { $0.title < $1.title } == mine.variations.map(same))
        #expect(try await store.all(Vessel.self).items.count == 2)
        #expect(try await store.all(Accessory.self).items.count == 3)
        #expect(brew.tasting == mine.brews[0].tasting && brew.events == mine.brews[0].events && brew.recipe == same(mine.brews[0].recipe!))
        #expect(try await store.recording(for: brew.id) == mine.recordings[brew.id])
        #expect(try await store.pictureIDs().count == (zipped ? 3 : 0))
        if zipped { #expect(try await store.picture(mine.coffees[0].pictures[0].id) == mine.pictures[mine.coffees[0].pictures[0].id]) }
        // And away again, all of it.
        try await store.apply(undo)
        #expect(try await store.all(Coffee.self).items.isEmpty)
        #expect(try await store.pictureIDs().isEmpty)
    }

    /// Through JSON once, so times have the precision they are stored with.
    func same<T: Item>(_ item: T) -> T { try! JSON.decoder().decode(T.self, from: JSON.encoder().encode(item)) }

    @Test func importingYourOwnFileAgainChangesNothing() throws {
        let mine = try full()
        let plan = Importer.plan(try Exporter.zip(mine), into: mine)
        #expect(plan.entries.allSatisfy { $0.status == .identical }, "\(plan.entries.filter { $0.status != .identical }.map { ($0.title, $0.differences) })")
        #expect(try plan.changes().isEmpty)
        #expect(!plan.canImport)
    }

    @Test func emptyAndUnfinishedItemsComeBack() throws {
        var p = Parcel()
        var r = Recipe(name: "", dose: 0); r.steps = [Step(.pour)]
        var hollow = Recipe(name: "only a name", method: .custom, dose: 0); hollow.steps = []
        var curve = Recipe(name: "empty curve", method: .lever, dose: 14); var s = Step(.stage); s.pressure = Curve([]); curve.steps = [s]
        p.recipes = [r, hollow, curve]; p.coffees = [Coffee(name: "")]; p.brews = [Brew()]; p.collections = [Collection(name: "x")]
        let plan = Importer.plan(try Exporter.json(p), into: Parcel())
        #expect(plan.problems.isEmpty, "\(problems(plan))")
        #expect(plan.entries.count == 6)
    }

    @Test func aSummaryIsSmallAndLeavesTheRecordingAlone() throws {
        let mine = try full()
        var one = Parcel(); one.brews = [mine.brews[0]]; one.recordings = mine.recordings
        let data = try Exporter.json(one, readings: .summary), words = String(decoding: data, as: UTF8.self)
        #expect(data.count < 90_000)
        #expect(words.contains("thinned") && words.contains("\"nature\": \"calculated\"") && !words.contains("\"recording\""))
        let plan = Importer.plan(data, into: Parcel())
        #expect(plan.problems.isEmpty)
        #expect(try plan.changes().count == 1)
    }

    @Test func numbersAndTimesNeverDrift() throws {
        for n in [0.1 + 0.2, 412.72000000000003, 1e-9, -0.05, 123456789.125, 5e20] { #expect(try JSONValue(data: JSONValue.array([.number(n)]).data()) == .array([.number(n)])) }
        for k in 0..<500 { let once = JSON.string(Date(timeIntervalSince1970: 1_790_000_000 + Double(k) * 0.0137)); #expect(JSON.string(JSON.date(once)!) == once) }
        let odd = JSONValue.object(["a\"\\\n\u{1}é🫖": .string("\t/")])
        #expect(try JSONValue(data: odd.data(pretty: true)) == odd)
        #expect(try JSONValue(data: text(#"["\ud83e\uded6\u00e9"]"#)) == .array([.string("🫖é")]))
        #expect(throws: JSONMistake(line: 3, text: "a comma or } is missing")) { try JSONValue(data: text("{\n\"a\": 1\n\"b\": 2}")) }
        #expect(throws: JSONMistake.self) { try JSONValue(data: text(String(repeating: "[", count: 100_000))) }
    }

    @Test func devicesLeaveWithoutWhatOnlyThisPhoneKnows() throws {
        var p = Parcel(); var d = Device(name: "scale", model: .bookooUltra); d.peripheral = UUID(); d.readingChecked = .now; p.devices = [d]
        let words = String(decoding: try Exporter.json(p), as: UTF8.self)
        #expect(!words.contains("peripheral") && !words.contains("readingChecked"))
    }

    @Test func tablesAndWords() throws {
        let mine = try full(), brew = mine.brews[0], rec = mine.recordings[brew.id]!
        let rows = Exporter.csv(brew, rec).split(separator: "\n")
        #expect(rows.count == rec.weight.count + 1)
        #expect(rows.allSatisfy { $0.split(separator: ",", omittingEmptySubsequences: false).count == 8 })
        #expect(rows.contains { $0.hasSuffix("no,handsOn") })
        #expect(Exporter.csv(mine.brews).contains("\"one of the best.\nline two, with a comma\""))
        let words = Exporter.markdown(brew, rec)
        #expect(words.contains("simulated") && words.contains("## pours") && words.contains("lemon"))
        #expect(Exporter.markdown(Seeds.recipes[0]).contains("0:40 · second pour, to 150 g, at 5 g/s"))
    }
}

@Suite struct WrittenByAssistants {
    @Test func theNamesOfTheEquipmentGoAlong() throws {
        var p = Parcel()
        p.brewers = Preset.machines.compactMap { $0.item as? Brewer }.filter { $0.name == "Flair 58 Plus 2" || $0.name.contains("Bambino") }
        p.accessories = [Accessory(name: "roast meter", use: .colorMeter), Accessory(name: "my feeder", use: .slowFeeder)]
        #expect(p.brewers.count >= 2)
        let words = AssistantGuide.text(for: .recipe, with: p)
        #expect(words.contains("Flair 58 Plus 2 (espresso machine, lever, can set pressure") && words.contains("at most 120 ml") && words.contains("three lights about 95 °C") && words.contains("its water comes from a kettle") && words.contains("my feeder (slow feeder)"))
        #expect(!words.contains("roast meter") && !AssistantGuide.text(for: .coffee, with: p).contains("My equipment") && !AssistantGuide.text(for: .recipe, with: Parcel()).contains("My equipment"))
        // What is archived stays out.
        p.brewers[0].archived = .now
        #expect(AssistantGuide.equipment(p).count == p.brewers.count)
    }
    @Test func theGuidesOwnExampleWorks() throws {
        for task in AssistantGuide.Task.allCases where task != .variation {
            let plan = Importer.plan(text(AssistantGuide.text(for: task)), into: seeds())
            #expect(plan.problems.isEmpty, "\(problems(plan))")
            #expect(plan.entries.count == 1 && plan.entries[0].kind == .recipe)
            let r = try #require(plan.entries[0].item as? Recipe)
            #expect(r.problems().isEmpty && r.steps.count == 7)
            // Named equipment finds the person's own.
            #expect(r.setup.grinder?.id == Seeds.grinders[0].id)
        }
        let shot = Importer.plan(text(AssistantGuide.espressoExample), into: Parcel())
        #expect(shot.problems.isEmpty && (shot.entries[0].item as? Recipe)?.problems().isEmpty == true)
    }

    @Test func aStageCanEndInSeveralWays() throws {
        let plan = Importer.plan(text(#"{"format": "little-commons-coffee", "version": 2, "recipes": [{"name": "falling", "method": "lever", "dose": 18, "yield": 36, "steps": [{"kind": "stage", "name": "press", "until": [{"when": "pressureOver", "value": 8}, {"when": "time", "value": 12}]}, {"kind": "stage", "name": "let it fall", "until": [{"when": "pressureUnder", "value": 4}, {"when": "weight", "value": 30}]}, {"kind": "stage", "name": "finish", "target": 36, "advance": "weight"}]}]}"#), into: Parcel())
        #expect(problems(plan) == "")
        let r = try #require(plan.entries.first?.item as? Recipe)
        #expect(r.problems().isEmpty && r.steps.map(\.endings.words) == ["until 8 bar, or after 12 seconds", "until it falls under 4 bar, at 30 g, or after 15 seconds", "until 36 g are in the cup, or after 45 seconds"])
        // What an older ladera would follow.
        #expect(r.steps[0].advance == .pressure && r.steps[0].advancePressure == 8 && r.steps[1].advance == .weight && r.steps[1].target == 30)
        let words = Exporter.markdown(r); #expect(words.contains("falls under 4 bar"), "\(words)")
        let bad = Importer.plan(text(#"{"format": "little-commons-coffee", "version": 2, "recipes": [{"name": "x", "method": "lever", "dose": 18, "steps": [{"kind": "stage", "until": [{"when": "volume", "value": 8}]}]}]}"#), into: Parcel())
        #expect(!bad.entries[0].issues.isEmpty)
    }

    @Test func messyButClear() throws {
        let plan = Importer.plan(text("""
        Sure! Here is your recipe [adapted]:

        ```json
        {
          “format”: “little-commons-coffee”, "version": 1,
          // a light one
          "recipes": [{
            "Name": "évian, \\"soft\\"", "method": "pour-over", "dose": "15 g", "water": "240g", "temperature": "93,5 °C", "time": {"low": "2:30", "high": "3:10"},
            "steps": [
              {"kind": "Pour", "start": 0, "target": 50, "flow": 5, },
              {"kind": "hands_on", "action": "Swirl", "duration": "5 s"},
              {"kind": "pour", "start": "0:40", "target": "240 g"},
            ],
            "roast_level": "light",
            "setup": {"grinder": "DF83V, SSP MP"},
            "validated": true, "source": {"kind": "AI"},
          }],
        }
        ```
        Enjoy!
        """), into: seeds())
        #expect(plan.problems.isEmpty, "\(problems(plan))")
        let r = try #require(plan.entries.first?.item as? Recipe)
        #expect(r.name == "évian, \"soft\"" && r.dose == 15 && r.water == 240 && r.temperature == 93.5 && r.time == Span(150, 190))
        #expect(r.steps.map(\.kind) == [.pour, .handsOn, .pour] && r.steps[0].flow?.target == 5 && r.steps[2].start == 40)
        #expect(r.setup.grinder?.id == Seeds.grinders[0].id)
        #expect(!r.validated)
        let said = plan.entries[0].issues.map(\.place)
        #expect(said.contains("recipe 1, roast_level") && said.contains("recipe 1, validated") && said.contains("recipe 1, dose"))
    }

    @Test func whatIsWrongIsSaidAndNothingIsGuessed() throws {
        let plan = Importer.plan(text("""
        {"format":"little-commons-coffee","version":1,"recipes":[
          {"name":"a","method":"pourOver","dose":15,"water":240,"temperature":"200 °F","steps":[{"kind":"pour","target":240}]},
          {"name":"b","method":"aeropress","dose":15,"steps":[]},
          {"name":"c","method":"pourOver","steps":[{"kind":"pour","target":"plenty"}]},
          {"name":"fine","method":"pourOver","dose":15,"water":240,"steps":[{"kind":"pour","target":240,"duration":60}]}]}
        """), into: Parcel())
        #expect(plan.entries.map(\.status) == [.invalid, .invalid, .invalid, .new])
        let all = problems(plan)
        #expect(all.contains("recipe 1, temperature") && all.contains("recipe 2, method") && all.contains("recipe 3, dose: is missing") && all.contains("recipe 3, steps 1, target"))
        #expect(plan.report.contains("aeropress"))
        #expect(try plan.changes().count == 1)
    }

    @Test(arguments: [
        ("", "empty"), ("hello there", "no JSON"), ("{\"format\":\"little-commons-coffee\",\"version\":1,\"recipes\":[{\"name\":\"a", "cut off"),
        ("{\"format\":\"little-commons-coffee\",\"version\":9,\"recipes\":[]}", "newer"), ("{\"format\":\"beanconqueror\",\"version\":1}", "beanconqueror"),
        ("{\"format\":\"little-commons-coffee\",\"version\":1}", "doesn't hold any"), ("[1,2,3]", "anything this app knows"), ("{\"a\": tru}", "can't be fixed"), ("42", "any items"), ("null", "any items"),
    ]) func refusals(_ input: String, _ reason: String) {
        let plan = Importer.plan(text(input), into: Parcel())
        #expect(!plan.canImport)
        #expect(problems(plan).contains(reason), "\(problems(plan))")
    }

    @Test func aBareRecipeOrListIsRecognized() {
        #expect(Importer.plan(text(#"{"name":"a","method":"espresso","dose":18,"yield":36,"coffee":{"name":"x"},"steps":[]}"#), into: Parcel()).entries.map(\.kind) == [.recipe])
        #expect(Importer.plan(text(#"[{"name":"a","roaster":"Test Roastery"},{"name":"b","method":"turbo","dose":18,"steps":[]}]"#), into: Parcel()).entries.map(\.kind) == [.coffee, .recipe])
    }

    @Test func madeUpIdsAreJoinedUp() throws {
        let plan = Importer.plan(text(#"""
        {"format":"little-commons-coffee","version":1,
         "collections":[{"id":"cal","name":"calendar","entries":[{"number":1,"coffee":{"id":"c1","name":"Ana"}},{"number":2,"coffee":{"name":"Example Lot 1"}}]}],
         "coffees":[{"id":"c1","name":"Ana","roaster":"Test Roastery","bags":[{"id":"b","grams":250,"containers":[{"id":"t1","style":"dose","grams":15}],"uses":[{"day":"2026-12-01","grams":15,"reason":"brew","container":"t1"}]}]}]}
        """#), into: seeds())
        #expect(plan.problems.isEmpty, "\(problems(plan))")
        let coffee = try #require(plan.entries.compactMap { $0.item as? Coffee }.first), list = try #require(plan.entries.compactMap { $0.item as? Collection }.first)
        #expect(list.entries[0].coffee?.id == coffee.id)
        #expect(list.entries[1].coffee?.id == Seeds.coffees[0].id)
        #expect(coffee.bags[0].left(in: coffee.bags[0].containers[0]) == 0 && coffee.remaining == 235)
    }

    @Test func aRevisionShowsWhatChanges() throws {
        let old = Seeds.recipes[1]
        var new = old.nextVersion(); new.version = 1; new.temperature = 94; new.setup.grind = "56"; new.changes = "a little hotter and finer"
        var p = Parcel(); p.recipes = [new]
        let plan = Importer.plan(try Exporter.json(p), into: seeds()), e = plan.entries[0]
        #expect(e.status == .new && (e.item as? Recipe)?.version == 2)
        #expect(Set(e.differences.map(\.name)) == ["temperature", "grind"])
        // The old one is not among the changes.
        #expect(try plan.changes().count == 1)
    }
}

@Suite struct Conflicts {
    func plan(_ change: (inout Coffee) -> Void) throws -> (ImportPlan, Parcel) {
        let mine = try full(); var theirs = Parcel()
        theirs.coffees = [mine.coffees[0]]; theirs.brews = mine.brews; change(&theirs.coffees[0]); theirs.pictures = mine.pictures
        return (Importer.plan(try Exporter.zip(theirs), into: mine), mine)
    }

    @Test func neverReplacedWithoutAsking() throws {
        var (p, mine) = try plan { $0.notes = "other" }
        #expect(p.entries[0].status == .conflict && p.entries[0].choice == .keepBoth && p.entries[0].differences.map(\.name) == ["notes"])
        guard case .put(.coffee, let id, let data)? = try p.changes().first else { Issue.record("nothing"); return }
        #expect(id != mine.coffees[0].id)
        let copy = try JSON.decoder().decode(Coffee.self, from: data)
        // Its own parts get new ids that still fit together, so the two never share a bag or a picture.
        #expect(copy.bags[0].id != mine.coffees[0].bags[0].id && copy.pictures[0].id != mine.coffees[0].pictures[0].id)
        #expect(copy.bags[0].uses[0].container == copy.bags[0].containers[0].id && copy.remaining == mine.coffees[0].remaining)
        #expect(try p.changes().contains { if case .putPicture = $0 { true } else { false } })
        p.entries[0].choice = .replace
        guard case .put(_, let same, _)? = try p.changes().first else { Issue.record("nothing"); return }
        #expect(same == mine.coffees[0].id)
        p.entries[0].choice = .skip
        #expect(try p.changes().isEmpty)
    }

    @Test func keepingBothBringsItsBrewsAlong() throws {
        var (p, mine) = try plan { $0.notes = "other" }
        p.entries[1].status = .conflict; p.entries[1].choice = .keepBoth
        let ids = try p.changes().compactMap { c -> (ItemKind, UUID, Data)? in if case .put(let k, let i, let d) = c { (k, i, d) } else { nil } }
        let brew = try JSON.decoder().decode(Brew.self, from: ids[1].2)
        #expect(brew.coffee?.id == ids[0].1 && brew.id != mine.brews[0].id)
        #expect(brew.recipe?.id == mine.brews[0].recipe?.id)
        #expect(try JSON.decoder().decode(Coffee.self, from: ids[0].2).bags[0].uses[0].brew == brew.id)
    }

    /// The starting recipes had other names once. Whoever has those keeps them.
    private func older() throws -> Parcel {
        var p = try full()
        p.recipes[0].name = "the old name"; p.recipes[1].name = "another old name"; p.recipes[1].source.credit = "an old credit"
        p.brews[0].recipe = p.recipes[0]
        return p
    }

    @Test func untouchedStartingRecipesMakeRoomForOnesOwn() async throws {
        let theirs = try older(); var new = Parcel(); new.recipes = Seeds.recipes
        let plan = Importer.plan(try Exporter.zip(theirs), into: new)
        #expect(plan.problems.isEmpty && !plan.entries.contains { $0.choice == .keepBoth || $0.choice == .skip })
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        try await store.apply(Seeds.recipes.map { try .save($0) })
        let undo = try await store.apply(plan.changes())
        let recipes = try await store.all(Recipe.self).items
        #expect(recipes.count == theirs.recipes.count && Set(recipes.map(\.name)) == Set(theirs.recipes.map(\.name)))
        #expect(recipes.first { $0.id == theirs.recipes[1].id }?.source.credit == "an old credit")
        let brew = try #require(await store.all(Brew.self).items.first { $0.id == theirs.brews[0].id })
        #expect(brew.recipe?.id == theirs.recipes[0].id && brew.recipe?.name == "the old name" && brew.recipe?.steps == theirs.brews[0].recipe?.steps)
        #expect(try await store.all(Coffee.self).items.count == theirs.coffees.count)
        // A second time there is nothing to do.
        var now = theirs; now.recipes = recipes
        #expect(!Importer.plan(try Exporter.zip(theirs), into: now).canImport)
        try await store.apply(undo)
        #expect(Set(try await store.all(Recipe.self).items.map(\.name)) == Set(Seeds.recipes.map(\.name)))
    }

    @Test func startingRecipesNeverRenameOnesOwn() throws {
        var new = Parcel(); new.recipes = Seeds.recipes
        let plan = Importer.plan(try Exporter.json(new), into: try older())
        #expect(plan.entries.allSatisfy { $0.status == .conflict && $0.choice == .skip } && !plan.canImport)
    }

    /// They name a brewer nobody has yet, and still they are the same after a copy is brought back.
    @Test func untouchedStartingRecipesAreTheSame() throws {
        var mine = Parcel(); mine.recipes = Seeds.recipes
        #expect(Importer.plan(try Exporter.json(mine), into: mine).entries.map(\.status) == [.identical, .identical])
        var changed = mine; changed.recipes[0].name = "mine now"; changed.recipes[0].temperature = 91
        let e = Importer.plan(try Exporter.json(mine), into: changed).entries
        #expect(e.map(\.status) == [.conflict, .identical]); #expect(e[0].choice == .skip)
    }

    @Test func aChangedStartingRecipeIsNotReplaced() throws {
        var mine = Parcel(); mine.recipes = Seeds.recipes; mine.recipes[0].temperature = 95
        let plan = Importer.plan(try Exporter.json(try older()), into: mine), e = plan.entries.filter { $0.kind == .recipe }
        #expect(e[0].choice == .keepBoth && e[1].choice == .replace)
    }

    @Test func twoWithOneId() {
        let p = Importer.plan(text(#"{"format":"little-commons-coffee","version":1,"waters":[{"id":"w","name":"a"},{"id":"w","name":"b"}]}"#), into: Parcel())
        #expect(p.entries.map(\.status) == [.new, .invalid])
    }
}

@Suite struct PicturesAndZips {
    @Test func noPlaceLeaves() throws {
        let raw = picture(3000), made = try #require(Pictures.prepare(raw))
        let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(made as CFData, nil)!, 0, nil) as! [CFString: Any]
        #expect(p[kCGImagePropertyGPSDictionary] == nil && p[kCGImagePropertyPixelWidth] as? Int == 2048)
        #expect(!Pictures.isReady(picture()) && Pictures.isReady(made))
        #expect(Pictures.prepare(text("not a picture")) == nil)
    }

    @Test func insideTheJSON() throws {
        let good = picture().base64EncodedString()
        let p = Importer.plan(text(#"{"coffees":[{"name":"a","pictures":[{"data":"data:image/jpeg;base64,\#(good)"},{"data":"aGVsbG8="},{"id":"gone"}]}]}"#), into: Parcel())
        #expect(p.problems.isEmpty && p.pictures.count == 1 && (p.entries[0].item as? Coffee)?.pictures.count == 1)
        #expect(p.entries[0].issues.filter { $0.place.hasSuffix("pictures") }.count == 2)
    }

    @Test func otherToolsAgree() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).zip"); defer { try? FileManager.default.removeItem(at: url) }
        try Exporter.zip(try full()).write(to: url)
        let task = Process(); task.executableURL = URL(filePath: "/usr/bin/unzip"); task.arguments = ["-tq", url.path]; task.standardOutput = Pipe()
        try task.run(); task.waitUntilExit()
        #expect(task.terminationStatus == 0)
    }

    /// Some programs write the sizes of small files in the long form too.
    @Test func longSizesAreRead() throws {
        let plain = try Zip.make([("a.json", text("{\"hello\": 1}"))]), b = [UInt8](plain)
        let end = b.count - 22, start = Int(b.u32(end + 16)!), name = Int(b.u16(start + 28)!)
        func bytes(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        var entry = Array(b[start..<(start + 46 + name)])
        let extra: [UInt8] = [0x55, 0x54, 1, 0, 9] + [1, 0, 16, 0] + bytes(UInt64(b.u32(start + 24)!)) + bytes(UInt64(b.u32(start + 20)!))
        entry.replaceSubrange(20..<28, with: Array(repeating: 0xFF, count: 8)); entry[30] = UInt8(extra.count)
        var tail = Array(b[end...]); tail[12] = UInt8(entry.count + extra.count)
        #expect(try Zip.read(Data(b[..<start] + entry + extra + tail)) == ["a.json": text("{\"hello\": 1}")])
        // Cut short, it is refused and never guessed.
        entry[30] = 9
        #expect(throws: ZipError.self) { try Zip.read(Data(b[..<start] + entry + extra.prefix(9) + tail)) }
    }

    @Test func damageIsNoticed() throws {
        let good = try Zip.make([("export.json", text(String(repeating: "abc", count: 500))), ("pictures/a.jpg", Data(repeating: 7, count: 400))])
        #expect(try Zip.read(good)["export.json"]?.count == 1500)
        var flipped = good; flipped[45] ^= 0xFF
        #expect(throws: ZipError.self) { try Zip.read(flipped) }
        for n in stride(from: 0, to: good.count, by: 7) { #expect(throws: ZipError.self) { try Zip.read(good.prefix(n)) } }
        // Claims to be tiny, holds a lot.
        var liar = good
        let at = liar.range(of: Data([0x50, 0x4B, 0x01, 0x02]))!.lowerBound
        liar[at + 24] = 5; liar[at + 25] = 0
        #expect(throws: ZipError.self) { try Zip.read(liar) }
    }

    @Test func rubbishNeverCrashes() throws {
        let zip = try Exporter.zip(try full(), readings: .none), json = try Exporter.json(seeds())
        var n: UInt64 = 99
        func roll(_ m: Int) -> Int { n ^= n << 13; n ^= n >> 7; n ^= n << 17; return Int(n % UInt64(m)) }
        for _ in 0..<60 {
            for source in [zip, json] {
                var d = source
                for _ in 0..<(1 + roll(6)) { d[roll(d.count)] = UInt8(roll(256)) }
                if roll(3) == 0 { d = d.prefix(roll(d.count)) }
                let plan = Importer.plan(Data(d), into: Parcel())
                _ = try? plan.changes()
            }
        }
    }
}

@Suite struct Documents {
    /// `UPDATE_DOCS=1 swift test --filter Documents` writes them again.
    @Test func theFormatGuideIsCurrent() throws {
        let docs = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs").standardizedFileURL
        let files = [("file-format.md", AssistantGuide.document), ("file-format.schema.json", String(decoding: try Format.jsonSchema().data(pretty: true), as: UTF8.self) + "\n")]
        for (name, wanted) in files {
            let url = docs.appending(path: name)
            if ProcessInfo.processInfo.environment["UPDATE_DOCS"] != nil { try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true); try wanted.write(to: url, atomically: true, encoding: .utf8) }
            #expect(try String(contentsOf: url, encoding: .utf8) == wanted)
        }
    }

    @Test func everyFieldOfEveryItemIsInTheFormat() throws {
        // Fields the app stores but the format doesn't know would be lost without a word.
        let plan = Importer.plan(try Exporter.json(try full()), into: Parcel())
        #expect(plan.entries.flatMap(\.issues).filter { $0.text.contains("isn't part") }.isEmpty)
    }
}

@Suite struct Removing {
    @Test func deletingTellsWhatItTouchesAndCanBeUndone() async throws {
        let mine = try full(), coffee = mine.coffees[0], brew = mine.brews[0]
        #expect(Removal.effects(of: coffee, in: mine) == ["2 containers of it go too", "its pictures go too", "1 brew stays as it is", "1 recipe keeps its name"])
        #expect(Removal.effects(of: mine.recipes[0], in: mine) == ["2 variations of it go too", "1 brew keeps its own copy"])
        #expect(Removal.effects(of: brew, in: mine).last == "it used 15 g of Example Lot 1")
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        try await store.apply(try Importer.plan(try Exporter.zip(mine), into: Parcel()).changes())
        let undo = try await store.apply(Removal.changes(deleting: [coffee, brew, mine.recipes[0]], in: mine))
        // The brewer is still there, and so is its photo.
        #expect(try await store.pictureIDs() == Set(mine.brewers[0].shownPictures.map(\.id)))
        #expect(try await store.recording(for: brew.id) == nil)
        #expect(try await store.all(Coffee.self).items.count == 1)
        try await store.apply(undo)
        #expect(try await store.pictureIDs().count == 3)
        #expect(try await store.recording(for: brew.id) == mine.recordings[brew.id])
        #expect(try await store.item(Coffee.self, coffee.id)?.remaining == coffee.remaining)
    }

    @Test func aDeletedBrewCanGiveItsCoffeeBack() async throws {
        let mine = try full(), coffee = mine.coffees[0], brew = mine.brews[0], bag = try #require(coffee.use(for: brew.id)?.bag.id)
        #expect(Removal.returnable([brew], in: mine) == 15)
        // Nothing to give back to when the coffee goes as well.
        #expect(Removal.returnable([brew, coffee], in: mine) == 0)
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        try await store.apply(try Importer.plan(try Exporter.zip(mine), into: Parcel()).changes())
        let before = try #require(coffee.remaining)
        let kept = try await store.apply(Removal.changes(deleting: [brew], in: mine))
        #expect(try await store.item(Coffee.self, coffee.id)?.remaining == before)
        try await store.apply(kept)
        let undo = try await store.apply(Removal.changes(deleting: [brew], givingBack: true, in: mine))
        let after = try #require(try await store.item(Coffee.self, coffee.id))
        #expect(try abs(#require(after.remaining) - before - 15) < 0.001 && after.use(for: brew.id) == nil)
        try await store.apply(undo)
        #expect(try await store.item(Coffee.self, coffee.id)?.remaining == before)

        // A bag that is finished since stays finished, and the coffee still adds up.
        var finished = mine; try finished.coffees[0].edit(bag: bag) { $0.finished = .today }
        #expect(Removal.effects(of: brew, in: finished).last == "it used 15 g of Example Lot 1. that bag stays finished")
        // Once it was weighed, the scale is right and nothing is added to it.
        var weighed = mine; let place = coffee.use(for: brew.id)?.use.container
        try weighed.coffees[0].edit(bag: bag) { try $0.correct(container: place, to: 3) }
        #expect(Removal.returnable([brew], in: weighed) == 0)
        #expect(Removal.effects(of: brew, in: weighed).last?.contains("because you weighed") == true)
        #expect(!Removal.changes(deleting: [brew], givingBack: true, in: weighed).contains { if case .put = $0 { true } else { false } })
    }

    @Test func aBrewOutlivesEverythingItUsed() async throws {
        let mine = try full()
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        try await store.apply(try Importer.plan(try Exporter.zip(mine), into: Parcel()).changes())
        let before = try await store.item(Brew.self, mine.brews[0].id)
        try await store.apply(Removal.changes(deleting: mine.coffees + mine.recipes + mine.grinders + mine.brewers + mine.waters, in: mine))
        #expect(try await store.item(Brew.self, mine.brews[0].id) == before)
        #expect(before?.coffee?.name == "Example Lot 1" && before?.grinder?.burrs == "SSP MP" && before?.recipe?.steps.count == 8)
    }
}

@Suite struct Variations {
    /// Two recipes called the same, neither a version of the other.
    static func library() -> Parcel { var p = seeds(); p.recipes[0].name = "calendar pour"; return p }
    func file(_ body: String) -> Data { text("{\"format\": \"little-commons-coffee\", \"version\": 2, \"variations\": [\(body)]}") }

    @Test func anAssistantOnlyNeedsTheName() throws {
        let mine = Self.library(), example = AssistantGuide.variationExample
        let plan = Importer.plan(text(example), into: mine)
        #expect(problems(plan) == "" && plan.entries.count == 1)
        let e = plan.entries[0], v = try #require(e.item as? Variation)
        #expect(v.base.id == mine.recipes[0].id && v.steps.first?.step == mine.recipes[0].steps[2].id && e.choice == .add)
        #expect(e.differences.map(\.name) == ["temperature", "grind", "bloom wait"])
        #expect(e.differences[0].values == ["98 °C", "96 °C"])
        #expect(try plan.changes().count == 1)
    }

    @Test func stepsAreFoundByNameToo() throws {
        let mine = Self.library()
        let plan = Importer.plan(file(#"{"base": "Calendar Pour", "steps": [{"step": "second pour", "target": 140}, {"step": "bloom", "duration": 30}, {"step": "bloom", "target": 45}]}"#), into: mine)
        #expect(problems(plan) == "")
        #expect((plan.entries[0].item as? Variation)?.steps.map(\.step) == [mine.recipes[0].steps[3].id, mine.recipes[0].steps[2].id, mine.recipes[0].steps[0].id])
        let wrong = Importer.plan(file(#"{"base": "calendar pour", "steps": [{"step": "fifth pour", "target": 140}]}"#), into: mine)
        #expect(problems(wrong).contains("fifth pour") && wrong.entries[0].choice == .skip)
    }

    @Test func aNameThatFitsNoneOrSeveralIsAsked() throws {
        var mine = Self.library()
        var none = Importer.plan(file(#"{"base": {"name": "summer pour"}, "temperature": 90}"#), into: mine)
        #expect(none.entries[0].status == .needsRecipe && none.entries[0].candidates.count == 2 && !none.canImport)
        #expect(try none.changes().isEmpty)
        none.choose(mine.recipes[1], for: none.entries[0].id)
        #expect(none.entries[0].status == .new && none.entries[0].choice == .add && none.entries[0].issues.isEmpty && none.entries[0].differences.count == 1)
        #expect(try none.changes().count == 1)
        mine.recipes[1].name = "calendar pour"
        let two = Importer.plan(file(#"{"base": {"name": "calendar pour"}, "temperature": 90}"#), into: mine)
        #expect(two.entries[0].status == .needsRecipe && two.entries[0].candidates.count == 2)
        // Versions of one recipe are no question: the newest is meant.
        var next = mine.recipes[1].nextVersion(); next.name = "calendar pour"; mine.recipes[0].name = "other"; mine.recipes.append(next)
        #expect((Importer.plan(file(#"{"base": {"name": "calendar pour"}, "temperature": 90}"#), into: mine).entries[0].item as? Variation)?.base.id == next.id)
    }

    @Test func aRecipeAndItsVariationsComeTogether() throws {
        let plan = Importer.plan(text(#"{"format": "little-commons-coffee", "version": 2, "variations": [{"base": {"id": "r1", "name": "x"}, "number": 2, "steps": [{"step": "s1", "target": 60}]}], "recipes": [{"id": "r1", "name": "new one", "method": "pourOver", "dose": 15, "water": 240, "steps": [{"id": "s1", "kind": "pour", "duration": 10, "target": 50}, {"kind": "pour", "duration": 30, "target": 240}]}]}"#), into: seeds())
        #expect(problems(plan) == "" && plan.entries.count == 2)
        #expect(try plan.changes().count == 2)
        var without = plan
        without.entries[without.entries.firstIndex { $0.kind == .recipe }!].choice = .skip
        #expect(try without.changes().isEmpty && without.isOrphan(without.entries.first { $0.kind == .variation }!))
    }

    @Test func keepingBothTakesTheVariationAlong() async throws {
        var mine = Self.library(); var v = Variation(of: mine.recipes[0]), c = StepChange(mine.recipes[0].steps[0].id); c.target = 60; v.steps = [c]; mine.variations = [v]
        let data = try Exporter.json({ var p = Parcel(); p.recipes = [mine.recipes[0]]; p.variations = [v]; return p }())
        mine.recipes[0].dose = 17; mine.variations[0].temperature = 90
        let plan = Importer.plan(data, into: mine)
        #expect(plan.entries.allSatisfy { $0.choice == .keepBoth })
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        try await store.apply(plan.changes())
        let r = try #require(try await store.all(Recipe.self).items.first), w = try #require(try await store.all(Variation.self).items.first)
        #expect(r.id != mine.recipes[0].id && w.base.id == r.id && r.with(w).steps[0].target == 60)
    }

    @Test func aFileFromTheFirstVersionStillWorks() throws {
        let old = text(#"{"format": "little-commons-coffee", "version": 1, "grinders": [{"name": "DF83V", "slowFeeder": "CremaLoop Pro"}], "brewers": [{"name": "flair", "use": "espresso", "accessories": ["screen", "CremaLoop Pro"]}]}"#)
        let plan = Importer.plan(old, into: Parcel())
        #expect(problems(plan) == "")
        #expect(plan.entries.compactMap { ($0.item as? Accessory)?.name } == ["CremaLoop Pro", "screen"])
        #expect((plan.entries[0].item as? Grinder)?.slowFeeder == nil)
        #expect(try plan.changes().count == 4)
    }

    @Test func wordsForAVariation() throws {
        let p = try full(), t = Exporter.markdown(p.variations[0], of: p.recipes[0])
        #expect(t.contains("day 4, a variation of three clear pours") && t.contains("- temperature: 96 °C, instead of 98 °C") && t.contains("## steps"))
        #expect(Exporter.csv(p.brews).contains("day 4"))
    }
}
