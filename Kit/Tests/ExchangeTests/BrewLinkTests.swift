import Brewing
@testable import Exchange
import Foundation
import Model
import Simulation
import Testing

private let id = "Ab3dEf9hJk"
private func text(_ v: JSONValue) throws -> String { String(decoding: try v.data(), as: UTF8.self) }
private func answer(_ c: SmallCopy, revision: Int = 1, _ change: (inout JSONValue) -> Void = { _ in }) throws -> Data {
    var v: JSONValue = .object(["id": .string(id), "link": .string("https://littlecommons.org/r/\(id)"), "revision": .number(Double(revision)), "file": c.file, "pictures": .array([])])
    v["brew"] = c.brew; v["by"] = c.by.map { .string($0) }; change(&v)
    return try v.data()
}
private func opened(_ c: SmallCopy, revision: Int = 1) throws -> SharedRecipe { #expect(c.problems.isEmpty, "\(c.problems)"); return try SharedRecipe(answer: answer(c, revision: revision), id: id) }

/// Brews made by the pretend person with the pretend scale.
enum Made {
    static let pour: Recipe = {
        var r = Recipe(name: "made-up pours", dose: 15); r.water = 240; r.temperature = 94; r.time = Span(150, 190); r.intent = "sweet"
        r.setup.grinder = Link(name: "Test Mill"); r.setup.grind = "21"; r.setup.brewer = Link(name: "Test Cone")
        func s(_ step: Step, _ change: (inout Step) -> Void = { _ in }) -> Step { var s = step; change(&s); return s }
        r.steps = [s(Step(.pour, name: "bloom", start: 0, duration: 10, target: 50)) { $0.flow = FlowTarget(5); $0.height = Span(3, 4); $0.note = "gently" }, s(Step(.handsOn, name: "swirl", start: 10, duration: 5)) { $0.action = .swirl }, Step(.wait, start: 15, duration: 25),
                   s(Step(.pour, name: "second", start: 40, duration: 20, target: 150)) { $0.flow = FlowTarget(5) }, Step(.wait, start: 60, duration: 10), s(Step(.pour, name: "last", start: 70, duration: 18, target: 240)) { $0.flow = FlowTarget(5) }, Step(.drawdown, start: 88)]
        return r
    }()
    static let shot: Recipe = {
        var r = Recipe(name: "made-up shot", method: .espresso, dose: 18); r.yield = 40; r.temperature = 92
        func stage(_ n: String, _ d: Double, _ p: [Curve.Point], _ to: Double? = nil) -> Step { var s = Step(.stage, name: n, duration: d, target: to); s.pressure = Curve(p); return s }
        r.steps = [stage("soak", 8, [.init(0, 2)]), stage("rise", 5, [.init(0, 2), .init(5, 8)]), stage("hold", 20, [.init(0, 8), .init(20, 6)], 40)]; r.steps[2].advance = .weight
        return r
    }()
    static func brew(_ recipe: Recipe?, _ method: BrewMethod = .pourOver, scale: Bool = true, sensor: Bool? = nil) -> (brew: Brew, recording: Recording) {
        let done = Rehearsal.perform(recipe, method: method, scale: scale, sensor: sensor, limit: 300).run
        var b = Brew(); b.method = method; b.recipe = recipe; b.dose = recipe?.dose ?? 16; b.temperature = recipe?.temperature
        b.coffee = BrewCoffee(name: "Example Hill")
        b = done.result(into: b); if b.duration <= 0 { b.duration = done.clock }
        return (b, done.recording)
    }
    /// A made-up shot in straight lines, with nobody pretending anything.
    static func shot(_ recipe: Recipe?, scale: Bool = true) -> (brew: Brew, recording: Recording) {
        var b = Brew(), r = Recording(); b.method = .espresso; b.recipe = recipe; b.dose = 18.2; b.temperature = 91; b.duration = 36; b.coffee = BrewCoffee(name: "Example Hill")
        for i in 0...360 {
            let t = Double(i) / 10, bar = t < 2 ? 0 : t < 10 ? 2.1 : t < 16 ? 2.1 + (t - 10) : 8.1 - (t - 16) * 0.1, grams = t < 12 ? 0 : (t - 12) * 1.6
            r.pressure.append(.init(t: t, bar: bar)); if scale { r.weight.append(.init(t: t, grams: 100 + grams)) }
        }
        r.offsets = [.init(0, 100)]; if scale { b.finalWeight = 38.4 }
        b.events = recipe == nil ? [] : [(0, 0.0), (1, 10.0), (2, 16.0)].map { BrewEvent(.step, at: $0.1, step: $0.0) }
        return (b, r)
    }
}

@Suite struct SharingABrew {
    /// A brew with every field filled in. Each text says where it is from.
    private func full() throws -> (Brew, Recording, Parcel) {
        var b = try brimming(Brew.self), p = Parcel(); let (sample, r) = Made.brew(Made.pour)
        p.coffees = [try brimming(Coffee.self)]; b.coffee?.id = p.coffees[0].id; p.devices = [try brimming(Device.self)]; p.vessels = [try brimming(Vessel.self)]
        b.method = .pourOver; b.duration = sample.duration; b.marks = nil; b.events = sample.events + [{ var e = BrewEvent(.note, at: 20); e.text = "brew.event.note"; return e }()]; b.excluded = sample.excluded; b.pours = nil; b.finalWeight = sample.finalWeight
        return (b, r, p)
    }

    @Test func nothingPrivateGetsOut() throws {
        let (b, r, p) = try full()
        for hasNotes in [false, true] {
            var c = SmallCopy.Choice(); c.brewNotes = hasNotes
            let copy = SmallCopy(of: b, r, with: p, choice: c, by: "someone"); #expect(copy.problems.isEmpty, "\(copy.problems)")
            let all = String(decoding: try copy.text, as: UTF8.self)
            for secret in ["2026-11", "devices", "firmware", "bag", "container", "roasted", "price", "currency", "vessel", "cupWeight", "tdsMeter", "followed", "started", "created", "updated", "favorite", "simulated", "recordedIn", "events", "event.note", "excluded", "marks", "offset", "deviceTime",
                           "validationNote", "sharedFrom", "caption", "coffee.notes", "brewer.notes", "grinder.notes", "water.notes", "variation", "\"parent\"", "collection"] { #expect(!all.contains(secret), "\(secret)") }
            #expect(all.contains("brew.notes") == hasNotes)
            // No id of this phone, whatever it belongs to.
            func ids(_ s: String) -> Set<String> { Set(s.matches(of: /[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/).map { String($0.0).uppercased() }) }
            #expect(ids(all).isDisjoint(with: ids(try text(Parcel.json(b)) + text(Parcel.json(p.coffees[0])))))
        }
    }

    /// The places in the agreement with the server, written out by hand once more.
    @Test func onlyWhatWasAgreedIsInIt() throws {
        func p(_ start: String, _ names: String) -> [String] { names.split(separator: " ").map { start.isEmpty ? String($0) : "\(start).\($0)" } }
        let setup = "brewer.id brewer.name filter grinder.id grinder.name burrs grind speed water.id water.name slowFeeding.feeder slowFeeding.setting slowFeeding.rate slowFeeding.rateIsMeasured preinfusion pressure heatLevel accessories.name accessories.use accessories.setting accessories.diameter accessories.innerDiameter accessories.doses.low accessories.doses.high accessories.place"
        let agreed = Set(p("", "method methodName duration dose temperature finalWeight ice addedWater beverage tds targetRatio daysSinceRoast daysFrozen fromFrozen changes.name changes.from changes.to firstDrip drawdownEnd notes curve.weight curve.flow curve.pressure")
            + p("setup", setup) + p("pours", "from to total added flow planned.start planned.total planned.flow") + p("stages", "from to name total gained pressure flow planned.duration planned.total")
            + p("tasting", "ratings.quality ratings.value enjoyment extractionQuality words hot warm cool notes"))
        var (b, r, lib) = try full(); var c = SmallCopy.Choice(); c.brewNotes = true
        var found = places(try #require(SmallCopy(of: b, r, with: lib, choice: c).brew)).all
        b.recipe = nil; found.formUnion(places(try #require(SmallCopy(of: b, r, with: lib).brew)).all)
        let (plain, pr) = Made.brew(Made.pour); found.formUnion(places(try #require(SmallCopy(of: plain, pr, with: lib).brew)).all)
        let (s, sr) = Made.shot(Made.shot); found.formUnion(places(try #require(SmallCopy(of: s, sr, with: lib).brew)).all)
        #expect(found.subtracting(agreed).isEmpty, "\(found.subtracting(agreed).sorted())")
        // Nearly everything that may go is there too, or this would prove little.
        #expect(agreed.subtracting(found).isSubset(of: ["firstDrip", "drawdownEnd"]), "\(agreed.subtracting(found).sorted())"); lib = Parcel()
    }

    @Test func aSwitchLeavesOutEverythingOfItsKind() throws {
        let (b, r, p) = try full()
        func copy(_ change: (inout SmallCopy.Choice) -> Void) throws -> (SmallCopy, String) { var c = SmallCopy.Choice(); change(&c); let s = SmallCopy(of: b, r, with: p, choice: c); #expect(s.problems.isEmpty, "\(s.problems)"); #expect(s.asOpened != nil); return (s, String(decoding: try s.text, as: UTF8.self)) }
        let noCoffee = try copy { $0.coffee = false }; #expect(noCoffee.0.file["coffees"] == nil); #expect(!noCoffee.1.contains("daysSinceRoast")); #expect(!noCoffee.1.contains("fromFrozen")); #expect(!noCoffee.1.contains("coffee"+".name"))
        let noThings = try copy { $0.equipment = false }; for w in ["brewers", "grinders", "waters", "accessories", "slowFeeding", "heatLevel", "burrs", "machineNote"] { #expect(!noThings.1.contains(w), "\(w)") }
        let noRecipe = try copy { $0.recipe = false }; for w in ["recipes", "planned", "changes"] { #expect(!noRecipe.1.contains(w), "\(w)") }; #expect(noRecipe.0.asOpened?.recipe == nil)
        #expect(try copy { $0.tasting = false }.0.brew?["tasting"] == nil); #expect(try copy { _ in }.0.brew?["tasting"] != nil)
        #expect(try !copy { $0.notes = false }.1.contains("recipe.steps.note"))
        // A choice saved by an older version has none of the new switches.
        let old = try JSON.decoder().decode(SmallCopy.Choice.self, from: Data(#"{"coffee":false,"equipment":true,"pictures":true,"notes":true,"without":[]}"#.utf8)); #expect(!old.coffee && old.recipe && old.tasting && !old.brewNotes)
    }

    @Test func theLinesFitAndKeepTheirGaps() throws {
        let (b, r) = Made.brew(Made.pour), w = HowItWent(b, r), lines = try #require(w.curve)
        for l in [lines.weight, lines.flow] {
            #expect((2...400).contains(l.count)); #expect(zip(l, l.dropFirst()).allSatisfy { $0.t < $1.t }); #expect(l.contains { $0.value == nil }, "the swirl is a gap"); #expect(l.last!.t <= w.duration + 0.1)
        }
        #expect(abs((lines.weight.last { $0.value != nil }?.value ?? 0) - 240) < 6); #expect(w.pours.count == 3); #expect(w.pours[1].planned?.total == 150)
        // A connection that broke all the time, and a very long brew.
        var broken = Recording(); for i in 0..<4000 { broken.weight.append(.init(t: Double(i) * 1.5, grams: Double(i) / 10)) }
        var long = Brew(); long.duration = 6000; long.dose = 15; #expect(HowItWent(long, broken).curve?.weight.count ?? 0 <= 400)
        for i in 0..<40000 { broken.weight.append(.init(t: 6000 + Double(i) / 10, grams: 400)) }; long.duration = 10_000
        let c = SmallCopy(of: long, broken, with: Parcel()); #expect(c.problems.isEmpty, "\(c.problems)"); #expect(try c.text.count < 64_000)
    }

    @Test func aDamagedAnswerIsRefusedWhole() throws {
        let (b, r) = Made.brew(Made.pour), good = SmallCopy(of: b, r, with: Parcel(), by: "someone"); _ = try opened(good)
        func refused(_ key: String, _ v: JSONValue?) { #expect(throws: LinkProblem.damaged, "\(key)") { try SharedRecipe(answer: answer(good) { $0["brew"]?[key] = v }, id: id) } }
        refused("duration", nil); refused("method", .string("bomb")); refused("dose", .number(-1)); refused("duration", .string("1")); refused("daysSinceRoast", .number(1.5)); refused("notes", .string(String(repeating: "x", count: 5000)))
        func line(_ p: [[JSONValue]]) -> JSONValue { .object(["weight": .array(p.map { .array($0) })]) }
        refused("curve", line([[.number(2), .number(1)], [.number(1), .number(1)]])); refused("curve", line([[.number(1)], [.number(2)]])); refused("curve", line((0...400).map { [.number(Double($0)), .number(1)] })); refused("curve", line([[.number(1), .number(1e9)], [.number(2), .number(1)]]))
        refused("pours", .array([.object(["from": .number(9), "to": .number(1), "total": .number(5)])])); refused("pours", .array([.object(["from": .number(1), "to": .number(2)])]))
        #expect(throws: LinkProblem.damaged) { try SharedRecipe(answer: answer(good) { $0["brew"] = .string("x") }, id: id) }
        // With no brew the recipe has to be there.
        #expect(throws: LinkProblem.damaged) { try SharedRecipe(answer: answer(good) { $0["brew"] = nil; $0["file"]?["recipes"] = nil }, id: id) }
    }
}

@Suite struct CopyingABrew {
    /// Through the server's answer and back, as it would be saved.
    private func kept(_ b: Brew, _ r: Recording, into p: Parcel = Parcel()) throws -> (ImportPlan, SharedRecipe) {
        let s = try opened(SmallCopy(of: b, r, with: p, by: "someone")), plan = s.plan(s.suggested(in: p, .brew), .brew, into: p)
        #expect(plan.problems.isEmpty, "\(plan.problems)"); #expect(plan.canImport); #expect(!plan.entries.contains { $0.kind == .brew })
        return (plan, s)
    }
    private func recipe(_ p: ImportPlan) throws -> Recipe { let r = try #require(p.entries.compactMap { $0.item as? Recipe }.first); #expect(r.problems().isEmpty, "\(r.problems())"); return r }

    @Test func aPourOverIsPouredAsItWas() throws {
        var (b, r) = Made.brew(Made.pour); b.dose = 15.3; b.temperature = 95; b.setup.grind = "22"
        let (plan, s) = try kept(b, r), new = try recipe(plan), real = try #require(s.went).pours
        #expect(s.ways == [.recipe, .brew]); #expect(new.dose == 15.3); #expect(new.temperature == 95); #expect(new.setup.grind == "22"); #expect(new.setup.grinder?.name == "Test Mill"); #expect(new.coffee?.name == "Example Hill")
        let pours = new.steps.filter { $0.kind == .pour }; #expect(pours.count == 3)
        for (p, was) in zip(pours, real) { #expect(abs(p.start! - was.from) <= 1.5); #expect(abs(p.target! - was.total) <= 2); #expect(p.start! == p.start!.rounded() && p.target! == p.target!.rounded()); #expect(abs(p.flow!.target - was.flow!) < 0.06) }
        #expect(new.water == pours.last?.target); #expect(new.water == b.finalWeight?.rounded())
        // The swirl, the heights and the notes are the recipe's, at the time there really was.
        #expect(new.steps.map(\.kind) == Made.pour.steps.map(\.kind)); #expect(new.steps[1].action == .swirl); #expect(new.steps[1].duration == 5); #expect(new.steps[0].height == Span(3, 4)); #expect(new.steps[0].note == "gently"); #expect(new.intent == "sweet")
        #expect(zip(new.steps, new.steps.dropFirst()).allSatisfy { a, b in abs((a.start ?? 0) + (a.duration ?? 0) - (b.start ?? 0)) < 0.01 }, "nothing overlaps and nothing is missing")
        #expect(new.source.kind == .adaptation); #expect(new.source.credit == "“made-up pours”, as someone brewed it"); #expect(new.source.link == "https://littlecommons.org/r/\(id)"); #expect(!new.validated); #expect(new.time == Span(b.duration.rounded(), b.duration.rounded()))
        // The recipe beside it is exactly the one that was followed.
        let plain = try recipe(s.plan([:], into: Parcel())); #expect(plain.name == "made-up pours"); #expect(plain.changes(to: Made.pour).isEmpty); #expect(plain.water == 240)
    }

    @Test func aShotIsPressedAsItWas() throws {
        let (b, r) = Made.shot(Made.shot), (plan, s) = try kept(b, r), new = try recipe(plan)
        #expect(s.went?.stages.count == 3); #expect(new.dose == 18.2); #expect(new.yield == 38.4); #expect(new.steps.count == 3); #expect(new.steps.map(\.name) == ["soak", "rise", "hold"])
        #expect(new.steps[0].duration == 8, "the two seconds without pressure don't count"); #expect(new.steps[1].duration == 6); #expect(new.steps[2].target == 38.4); #expect(new.steps[2].ends == .weight); #expect(new.steps[0].target == nil)
        #expect(new.steps[0].pressure?.points == [.init(0, 2)]); #expect(new.steps[1].pressure?.points == [.init(0, 2), .init(6, 8)]); #expect(new.steps[2].pressure?.points.last?.value == 6)
    }

    @Test func aBrewWithoutARecipeBecomesOne() throws {
        let (b, r) = Made.brew(Made.pour); var free = b; free.recipe = nil; free.events = []; free.targetRatio = 16
        let (plan, s) = try kept(free, r), new = try recipe(plan)
        #expect(s.ways == [.brew]); #expect(s.recipe == nil); #expect(s.title == "Example Hill"); #expect(new.name == "Example Hill, as someone brewed it"); #expect(new.steps.filter { $0.kind == .pour }.count == 3); #expect(new.steps[0].name == "bloom"); #expect(new.source.credit == "a brew by someone")
        let (c, cr) = Made.shot(nil), shot = try recipe(kept(c, cr).0); #expect(shot.steps.count == 1); #expect(shot.yield == 38.4); #expect((2...8).contains(shot.steps[0].pressure!.points.count)); #expect(shot.steps[0].pressure!.points.map(\.value).max() == 8)
    }

    @Test func withoutAScaleOnlyWhatWasMeasuredCounts() throws {
        // Nothing saw the water, so there is only the recipe to keep.
        let (b, r) = Made.brew(Made.pour, scale: false), s = try opened(SmallCopy(of: b, r, with: Parcel())); #expect(s.ways == [.recipe]); #expect(s.went?.curve == nil); #expect(s.went?.pours.isEmpty == true)
        // With a pressure sensor a shot can still be pressed the same way.
        let (c, cr) = Made.shot(Made.shot, scale: false), new = try recipe(kept(c, cr).0); #expect(new.steps.count == 3); #expect(new.yield == 40); #expect(new.steps[1].pressure?.points.last?.value == 8)
        // Neither a recipe nor readings: there is nothing to keep, and it can still be looked at.
        var bare = b; bare.recipe = nil; #expect(try opened(SmallCopy(of: bare, nil, with: Parcel())).ways.isEmpty)
    }

    @Test func moreOrFewerPoursThanTheRecipe() throws {
        func went(_ pours: [(Double, Double, Double)]) -> Recipe { var w = HowItWent(method: .pourOver, duration: 170); w.dose = 15; w.finalWeight = pours.last!.2; w.pours = pours.map { .init(from: $0.0, to: $0.1, total: $0.2, flow: 5) }; return w.recipe(named: "x", following: Made.pour) }
        let two = went([(0.2, 10, 51), (38, 77, 241)]); #expect(two.problems().isEmpty, "\(two.problems())"); #expect(two.steps.filter { $0.kind == .pour }.map(\.name) == ["bloom", "last"]); #expect(two.steps[1].action == .swirl)
        let four = went([(0, 10, 50), (40, 50, 100), (60, 70, 150), (80, 100, 240)]); #expect(four.problems().isEmpty, "\(four.problems())"); #expect(four.steps.filter { $0.kind == .pour }.map(\.name) == ["bloom", nil, "second", "last"])
        // No time for the swirl: it didn't happen.
        let fast = went([(0, 10, 50), (10, 30, 150), (30.4, 50, 240)]); #expect(fast.problems().isEmpty, "\(fast.problems())"); #expect(!fast.steps.contains { $0.kind == .handsOn })
    }

    @Test func aValveIsStillMoved() throws {
        func valves(_ r: Recipe) -> [Step.Action] { r.steps.compactMap { $0.action }.filter { $0.movesValve } }
        let some = Classic.all.map { $0.recipe }.filter { !$0.method.weighsBeverage && !valves($0).isEmpty }; #expect(!some.isEmpty)
        for base in some {
            var w = HowItWent(method: base.method, duration: base.time?.middle ?? 200); w.dose = base.dose; w.finalWeight = base.water
            for p in base.plan() where p.step.kind == .pour { w.pours.append(HowItWent.Pour(from: p.start + 1, to: p.end + 2, total: p.to, flow: 6)) }
            let r = w.recipe(named: "x", following: base)
            #expect(r.problems().isEmpty, "\(base.name): \(r.problems())"); #expect(valves(r) == valves(base))
        }
    }

    @Test func itIsAVariationWhenTheOriginalIsHere() throws {
        let (b, r) = Made.brew(Made.pour); var p = Parcel(), mine = Made.pour; mine.id = UUID(); mine.setup.grinder = Link(id: UUID(), name: "Test Mill"); mine.steps = mine.steps.map { var s = $0; s.id = UUID(); return s }; p.recipes = [mine]
        let (plan, s) = try kept(b, r, into: p); #expect(s.original(in: p)?.id == mine.id); #expect(plan.entries.map(\.kind) == [.variation])
        let v = try #require(plan.entries[0].item as? Variation), whole = mine.with(v); #expect(v.base.id == mine.id); #expect(v.name == "as someone brewed it"); #expect(v.source?.kind == .adaptation); #expect(whole.problems().isEmpty)
        #expect(whole.steps.filter { $0.kind == .pour }.map(\.target) == s.again?.steps.filter { $0.kind == .pour }.map(\.target)); #expect(whole.water == b.finalWeight?.rounded()); #expect(v.setup.grinder == nil, "the same grinder is no difference")
        // Somebody who changed their own recipe keeps it, and the copy stands alone.
        p.recipes[0].steps[3].target = 140; #expect(s.original(in: p) == nil); #expect(s.plan([:], .brew, into: p).entries.map(\.kind) == [.recipe])
    }

    @Test func theSameLinkTwiceIsFound() throws {
        let (b, r) = Made.brew(Made.pour); var p = Parcel(); #expect(p.copied(from: id) == nil)
        let (plan, s) = try kept(b, r), copy = try recipe(plan); p.recipes = [copy]
        #expect(p.copied(from: id)?.recipe?.id == copy.id); #expect(p.kept(from: id) == nil, "a copy isn't the recipe")
        p.recipes.append(try recipe(s.plan([:], into: p))); #expect(p.kept(from: id)?.name == "made-up pours"); #expect(p.copied(from: id)?.recipe?.id == copy.id)
        // The same through the recipe that was kept from this link: then it is a variation of that one.
        var q = Parcel(); q.recipes = [p.recipes[1]]; let v = try #require(s.plan([:], .brew, into: q).entries.first?.item as? Variation); q.variations = [v]; #expect(q.copied(from: id)?.variation?.id == v.id)
        // A newer one behind the link is the next version of the copy.
        let newer = try opened(SmallCopy(of: b, r, with: Parcel(), by: "someone"), revision: 2), next = try recipe(newer.plan([:], .brew, into: p, after: copy)); #expect(next.version == 2); #expect(next.parent?.id == copy.id); #expect(next.isCopy(of: id))
    }

    @Test func theirEquipmentIsOnlyANameUnlessItIsMine() throws {
        let (b, r) = Made.brew(Made.pour); var with = b, g = Grinder(name: "Other Mill"); g.burrs = "steel"; with.grinder = g; with.setup.grind = "9"
        let s = try opened(SmallCopy(of: with, r, with: Parcel())); #expect(s.name(.grinder) == "Test Mill"); #expect(s.name(.grinder, .brew) == "Other Mill"); #expect(s.thing(.grinder) == nil); #expect(s.thing(.grinder, .brew) != nil)
        var p = Parcel(), own = Grinder(name: "my mill"); own.burrs = "steel"; p.grinders = [own]
        let new = try recipe(s.plan([.grinder: .mine(own.id)], .brew, into: p)); #expect(new.setup.grinder?.id == own.id); #expect(new.setup.grind == "9 on the Other Mill")
        let added = s.plan([.grinder: .add], .brew, into: Parcel()); #expect(Set(added.entries.map(\.kind)) == [.recipe, .grinder]); #expect(s.plan([.grinder: .add], .recipe, into: Parcel()).entries.map(\.kind) == [.recipe], "the recipe names another one")
    }

    @Test func aCopyCanBeChangedBeforeItIsKept() throws {
        let (b, r) = Made.brew(Made.pour); var p = Parcel(), own = Grinder(name: "my mill"); own.burrs = "steel"; p.grinders = [own]
        let s = try opened(SmallCopy(of: b, r, with: p, by: "someone")); var e = try #require(s.copy(in: p)); e.name = "mine now"; e.dose = 20; e.setup.grinder = Link(id: own.id, name: own.name); e.setup.grind = "7"
        let new = try recipe(s.plan(s.suggested(in: p, .brew), .brew, edited: e, into: p)); #expect(new.name == "mine now"); #expect(new.dose == 20); #expect(new.setup.grinder?.id == own.id); #expect(new.setup.grind == "7"); #expect(new.isCopy(of: id))
    }

    @Test func anOwnBrewBecomesARecipe() throws {
        let (b, r) = Made.brew(Made.pour), new = try #require(HowItWent(b, r).recipe(of: b)); #expect(new.name == "made-up pours, as brewed"); #expect(new.source.kind == .adaptation); #expect(new.source.credit == "“made-up pours”"); #expect(new.parent == nil); #expect(new.sharedFrom == nil)
        #expect(Set(new.steps.map(\.id)).isDisjoint(with: Made.pour.steps.map(\.id))); #expect(HowItWent(Brew(), Recording()).recipe(of: Brew()) == nil)
    }

    /// The samples of the server's own project, or the real thing: `LINKS=http://localhost:4400 swift test --filter theServerTakesABrew`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LINKS"] != nil)) func theServerTakesABrew() async throws {
        let origin = URL(string: ProcessInfo.processInfo.environment["LINKS"]!)!, c = LinkClient.trying(origin), key = MyLink.newKey()
        for (b, r) in [Made.brew(Made.pour), Made.shot(Made.shot), Made.shot(nil), Made.brew(Made.pour, scale: false)] {
            let copy = SmallCopy(of: b, r, with: Parcel(), by: "someone"), made = try await c.store(copy, key: key), s = try await c.open(made.id)
            #expect(s.went == copy.asOpened?.went); #expect(s.recipe?.name == b.recipe?.name); #expect(s.again?.steps.count == copy.asOpened?.again?.steps.count); try await c.delete(made.id, key: key)
        }
    }
}
