import CryptoKit
@testable import Exchange
import Foundation
import ImageIO
import Model
import Storage
import Synchronization
import Testing

/// Every field the format has, filled in. Each text says where it is from, so nothing can hide in a small copy.
/// A field somebody adds later is filled in here by itself.
func brim(_ shape: Shape, _ place: String) -> JSONValue {
    switch shape {
    case .text: place.hasSuffix(".link") ? .string("https://example.org/\(place)") : .string(place)
    case .number(let r, _): .number(min(max(r?.lowerBound ?? 1, 1), r?.upperBound ?? 1))
    case .whole(let r): .number(Double(r.map { max($0.lowerBound, 1) } ?? 1))
    case .flag: .bool(true)
    case .day: .string("2026-11-20")
    case .moment: .string("2026-11-20T10:00:00.000Z")
    case .id: .string(UUID().uuidString)
    case .choice(let all): .string(all[0])
    case .list(let one): .array([brim(one, place)])
    case .group(let fields): .object(Dictionary(uniqueKeysWithValues: fields.map { ($0.key, brim($0.shape, "\(place).\($0.key)")) }))
    }
}
func brimming<T: Item>(_ type: T.Type) throws -> T { try JSON.decoder().decode(T.self, from: brim(.group(Format.fields(of: T.kind)), T.kind.rawValue).data()) }

/// A recipe with everything, and the things it belongs to.
private func filled() throws -> (recipe: Recipe, library: Parcel) {
    var r = try brimming(Recipe.self), p = Parcel()
    p.coffees = [try brimming(Coffee.self)]; p.brewers = [try brimming(Brewer.self)]; p.grinders = [try brimming(Grinder.self)]; p.waters = [try brimming(Water.self)]
    r.coffee?.id = p.coffees[0].id; r.setup.brewer?.id = p.brewers[0].id; r.setup.grinder?.id = p.grinders[0].id; r.setup.water?.id = p.waters[0].id
    p.recipes = [r]
    return (r, p)
}
/// Where every value is, and every text with its place.
func places(_ v: JSONValue, _ at: String = "") -> (all: Set<String>, texts: [(place: String, text: String)]) {
    switch v {
    case .object(let o): o.reduce(into: (all: [], texts: [])) { sum, x in let p = places(x.value, at.isEmpty ? x.key : "\(at).\(x.key)"); sum.all.formUnion(p.all); sum.texts += p.texts }
    case .array(let a): a.reduce(into: (all: [], texts: [])) { sum, x in let p = places(x, at); sum.all.formUnion(p.all); sum.texts += p.texts }
    case .string(let s): ([at], [(at, s)])
    default: ([at], [])
    }
}
private func words(_ v: JSONValue) throws -> String { String(decoding: try v.data(), as: UTF8.self) }

/// Written out by hand once more, so that a change to the list in the app has to be meant.
private let allowed: Set<String> = {
    func p(_ start: String, _ names: String) -> [String] { names.split(separator: " ").map { "\(start).\($0)" } }
    let curve = "along tolerance points.at points.value"
    return Set(["format", "version"]
        + p("recipes", "id name method methodName coffee.id coffee.name dose water ice addedWater yield temperature time.low time.high source.kind source.credit source.link intent instructions madeFor.name machineNotes tags")
        + p("recipes.setup", "brewer.id brewer.name filter grinder.id grinder.name burrs grind speed water.id water.name slowFeeding.feeder slowFeeding.setting slowFeeding.rate slowFeeding.rateIsMeasured preinfusion pressure heatLevel")
        + p("recipes.setup.accessories", "name use setting diameter innerDiameter doses.low doses.high place")
        + p("recipes.steps", "name note machineNote style lever kind start duration longest target flow.target flow.range.low flow.range.high temperature height.low height.high action strength advance advancePressure until.when until.value")
        + p("recipes.steps.pressure", curve) + p("recipes.steps.flowCurve", curve)
        + p("coffees", "id name roaster country region farm producer variety process altitude.low altitude.high harvest decaf roast meant roasterNotes parts.country parts.region parts.variety parts.process parts.share")
        + p("brewers", "id name use model material size filter basket drain holds") + p("brewers.abilities", "hasGauge isLever setsFlow setsPreinfusion setsPressure setsTemperature takesKettle takesSensor most preinfusion.low preinfusion.high pressure.low pressure.high temperature.low temperature.high levels.name levels.celsius")
        + p("grinders", "id name model burrs burrGeometry burrDiameter settingReference adjustableSpeed speedRange.low speedRange.high")
        + p("waters", "id name hardness alkalinity calcium magnesium bicarbonate sodium potassium chloride sulfate dissolvedSolids basis"))
}()

@Suite struct GoingOnline {
    @Test func onlyWhatIsOnTheListGoesOut() throws {
        let (r, p) = try filled(), copy = SmallCopy(of: r, with: p, by: "someone")
        #expect(copy.problems.isEmpty, "\(copy.problems)")
        let found = places(copy.file)
        #expect(found.all.subtracting(allowed).isEmpty, "\(found.all.subtracting(allowed).sorted())")
        // Everything that may go is there too, or this test would prove little.
        #expect(allowed.subtracting(found.all).isEmpty, "\(allowed.subtracting(found.all).sorted())")
        let text = try words(copy.file)
        for secret in ["validationNote", "changes", "parent", "coffee.notes", "brewer.notes", "grinder.notes", "water.notes", "bags", "currency", "storage", "favorite", "rating", "caption", "sharedFrom", "2026-11-20", "coffee.tags", "coffee.link", "grinder.slowFeeder", "created", "updated", "validated"] { #expect(!text.contains(secret), "\(secret)") }
    }

    @Test func noIdOfThisPhoneGoesOutAndEveryLinkHasNewOnes() throws {
        let (r, p) = try filled(), a = SmallCopy(of: r, with: p), b = SmallCopy(of: r, with: p)
        func ids(_ s: String) -> Set<String> { Set(s.matches(of: /[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/).map { String($0.0).uppercased() }) }
        var mine: Set<String> = []
        for k in ItemKind.allCases { for i in p[k] { mine.formUnion(ids(try words(try Parcel.json(i)))) } }
        let ofA = ids(try words(a.file)), ofB = ids(try words(b.file))
        #expect(mine.count > 10); #expect(ofA.count == 5); #expect(ofA.isDisjoint(with: mine)); #expect(ofA.isDisjoint(with: ofB))
        #expect(a.file["recipes"]?.list?[0]["coffee"]?["id"] == a.file["coffees"]?.list?[0]["id"])
        #expect(a.file["recipes"]?.list?[0]["setup"]?["grinder"]?["id"] == a.file["grinders"]?.list?[0]["id"])
    }

    @Test func aSwitchLeavesOutEverythingOfItsKind() throws {
        var (r, p) = try filled(); r.setup.grind = "23 clicks"
        let shots = [SmallCopy.Of.coffee, .brewer, .grinder].map { SmallCopy.Shot(id: UUID(), of: $0, data: Data([1])) }
        func copy(_ change: (inout SmallCopy.Choice) -> Void) -> SmallCopy { var c = SmallCopy.Choice(); change(&c); return SmallCopy(of: r, with: p, choice: c, pictures: shots) }
        #expect(copy { _ in }.pictures.count == 3)

        let bare = copy { $0.coffee = false }
        #expect(!(try words(bare.file)).contains("coffee.")); #expect(bare.file["coffees"] == nil); #expect(bare.pictures.map(\.of) == [.brewer, .grinder])

        let alone = copy { $0.equipment = false }, text = try words(alone.file)
        for word in ["brewer", "grinder", "madeFor", "machineNote", "accessories", "slowFeeding", "heatLevel", "setup.filter", "burrs", "speed", "23 clicks", "recipe.setup.water"] { #expect(!text.contains(word), "\(word)") }
        #expect(alone.pictures.map(\.of) == [.coffee]); #expect(alone.file["recipes"]?.list?[0]["setup"]?["preinfusion"] != nil)
        r.setup.grind = "medium fine"; #expect(copy { $0.equipment = false }.file["recipes"]?.list?[0]["setup"]?["grind"]?.text == "medium fine")

        let quiet = copy { $0.notes = false }, said = try words(quiet.file)
        for word in ["recipe.intent", "recipe.instructions", "recipe.steps.note", "machineNote", "recipe.tags"] { #expect(!said.contains(word), "\(word)") }
        #expect(copy { $0.pictures = false }.pictures.isEmpty); #expect(copy { $0.without = [shots[0].id] }.pictures.map(\.of) == [.brewer, .grinder])
        for c in [bare, alone, quiet] { #expect(c.problems.isEmpty); #expect(c.asOpened != nil) }
    }

    @Test func whatIsTooLongIsSaidAndNeverCut() throws {
        var (r, p) = try filled()
        r.steps[0].note = String(repeating: "a", count: 1001); #expect(SmallCopy(of: r, with: p).problems == ["step 1, note is too long. 1000 characters fit, and it has 1001"])
        r.steps[0].note = nil; r.steps = Array(repeating: r.steps[0], count: 61); #expect(SmallCopy(of: r, with: p).problems == ["steps has more than 60 steps"])
        r.steps = []; r.name = " "; #expect(SmallCopy(of: r, with: p).problems == ["name is missing"])
        r.name = "a"; #expect(SmallCopy(of: r, with: p, by: String(repeating: "b", count: 61)).problems.count == 1)
        r.source.link = "https://me:secret@example.org"; let c = SmallCopy(of: r, with: p); #expect(c.problems.isEmpty); #expect(!(try words(c.file)).contains("secret"))
        r.steps = (0..<60).map { _ in var s = Step(.pour, target: 100); s.note = String(repeating: "é", count: 900); return s }
        #expect(SmallCopy(of: r, with: p).problems.first?.contains("too long to go online") == true)
        r.name = "abc\u{202E}def\u{200B}"; #expect(Online.clean(r.name) == "abcdef")
    }

    @Test func picturesFit() throws {
        // Noise is the hardest thing to make small.
        func noise(_ w: Int, _ h: Int, clear: Bool) -> Data {
            var bytes = [UInt8](repeating: 255, count: w * h * 4); arc4random_buf(&bytes, bytes.count)
            let image = bytes.withUnsafeMutableBytes { b in
                let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
                if clear { c.clear(CGRect(x: 0, y: 0, width: w / 3, height: h)) }
                return c.makeImage()!
            }
            return Pictures.write(image, .png)!
        }
        func size(_ d: Data) -> (width: Int, height: Int) { Pictures.size(CGImageSourceCreateWithData(d as CFData, nil)!)! }
        let photo = try #require(Pictures.small(noise(2600, 1300, clear: false))), cut = try #require(Pictures.small(noise(900, 900, clear: true)))
        #expect(photo.count <= 300_000); #expect(Pictures.ending(photo) == "jpg"); #expect(size(photo).width <= 2048)
        #expect(cut.count <= 300_000); #expect(Pictures.ending(cut) == "png")
        // Only what is in the frame, and nothing the camera wrote.
        let framed = try #require(Pictures.small(picture(1000), frame: .init(x: 0, y: 0, side: 0.5))); let s = size(framed)
        #expect(s.width == s.height); #expect(Pictures.isReady(framed))
        #expect(Pictures.fromOutside(photo) != nil); #expect(Pictures.fromOutside(Data("<svg/>".utf8)) == nil); #expect(Pictures.fromOutside(photo.prefix(200)) == nil)
        #expect(Pictures.fromOutside(noise(2600, 8, clear: false)) == nil)
    }
}

private let id = "Ab3dEf9hJk"
private func answer(_ copy: SmallCopy, id: String = id, revision: Int = 1, pictures: [JSONValue] = [], _ change: (inout JSONValue) -> Void = { _ in }) throws -> Data {
    var v: JSONValue = .object(["id": .string(id), "link": .string("https://littlecommons.org/r/\(id)"), "revision": .number(Double(revision)), "file": copy.file, "pictures": .array(pictures)])
    v["by"] = copy.by.map { .string($0) }; change(&v)
    return try v.data()
}

@Suite struct OpeningALink {
    @Test func aLinkIsFound() {
        #expect(RecipeLink.id(in: "https://littlecommons.org/r/\(id)") == id); #expect(RecipeLink.id(in: "try this one! littlecommons.org/r/\(id). it's good") == id); #expect(RecipeLink.id(in: "(https://www.littlecommons.org/r/\(id)/)") == id)
        for no in ["http://littlecommons.org/r/\(id)", "https://littlecommons.org.evil.com/r/\(id)", "https://evil.com/r/\(id)", "https://littlecommons.org/r/short", "https://littlecommons.org/r/\(id)/x", "https://a@littlecommons.org/r/\(id)", "https://littlecommons.org/r/Ab3dEf9h0k", "http://localhost:4400/r/\(id)", "{\"link\": \"https://littlecommons.org/r/\(id)\"}", ""] { #expect(RecipeLink.id(in: no) == nil, "\(no)") }
        #expect(RecipeLink.id(in: "http://localhost:4400/r/\(id)", also: URL(string: "http://localhost:4400")) == id)
        #expect(RecipeLink.report(id).absoluteString.hasPrefix("mailto:hello@littlecommons.org?subject=report%20a%20shared%20recipe:%20\(id)&body=https://littlecommons.org/r/\(id)%0A%0Awhat"))
    }

    @Test func theSameRecipeComesBack() throws {
        let (r, p) = try filled(), opened = try SharedRecipe(answer: answer(SmallCopy(of: r, with: p, by: "someone")), id: id)
        #expect(opened.by == "someone"); #expect(opened.recipe!.name == r.name); #expect(opened.recipe!.steps.count == r.steps.count); #expect(opened.recipe!.steps[0].pressure == r.steps[0].pressure)
        #expect(!opened.recipe!.validated); #expect(!opened.recipe!.favorite); #expect(opened.things.coffees[0].bags.isEmpty); #expect(opened.things.count == 4)
    }

    @Test func aDamagedOrHostileAnswerIsRefused() throws {
        let (r, p) = try filled(), good = SmallCopy(of: r, with: p, by: "someone")
        func refused(_ d: @autoclosure () throws -> Data, _ why: LinkProblem = .damaged) { #expect(throws: why) { try SharedRecipe(answer: d(), id: id) } }
        refused(Data()); refused(Data("<html>".utf8)); refused(try answer(good).dropLast(20)); refused(Data(repeating: 32, count: 200_000))
        refused(try answer(good, id: "Zb3dEf9hJk")); refused(try answer(good) { $0["revision"] = .number(-1) }); refused(try answer(good) { $0["revision"] = .number(1.5) }); refused(try answer(good) { $0["file"] = nil }); refused(try answer(good) { $0["file"] = .string("x") })
        refused(try answer(good) { $0["file"]?["recipes"] = .array([]) }); refused(try answer(good) { $0["file"]?["format"] = .string("other") })
        refused(try answer(good) { $0["file"]?["version"] = .number(99) }, .newer)
        func inRecipe(_ key: String, _ v: JSONValue) throws -> Data { try answer(good) { a in var one = a["file"]!["recipes"]!.list![0]; one[key] = v; a["file"]?["recipes"] = .array([one]) } }
        refused(try inRecipe("dose", .number(1e12))); refused(try inRecipe("dose", .string("15"))); refused(try inRecipe("name", .string(String(repeating: "x", count: 5000)))); refused(try inRecipe("method", .string("bomb")))
        refused(try inRecipe("steps", .array(Array(repeating: .object(["kind": .string("wait")]), count: 61))))
        refused(Data(String(repeating: "[", count: 5000).utf8))
        // What isn't on the list is dropped, whatever it is.
        let more = try SharedRecipe(answer: answer(good) { a in var one = a["file"]!["recipes"]!.list![0]; one["validated"] = .bool(true); one["favorite"] = .bool(true); one["parent"] = .object(["name": .string("x")]); a["file"]?["recipes"] = .array([one]); a["file"]?["brews"] = .array([.object([:])]); a["file"]?["sharedLinks"] = .array([]); a["by"] = .string(String(repeating: "x", count: 100)) }, id: id)
        #expect(!more.recipe!.validated); #expect(!more.recipe!.favorite); #expect(more.recipe!.parent == nil); #expect(more.things.brews.isEmpty); #expect(more.by == nil)
    }

    @Test func picturesOnlyComeFromTheirOwnLink() throws {
        let (r, p) = try filled(), copy = SmallCopy(of: r, with: p)
        func shown(_ link: String) throws -> Int { try SharedRecipe(answer: answer(copy, pictures: [.object(["of": .string("coffee"), "link": .string(link)])]), id: id).pictures.count }
        #expect(try shown("https://littlecommons.org/r/\(id)/1-1-0a1b2c3d.jpg") == 1); #expect(try shown("https://littlecommons.org/r/\(id)/1-1-0a1b2c3d.png") == 1)
        for no in ["https://evil.com/r/\(id)/1-1-0a1b2c3d.jpg", "http://littlecommons.org/r/\(id)/1-1-0a1b2c3d.jpg", "https://littlecommons.org/r/Zb3dEf9hJk/1.jpg", "https://littlecommons.org/r/\(id)/../../x.jpg", "https://littlecommons.org/r/\(id)/1.jpg?who=me", "https://x@littlecommons.org/r/\(id)/1.jpg", "file:///etc/passwd", ""] { #expect(try shown(no) == 0, "\(no)") }
        #expect(try SharedRecipe(answer: answer(copy, pictures: (0..<9).map { .object(["of": .string("coffee"), "link": .string("https://littlecommons.org/r/\(id)/1-\($0)-0a1b2c3d.jpg")]) }), id: id).pictures.count == 3)
    }
}

@Suite struct KeepingALink {
    /// Somebody's recipe, and a library with some of the same things in it.
    private func opened(_ by: String? = "someone", revision: Int = 1, coffee: Bool = true) throws -> SharedRecipe {
        var r = Recipe(name: "slow one", dose: 15); r.water = 240; r.steps = [Step(.pour, duration: 40, target: 240)]
        var p = Parcel(), c = Coffee(name: "Example Hill"); c.roaster = "someone's roastery"; var g = Grinder(name: "my grinder"); g.model = "DF83V"; g.burrs = "SSP"
        p.coffees = [c]; p.grinders = [g]; p.brewers = [Brewer(name: "V60")]; r.coffee = Link(id: c.id, name: c.name); r.setup.grinder = Link(id: g.id, name: g.name); r.setup.brewer = Link(id: p.brewers[0].id, name: "V60"); r.setup.burrs = "SSP"; r.setup.grind = "62"
        var choice = SmallCopy.Choice(); choice.coffee = coffee
        var s = try SharedRecipe(answer: answer(SmallCopy(of: r, with: p, choice: choice, by: by), revision: revision), id: id)
        s.pictures = [.init(of: .coffee, data: Pictures.prepare(picture()))]
        return s
    }
    @Test func thePersonsOwnThingsAreFound() throws {
        let s = try opened(); var p = Parcel()
        #expect(s.suggested(in: p) == [.coffee: .name, .brewer: .name, .grinder: .name])
        var g = Grinder(name: "DF83V"); g.burrs = "ssp"; p.grinders = [g]; p.brewers = [Brewer(name: "v60")]; var c = Coffee(name: "example hill"); c.roaster = "another"; p.coffees = [c]
        #expect(s.suggested(in: p) == [.coffee: .name, .brewer: .mine(p.brewers[0].id), .grinder: .mine(g.id)])
        // Other burrs aren't the same grinder, and of two nobody can know which.
        p.grinders[0].burrs = "stock"; p.brewers.append(Brewer(name: "V60")); #expect(s.suggested(in: p) == [.coffee: .name, .brewer: .name, .grinder: .name])
    }
    @Test func keepingBringsOnlyWhatWasChosen() throws {
        let s = try opened(); var p = Parcel(); p.brewers = [Brewer(name: "V60")]; p.recipes = [Recipe(name: "slow one", dose: 18)]
        let plan = s.plan([.brewer: .mine(p.brewers[0].id), .coffee: .add], into: p)
        #expect(plan.problems.isEmpty, "\(plan.problems)"); #expect(Set(plan.entries.map(\.kind)) == [.recipe, .coffee]); #expect(plan.entries.allSatisfy { $0.status == .new && $0.choice == .add }); #expect(plan.pictures.count == 1)
        let r = try #require(plan.entries.compactMap { $0.item as? Recipe }.first), c = try #require(plan.entries.compactMap { $0.item as? Coffee }.first)
        #expect(r.setup.brewer?.id == p.brewers[0].id); #expect(r.coffee?.id == c.id); #expect(r.setup.grinder == Link(id: nil, name: "my grinder")); #expect(r.setup.grind == "62"); #expect(c.pictures.count == 1)
        #expect(r.sharedFrom == .init(id: id, revision: 1)); #expect(r.source.kind == .community); #expect(r.source.credit == "someone"); #expect(!r.validated); #expect(r.version == 1)
        // Kept twice, it is there twice, and the first one stays as it was.
        #expect(try s.plan([:], into: p).changes().count == 1); #expect(s.plan([:], into: p).entries[0].item?.id != r.id)
    }
    @Test func onAnotherGrinderTheSettingSaysWhoseItIs() throws {
        let s = try opened(); var p = Parcel(); var g = Grinder(name: "another one"); g.burrs = "steel"; p.grinders = [g]; p.coffees = [Coffee(name: "something else")]
        let r = try #require(s.plan([.grinder: .mine(g.id), .coffee: .mine(p.coffees[0].id)], into: p).entries.first?.item as? Recipe)
        #expect(r.setup.grinder == Link(id: g.id, name: "another one")); #expect(r.setup.grind == "62 on the my grinder"); #expect(r.setup.burrs == nil); #expect(r.coffee?.id == p.coffees[0].id)
        // What was chosen once is suggested for the newer one too.
        #expect(s.suggested(in: p, after: r) == [.coffee: .mine(p.coffees[0].id), .brewer: .name, .grinder: .mine(g.id)])
        // But not for something the recipe doesn't name anymore.
        #expect(try opened(revision: 2, coffee: false).suggested(in: p, after: r)[.coffee] == nil)
    }
    @Test func aNewerOneIsTheNextVersion() throws {
        let first = try #require(try opened().plan([:], into: Parcel()).entries.first?.item as? Recipe); var p = Parcel(); p.recipes = [first]
        let plan = try opened(revision: 3).plan([:], into: p, after: first), r = try #require(plan.entries.first?.item as? Recipe)
        #expect(plan.entries.count == 1); #expect(r.version == 2); #expect(r.parent?.id == first.id); #expect(r.sharedFrom?.revision == 3); #expect(plan.problems.isEmpty)
    }
    @Test func theLinkStaysOutOfWhatIsSharedAgain() throws {
        let r = try #require(try opened().plan([:], into: Parcel()).entries.first?.item as? Recipe)
        #expect(!(try words(SmallCopy(of: r, with: Parcel()).file)).contains(id))
    }
}

@Suite struct SecretKeys {
    private func link(_ id: String = id, _ name: String = "slow one") -> MyLink { MyLink(id: id, key: MyLink.newKey(), recipe: UUID(), name: name, by: nil, choice: .init(), revision: 1, made: Date(timeIntervalSince1970: 1_800_000_000)) }

    @Test func aKeyIsNeverInSomethingShared() throws {
        let l = link(), (r, p) = try filled()
        #expect(l.key.count == 43); #expect(l.key != link().key); #expect(l.isWhole)
        var all: [String] = [String(decoding: try Exporter.json(p), as: UTF8.self), String(decoding: try #require(try Zip.read(try Exporter.zip(p))["export.json"]), as: UTF8.self), try words(SmallCopy(of: r, with: p).file)]
        all.append(String(decoding: try SmallCopy(of: r, with: p).text, as: UTF8.self))
        for k in ItemKind.allCases { for i in p[k] { all.append(try words(try Parcel.json(i))) } }
        for text in all { #expect(!text.contains(l.key)); #expect(!text.contains("sharedLinks")); #expect(!text.contains("\"key\"")) }
        // No item has a place for one, so there is nothing to forget.
        #expect(!(try words(try Format.jsonSchema())).contains("sharedLinks"))
    }

    @Test func aCompleteCopyBringsThemBack() async throws {
        let old = try FromBeanconquerorsFolder.fresh(), l = link(), other = link("Zb3dEf9hJk", "another"); try await old.apply([.save(Recipe(name: "a", dose: 15)), .putFact(l.fact, JSON.encoder().encode(l)), .putFact(other.fact, JSON.encoder().encode(other))])
        let kept = try await old.facts(MyLink.place).values.map { try JSON.decoder().decode(MyLink.self, from: $0) }; #expect(Set(kept) == [l, other])
        var p = Parcel(); p.recipes = try await old.all(Recipe.self).items
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).zip"); defer { try? FileManager.default.removeItem(at: url) }
        try await Backup.write(p, links: [l, other], to: url, recording: { _ in nil }, picture: { _ in nil })
        for file in [try Data(contentsOf: url), try Exporter.zip(p, links: [l, other])] {
            let new = try FromBeanconquerorsFolder.fresh(); var mine = l; mine.name = "changed here"; try await new.apply([.putFact(mine.fact, JSON.encoder().encode(mine))])
            let plan = Importer.plan(file, into: Parcel(), links: [l.id]); #expect(plan.issues.isEmpty); #expect(plan.links == [other]); #expect(plan.canImport)
            let undo = try await new.apply(plan.changes()); #expect(try await new.facts(MyLink.place).count == 2)
            // The one that was there stays as it was, also after taking the import back.
            #expect(try JSON.decoder().decode(MyLink.self, from: #require(await new.fact(l.fact))) == mine)
            try await new.apply(undo); #expect(try await new.facts(MyLink.place).keys.sorted() == [l.fact])
            var without = plan; without.takesLinks = false; #expect(try without.changes().count == 1)
            #expect(!Importer.plan(file, into: p, links: [l.id, other.id]).canImport); #expect(Importer.plan(file, into: p).canImport)
        }
    }

    @Test func aBrokenOneIsLeftOut() throws {
        var bad = link(); bad.key = "short"; var odd = link(); odd.id = "../../etc"
        #expect(MyLink.read(try MyLink.json([bad, odd, link(), link()])).count == 1); #expect(MyLink.read(.string("x")).isEmpty); #expect(MyLink.read(nil).isEmpty)
    }
}

/// The server's side of the agreement, made up, so that the app's side can be checked without one.
private final class PretendServer: AppProof, Sendable {
    struct State { var log: [String] = [], devices: Set<String> = [], known: String?, n = 0, fail: [(path: String, status: Int, code: String)] = [], stored: [String: Data] = [:], last: URLRequest?, lost = false }
    let state = Mutex(State())
    func newKey() -> String { state.withLock { $0.n += 1; $0.log.append("key"); return "device\($0.n)" } }
    func attest(_ key: String, hash: Data) -> Data { #expect(hash.count == 32); return Data("\(key):".utf8) + hash }
    func assert(_ key: String, hash: Data) -> Data { #expect(hash.count == 32); return Data("\(key):".utf8) + hash }
    func client() -> LinkClient { LinkClient(proof: self, known: { self.state.withLock(\.known) }, remember: { k in self.state.withLock { $0.known = k } }) { r, _ in try self.answer(r) } }

    private func answer(_ r: URLRequest) throws -> (Data, Int) {
        let path = r.url!.path(), method = r.httpMethod!, body = r.httpBody ?? Data()
        #expect(r.url!.host() == "littlecommons.org")
        return try state.withLock { s in
            s.log.append("\(method) \(path)")
            if let i = s.fail.firstIndex(where: { $0.path == path }) {
                let f = s.fail.remove(at: i); if f.code == "offline" { throw LinkProblem.offline }
                return (Data(#"{"error":"\#(f.code)","detail":"the words of the server"}"#.utf8), f.status)
            }
            func ok(_ v: [String: JSONValue], _ status: Int = 200) throws -> (Data, Int) { (try JSONValue.object(v).data(), status) }
            switch (method, path) {
            case ("POST", "/r/api/challenge"): s.n += 1; return try ok(["challenge": .string("challenge\(s.n)")])
            case ("POST", "/r/api/device"):
                let v = try JSONValue(data: body), key = v["key"]!.text!, hash = Data(SHA256.hash(data: Data("challenge\(s.n)".utf8)))
                #expect(v["challenge"]?.text == "challenge\(s.n)"); #expect(v["attestation"]?.text == (Data("\(key):".utf8) + hash).base64EncodedString())
                s.devices.insert(key); return try ok(["ok": .bool(true)], 201)
            case ("POST", "/r/api/recipes"), ("PUT", "/r/api/recipes/\(id)"):
                func hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
                func head(_ k: String) -> String { r.value(forHTTPHeaderField: k) ?? "" }
                guard s.devices.contains(head("ladera-device")) else { return (Data(#"{"error":"device"}"#.utf8), 401) }
                let said = "challenge\(s.n)\n\(method) \(path)\n\(hex(body))\n\(hex(Data(head("ladera-key").utf8)))"
                #expect(head("ladera-challenge") == "challenge\(s.n)"); #expect(head("ladera-key").count == 43)
                #expect(head("ladera-assertion") == (Data("\(head("ladera-device")):".utf8) + Data(SHA256.hash(data: Data(said.utf8)))).base64EncodedString())
                s.last = r; return try ok(["id": .string(id), "link": .string("x"), "revision": .number(method == "POST" ? 1 : 2)], method == "POST" ? 201 : 200)
            case ("DELETE", "/r/api/recipes/\(id)"): #expect(r.value(forHTTPHeaderField: "ladera-key")?.count == 43); return try ok(["ok": .bool(true)])
            default: return (Data(#"{"error":"gone"}"#.utf8), 404)
            }
        }
    }
    func fails(_ path: String, _ code: String, _ status: Int = 400) { state.withLock { $0.fail.append((path, status, code)) } }
    var log: [String] { state.withLock { let l = $0.log; $0.log = []; return l } }
}

@Suite struct TalkingToTheServer {
    private let recipes = "/r/api/recipes", key = MyLink.newKey()
    private func copy() throws -> SmallCopy { let (r, p) = try filled(); return SmallCopy(of: r, with: p, by: "someone", pictures: [.init(id: UUID(), of: .coffee, data: Pictures.small(picture())!)]) }

    @Test func aLinkIsMadeAndChangedAndDeleted() async throws {
        let s = PretendServer(), c = s.client(), copy = try copy()
        #expect(try await c.store(copy, key: key) == .init(id: id, revision: 1))
        #expect(s.log == ["key", "POST /r/api/challenge", "POST /r/api/device", "POST /r/api/challenge", "POST /r/api/recipes"])
        let last = s.state.withLock(\.last), r = try #require(last), body = String(decoding: r.httpBody!, as: UTF8.self), mark = try #require(r.value(forHTTPHeaderField: "Content-Type")?.components(separatedBy: "boundary=").last)
        #expect(body.components(separatedBy: "--\(mark)").count == 4); #expect(body.contains(#"name="picture"; filename="1.jpg""#)); #expect(body.contains(#""by":"someone""#)); #expect(!body.contains(key))
        // The second time nobody has to be introduced.
        #expect(try await c.store(copy, key: key, at: id) == .init(id: id, revision: 2)); #expect(s.log == ["POST /r/api/challenge", "PUT /r/api/recipes/\(id)"])
        try await c.delete(id, key: key); #expect(s.log == ["DELETE /r/api/recipes/\(id)"])
        // What is gone already is deleted.
        s.fails("/r/api/recipes/\(id)", "gone", 404); try await c.delete(id, key: key)
        s.fails("/r/api/recipes/\(id)", "offline"); await #expect(throws: LinkProblem.offline) { try await c.delete(id, key: key) }
    }

    @Test func aServerThatForgotThisPhoneIsToldAgain() async throws {
        let s = PretendServer(), c = s.client(); s.state.withLock { $0.known = "old" }
        _ = try await c.store(copy(), key: key); #expect(s.log.filter { $0 == "key" }.count == 1); #expect(s.state.withLock(\.known) == "device2")
        // But never without an end.
        s.fails(recipes, "device", 401); s.fails(recipes, "device", 401); s.fails(recipes, "device", 401)
        await #expect(throws: LinkProblem.device) { _ = try await c.store(copy(), key: key) }
        #expect(s.log.filter { $0 == "POST /r/api/recipes" }.count == 2)
    }

    @Test(arguments: ["challenge", "app"]) func aStaleChallengeIsTriedOnceMore(_ code: String) async throws {
        let s = PretendServer(), c = s.client(); s.fails(recipes, code)
        _ = try await c.store(copy(), key: key); #expect(s.log.filter { $0 == "POST /r/api/recipes" }.count == 2)
        s.fails(recipes, code); s.fails(recipes, code); await #expect(throws: (code == "app" ? LinkProblem.app : .challenge)) { _ = try await c.store(copy(), key: key) }
    }

    @Test func everyErrorHasWords() async throws {
        let s = PretendServer(), c = s.client(), copy = try copy()
        let all: [(String, LinkProblem)] = [("key", .key), ("format", .format("the words of the server")), ("picture", .picture("the words of the server")), ("large", .large), ("words", .words), ("full", .full), ("slow", .slow), ("closed", .closed), ("blocked", .blocked), ("gone", .gone), ("changed", .changed), ("broke", .broke), ("offline", .offline), ("what", .broke)]
        for (code, problem) in all { s.fails(recipes, code); await #expect(throws: problem) { _ = try await c.store(copy, key: key) }; #expect(problem.words.count > 40) }
        #expect(LinkProblem.read(Data("<html>".utf8), status: 502) == .broke); #expect(LinkProblem.read(Data(), status: 404) == .gone); #expect(LinkProblem.read(Data(), status: 429) == .slow)
        // Something that can't go online never leaves.
        var (r, p) = try filled(); r.name = ""; _ = s.log
        await #expect(throws: LinkProblem.self) { _ = try await c.store(SmallCopy(of: r, with: p), key: key) }; #expect(s.log.isEmpty); p = Parcel()
    }

    /// The real server on this Mac with its stand-in for Apple: `LINKS=http://localhost:4400 swift test --filter TheWholeWay`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LINKS"] != nil)) func theWholeWayWithTheRealServer() async throws {
        let c = LinkClient.trying(URL(string: ProcessInfo.processInfo.environment["LINKS"]!)!)
        let copy = try copy(), made = try await c.store(copy, key: key)
        let opened = try await c.open(made.id); #expect(opened.by == "someone"); #expect(opened.pictures.count == 1); #expect(opened.recipe?.name == copy.asOpened?.recipe?.name)
        #expect(places(opened.file).all == places(copy.file).all)
        let shot = try #require(try await c.picture(opened.pictures[0])); #expect(shot.count > 100)
        #expect(try await c.store(copy, key: key, at: made.id).revision == 2)
        await #expect(throws: LinkProblem.key) { _ = try await c.store(copy, key: MyLink.newKey(), at: made.id) }; await #expect(throws: LinkProblem.key) { try await c.delete(made.id, key: MyLink.newKey()) }
        try await c.delete(made.id, key: key); await #expect(throws: LinkProblem.gone) { _ = try await c.open(made.id) }
        try await c.delete(made.id, key: key)
    }
}

extension LinkClient {
    /// Talks to the server on this Mac, with its stand-in for Apple.
    static func trying(_ origin: URL) -> LinkClient {
        let s = PretendServer()
        struct Stand: AppProof {
            let origin: URL
            func ask(_ path: String, _ v: [String: JSONValue]) async throws -> JSONValue {
                var r = URLRequest(url: origin.appending(path: "pretend/\(path)")); r.httpMethod = "POST"; r.httpBody = try JSONValue.object(v).data(); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                return try JSONValue(data: await URLSession.shared.data(for: r).0)
            }
            func newKey() async throws -> String { try #require(await ask("key", [:])["key"]?.text) }
            func attest(_ key: String, hash: Data) async throws -> Data { try #require(await Data(base64Encoded: ask("attest", ["key": .string(key), "hash": .string(hash.base64EncodedString())])["attestation"]?.text ?? "")) }
            func assert(_ key: String, hash: Data) async throws -> Data { try #require(await Data(base64Encoded: ask("assert", ["key": .string(key), "hash": .string(hash.base64EncodedString())])["assertion"]?.text ?? "")) }
        }
        return LinkClient(origin: origin, proof: Stand(origin: origin), known: { s.state.withLock(\.known) }, remember: { k in s.state.withLock { $0.known = k } }) { r, _ in let (d, a) = try await URLSession.shared.data(for: r); return (d, (a as! HTTPURLResponse).statusCode) }
    }
}
