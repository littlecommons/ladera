#if DEBUG
import Brewing
import Model
import Simulation
import Storage
import SwiftUI

/// Made-up coffees and simulated brews for looking at the screens. Never part of a released app.
enum Demo {
    static func fill(_ library: Library) async {
        var changes: [Change] = []
        func put<T: Item>(_ i: T) { if let c = try? Change.save(i) { changes.append(c) } }
        func day(_ ago: Int) -> Day { Day(Date.now.addingTimeInterval(-86_400 * Double(ago))) }

        var coffees: [Coffee] = []
        let samples: [(String, String, String, String, String, [String], UInt32, UInt32)] = [("Example Lot 12", "Test Roastery", "Colombia", "Chiroso", "washed", ["jasmine", "peach"], 0xC9D3E8, 0x3D4F8A), ("A coffee with quite a long name from a small farm", "Another Test Roastery", "Ethiopia", "74158", "natural", ["strawberry"], 0xF0C4C0, 0xA33A4A), ("Sample Decaf", "Test Roastery", "Colombia", "Caturra", "sugarcane decaf", ["cocoa"], 0xCFE0C6, 0x3F6B45)]
        for (i, x) in samples.enumerated() {
            var c = Coffee(name: x.0); c.roaster = x.1; c.country = x.2; c.variety = x.3; c.process = x.4; c.roasterNotes = x.5; c.created = .now.addingTimeInterval(-Double(i) * 1000); c.favorite = i == 0
            var b = Bag(roasted: day(30 - i * 6), grams: i == 0 ? 250 : 200)
            if i == 0 { try? b.divide(into: 6, of: 15, style: .dose, on: day(16), freeze: true); try? b.correct(container: nil, to: 92) }
            if i == 1 { try? b.setFrozen(true, container: nil, on: day(9)) }
            if i == 2 { try? b.correct(container: nil, to: 34) }
            c.bags = [b]
            let p = Picture(); if let d = bagPicture(x.0, x.6, x.7) { c.pictures = [p]; changes.append(.putPicture(p.id, d)) }
            if Rehearsals.has("-liked"), i == 0 { c.roast = .mediumLight; c.meant = .both; c.decaf = true; c.parts = [BlendPart(country: "Colombia", share: 60), BlendPart(country: "Ethiopia", share: 40)]; c.parts[1].process = "natural" }
            coffees.append(c); put(c)
        }
        var shot = Recipe(name: "Test espresso profile", method: .lowPressure, dose: 18); shot.yield = 40; shot.temperature = 92; shot.time = Span(28, 40)
        var a = Step(.stage, name: "soak", duration: 8); a.pressure = Curve([.init(0, 2)], tolerance: 0.5); a.advance = .time
        var b = Step(.stage, name: "rise", duration: 5); b.pressure = Curve([.init(0, 2), .init(5, 6)], tolerance: 0.6); b.advance = .time
        var c = Step(.stage, name: "let it fall", target: 40); c.pressure = Curve(along: .yield, [.init(4, 6), .init(40, 3)], tolerance: 0.6); c.advance = .weight
        shot.steps = [a, b, c]; put(shot)
        let recipes = library.parcel.recipes + [shot], grinder = library.parcel.grinders.first
        var made: [(Brew, Recording)] = []
        for n in 0..<6 {
            let recipe = recipes[n % recipes.count]
            var habits = Barista.Habits(); habits.hand = [1.0, 1, 1.12, 0.95, 0.9, 1.05][n]; habits.wobble = [0.3, 0.3, 0.8, 0.5, 0.4, 0.3][n]; habits.drains = [62, 60, 75, 60, 50, 66][n]
            let seed = UInt64(n + 3)
            var draft = Brew(); draft.recipe = recipe; draft.method = recipe.method; draft.dose = recipe.dose; draft.temperature = recipe.temperature; draft.setup = recipe.setup; draft.grinder = grinder; draft.simulated = true
            draft.coffee = BrewCoffee(coffees[n % 3], bag: coffees[n % 3].bags.first); draft.started = .now.addingTimeInterval(-Double(n) * 86_400 * 1.7 - 5000)
            draft.devices = [BrewDevice(name: "simulated scale", model: "simulated")]
            let empty = draft
            let (b, r) = await Task.detached { let x = Rehearsal.perform(recipe, habits: habits, seed: seed); return (x.run.result(into: empty), x.run.recording) }.value
            var brew = b
            if n < 4 { var t = Tasting(); t.enjoyment = [8, 7, 5, 9][n]; t.words = [["jasmine", "ripe peach"], ["sweet", "heavy"], ["thin", "sharp"], ["floral", "clear"]][n]; t[.sweetness] = [8, 7, 4, 8][n]; t[.acidity] = [6, 5, 8, 6][n]; t[.clarity] = [9, 5, 6, 8][n]; brew.tasting = t }
            if Rehearsals.has("-liked") { brew.simulated = false }
            made.append((brew, r))
        }
        for (b, r) in made { put(b); if let c = try? Change.save(r, for: b.id) { changes.append(c) } }
        // What someone would have after a while: a machine, small things, empty weights, and a calendar brewed with one recipe.
        for search in ["58 plus 2", "bambino", "kalita wave 185", "df64"] { if let p = Preset.all.first(where: { $0.matches(search) }) { func add(_ i: any Item) { put(i) }; add(p.item) } }
        var feeder = Accessory(name: "slow feeder", use: .slowFeeder); feeder.setting = "4"; feeder.rate = 1.2; put(feeder)
        put(Accessory(name: "strength meter", use: .tdsMeter))
        var color = Accessory(name: "roast meter", use: .colorMeter); color.scale = "Agtron"; put(color)
        var server = Vessel(name: "glass server", use: .server, grams: 402.3); server.isWeighed = true; put(server); put(Vessel(name: "blue cup", use: .cup, grams: 312.8))
        if let base = library.parcel.recipes.first(where: { !$0.method.weighsBeverage }) {
            var calendar = Model.Collection(name: "advent calendar"); calendar.numbered = true
            for (i, c) in coffees.enumerated() {
                calendar.entries.append(.init(number: i + 1, coffee: Link(id: c.id, name: c.name)))
                var v = Variation(of: base), new = base; v.coffee = Link(id: c.id, name: c.name); v.collection = Link(id: calendar.id, name: calendar.name); v.number = i + 1
                if i == 0 { new.temperature = 95; new.setup.grind = "56" }
                if i == 1 { new = new.scaled(to: 250); new.setup.grind = "a little finer"; if let s = new.steps.firstIndex(where: { $0.kind == .handsOn }) { new.steps[s].duration = 8 } }
                v.take(new, over: base); put(v)
            }
            put(calendar)
        }
        await library.apply(changes)
    }

    /// A drawn bag, so the screens show something like a photograph.
    /// Something like a photo of a white dripper on a table.
    static func photo(_ size: CGSize) -> Data {
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).jpegData(withCompressionQuality: 0.9) { c in
            UIColor(red: 0.55, green: 0.62, blue: 0.66, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.42, green: 0.29, blue: 0.2, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: size.height * 0.6, width: size.width, height: size.height * 0.4))
            let m = CGPoint.zero, k = min(size.width, size.height) / 900
            c.cgContext.translateBy(x: size.width / 2, y: size.height * 0.55); c.cgContext.scaleBy(x: k, y: k)
            UIColor.white.setFill(); let p = UIBezierPath(); p.move(to: CGPoint(x: m.x - 280, y: m.y - 240)); p.addLine(to: CGPoint(x: m.x - 80, y: m.y + 150)); p.addLine(to: CGPoint(x: m.x + 80, y: m.y + 150)); p.addLine(to: CGPoint(x: m.x + 280, y: m.y - 240)); p.fill()
            UIBezierPath(ovalIn: CGRect(x: m.x - 220, y: m.y + 120, width: 440, height: 80)).fill()
            UIColor(red: 0.85, green: 0.78, blue: 0.66, alpha: 1).setFill(); UIBezierPath(ovalIn: CGRect(x: m.x - 280, y: m.y - 310, width: 560, height: 140)).fill()
        }
    }
    /// A made-up machine with nothing behind it and a soft edge, dark or pale.
    static func cutOut(_ light: Double) -> Data {
        let size = CGSize(width: 1500, height: 1100)
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).pngData { c in
            let g = c.cgContext, tone = { (v: Double) in UIColor(white: v, alpha: 1) }
            g.setShadow(offset: .zero, blur: 5, color: tone(light).cgColor)
            tone(light).setFill(); UIBezierPath(roundedRect: CGRect(x: 250, y: 250, width: 620, height: 170), cornerRadius: 50).fill()
            UIBezierPath(roundedRect: CGRect(x: 640, y: 300, width: 200, height: 560), cornerRadius: 40).fill(); UIBezierPath(roundedRect: CGRect(x: 220, y: 820, width: 680, height: 110), cornerRadius: 40).fill()
            g.setShadow(offset: .zero, blur: 0, color: nil)
            tone(light < 0.5 ? light + 0.12 : light - 0.12).setFill(); UIBezierPath(ovalIn: CGRect(x: 300, y: 285, width: 100, height: 100)).fill(); UIBezierPath(rect: CGRect(x: 660, y: 480, width: 160, height: 14)).fill()
        }
    }
    private static func bagPicture(_ name: String, _ back: UInt32, _ front: UInt32) -> Data? {
        func color(_ v: UInt32) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
        let view = ZStack { color(back); RoundedRectangle(cornerRadius: 22).fill(color(front)).frame(width: 400, height: 540).overlay(alignment: .topLeading) { Text(name).font(.system(size: 46, weight: .bold)).foregroundStyle(.white).padding(36) } }.frame(width: 800, height: 800)
        return ImageRenderer(content: view).uiImage?.jpegData(compressionQuality: 0.85)
    }
}
#endif

#if DEBUG
extension Demo {
    /// Stages that end in more than one way, with a falling pressure that only the newer list can say.
    static func endings(_ library: Library) async {
        if Rehearsals.has("-bed") {
            func pour(_ name: String, _ s: Double, _ to: Double, _ flow: Double) -> Step { var p = Step(.pour, name: name, duration: s, target: to); p.flow = FlowTarget(flow); return p }
            func wait(_ s: Double, _ note: String?, _ until: Ending...) -> Step { var w = Step(.wait, duration: s); w.end(when: until); w.note = note; return w }
            var r = Recipe(name: "slow fill, long fall", method: .pourOver, dose: 15); r.water = 250; r.temperature = 94; r.time = Span(150, 190)
            r.steps = [pour("bloom", 10, 45, 4.5), wait(30, nil, Ending(.time, 30)), pour("second pour", 21, 150, 5), wait(25, "the water is about 1 cm above the coffee", Ending(.pour), Ending(.time, 32)), pour("last pour", 20, 250, 5), Step(.drawdown)]
            await library.save(r); return
        }
        if Rehearsals.has("-flow") {
            func stage(_ name: String, _ points: [Curve.Point], _ until: Ending...) -> Step { var s = Step(.stage, name: name); s.pressure = Curve(points, tolerance: 0.6); s.end(when: until); return s }
            var r = Recipe(name: "slow fill, long fall", method: .lever, dose: 18); r.yield = 42; r.temperature = 92; r.time = Span(28, 45)
            r.steps = [stage("soak", [.init(0, 3)], Ending(.firstDrip), Ending(.time, 18)), stage("hold eight", [.init(0, 3), .init(4, 8)], Ending(.flowOver, 2.2), Ending(.weight, 26), Ending(.time, 25)), stage("ease off", [.init(0, 7), .init(15, 4)], Ending(.weight, 42))]
            await library.save(r); return
        }
        func stage(_ name: String, _ points: [Curve.Point], usual: Double?, _ until: Ending...) -> Step { var s = Step(.stage, name: name, duration: usual); s.pressure = Curve(points, tolerance: 0.6); s.end(when: until); if until.first?.when != .time { s.duration = usual }; return s }
        let isWeak = Rehearsals.has("-weak"), out = isWeak ? 90.0 : 40
        var r = Recipe(name: "slow fill, long fall", method: .lever, dose: 18); r.yield = out; r.temperature = 93; r.time = Span(30, 45)
        r.steps = [stage("soak", [.init(0, 2)], usual: 8, Ending(.firstDrip), Ending(.time, 15)), stage("press", [.init(0, 2), .init(6, 8)], usual: 6, Ending(.pressureOver, isWeak ? 9.5 : 7.5), Ending(.weight, isWeak ? 50 : 14), Ending(.time, 12)),
                   stage("let it fall", [.init(0, 8), .init(12, 3)], usual: 10, Ending(.pressureUnder, 4), Ending(.weight, isWeak ? 60 : 32), Ending(.time, 20)), stage("ease off", [.init(0, 3)], usual: nil, Ending(.weight, out))]
        await library.save(r)
    }
    static func madeFor(_ library: Library) async {
        func preset<T: Item>(_ all: [Preset], _ name: String) -> T? { all.first { $0.name == name }?.item as? T }
        guard let flair: Brewer = preset(Preset.machines, "Flair 58 Plus 2"), let box: Brewer = preset(Preset.machines, "Breville Bambino Plus") else { return }
        await library.save(flair); await library.save(box)
        var r = Recipe.starter(.espresso); r.name = "deep and narrow"; r = r.scaled(to: 45); r.dose = 18; r.temperature = 93; let on = Rehearsals.has("-box") ? box : flair; r.setup.brewer = Link(id: on.id, name: on.name)
        for (name, p) in [("step-down basket", PuckPart.basket), ("49 mm paper filter", .under), ("honeycomb screen", .top)] { if let a: Accessory = preset(Preset.accessories, name) { await library.save(a); r.setup.put(a, p) } }
        r.machineNotes = ["turn it up to three lights"]; if !r.steps.isEmpty { r.steps[0].machineNote = "lift the lever slowly until water shows" }
        await library.save(r)
    }
}

extension Demo {
    /// A made-up shot at low pressure with much flow, as a real scale and sensor would have written it down, and what an older
    /// "replay" left of it. The coffee was used once.
    static func soft(_ library: Library) async {
        var coffee = Coffee(name: "Sample Lot 7"); coffee.roaster = "Test Roastery"; coffee.country = "Ethiopia"; coffee.bags = [Bag(roasted: Day(Date.now.addingTimeInterval(-86_400 * 41)), grams: 100)]
        var mill = Grinder(name: "Test Mill 83, 83mm SSP"); mill.burrs = "83mm SSP"
        var machine = Preset.machines.first { $0.name == "Flair 58 Plus 2" }!.item as! Brewer; machine.created = .now
        func stage(_ name: String, _ s: Double, _ points: [Curve.Point]) -> Step { var x = Step(.stage, name: name, duration: s); x.pressure = Curve(points, tolerance: 0.4); x.advance = .time; return x }
        var r = Recipe(name: "soft test soup", method: .lowPressure, dose: 15); r.yield = 60; r.temperature = 90; r.time = Span(18, 24); r.setup.grinder = Link(id: mill.id, name: mill.name); r.setup.grind = "14"; r.setup.speed = 300; r.setup.filter = "bottom paper filter"
        r.setup.slowFeeding = SlowFeeding(setting: "1.0")
        r.steps = [stage("fill", 9, [.init(0, 0.3), .init(9, 0.8)]), stage("run", 12, [.init(0, 1.8)])]
        var b = Brew(); b.recipe = r; b.method = r.method; b.coffee = BrewCoffee(coffee, bag: coffee.bags[0]); b.dose = 15; b.temperature = 90; b.grinder = mill; b.brewer = machine; b.setup = r.setup; b.setup.brewer = Link(id: machine.id, name: machine.name)
        b.started = .now.addingTimeInterval(-7200); b.duration = 30; b.finalWeight = 60.5
        b.devices = [BrewDevice(name: "TIMEMORE_Dot", model: "Timemore Black Mirror DOT", firmware: "v1.0.4"), BrewDevice(name: "BOOKOO_EM 123456", model: "BOOKOO Espresso Monitor")]
        b.events = [BrewEvent(.step, at: 0, step: 0, text: "fill"), BrewEvent(.firstDrip, at: 10), BrewEvent(.step, at: 15, step: 1, text: "run"), BrewEvent(.finished, at: 30)]
        var rec = Recording(), g = 0.0, seed = 7.0
        for i in 0...300 {
            let t = Double(i) / 10; seed = (seed * 16807).truncatingRemainder(dividingBy: 2147483647); let shake = seed / 2147483647 - 0.5
            let bar = t < 5 ? 0 : t < 15 ? 0.15 + (t - 5) * 0.075 : t < 20 ? 1.5 + (t - 15) * 0.13 : max(2.1 - (t - 20) * 0.15, 0)
            let flow = t < 9.5 ? 0 : t < 15 ? 1.2 : t < 19 ? 4.4 : t < 20 ? 6.6 : max(5 - (t - 20) * 0.42, 0.6)
            g += flow / 10; rec.weight.append(.init(t: t + 0.03, grams: ((g + shake * 0.06) * 10).rounded() / 10)); if t > 4.5 { rec.pressure.append(.init(t: t, bar: ((bar + shake * 0.12) * 100).rounded() / 100)) }
        }
        rec.pressure = rec.pressure.map { .init(t: $0.t, bar: max($0.bar, 0)) }; b.finalWeight = rec.weight.last?.grams
        coffee.recordBrew(b.id, grams: 15, bag: coffee.bags[0].id, container: nil)
        var before = b; before.id = UUID(); before.started = b.started.addingTimeInterval(-86_400 * 2); before.recipe = nil; before.setup = b.setup
        await library.save(coffee); await library.save(mill); await library.save(machine); await library.save(r)
        for x in [b, before] { if let c = try? [Change.save(x), .save(rec, for: x.id)] { await library.apply(c) } }
        if Rehearsals.has("-leftover") {
            var copy = b; copy.id = UUID(); copy.simulated = true; copy.started = .now.addingTimeInterval(-600); copy.devices = [BrewDevice(name: "simulated scale", model: "simulated")]
            if let c = try? [Change.save(copy), .save(rec, for: copy.id)] { await library.apply(c) }
        }
    }
}
#endif
