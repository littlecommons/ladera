import Brewing
import Exchange
import Model
import SwiftUI

/// A shared recipe or brew as people see it who open the link. The page before sharing shows the very same thing, made from
/// the small copy, so nothing can go online that isn't here.
struct SharedRecipeView: View {
    let shared: SharedRecipe
    /// Before it goes online each picture can be left out.
    var leaveOut: ((UUID) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let w = shared.went {
                BrewHead(shared: shared, went: w)
                pictures
                BrewBody(shared: shared, went: w)
                if let r = shared.recipe {
                    VStack(alignment: .leading, spacing: 26) {
                        Text(tr("the recipe it followed")).font(.serif(.title2)).accessibilityAddTraits(.isHeader)
                        RecipeHead(recipe: r, showsCoffee: false)
                        RecipeBody(recipe: r, shared: shared, way: .recipe, known: RecipeBody.rows(shared, .brew))
                    }
                    .padding(.top, 8)
                }
            } else if let r = shared.recipe {
                RecipeHead(recipe: r)
                pictures
                RecipeBody(recipe: r, shared: shared, way: .recipe)
            }
        }
    }

    @ViewBuilder private var pictures: some View {
        if !shared.pictures.isEmpty {
            ScrollView(.horizontal) { HStack(alignment: .top, spacing: 12) { ForEach(shared.pictures) { p in
                VStack(alignment: .leading, spacing: 8) {
                    LinkPicture(shot: p)
                    if let leaveOut { Button(tr("leave it out")) { withAnimation(.snappy) { leaveOut(p.id) } }.buttonStyle(ChipButton(rest: Theme.block)).accessibilityLabel(tr("leave out the picture of the \(tr(choice: p.of.rawValue))")) }
                }
            } } }
            .scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

// MARK: - A recipe

struct RecipeHead: View {
    let recipe: Recipe
    var showsCoffee = true
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(recipe.name).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                Text([RecipeWords.line(recipe), recipe.ratio.map { "1:\(Say.number($0))" }].compactMap { $0 }.joined(separator: " · "))
                if showsCoffee, let c = recipe.coffee?.name { Text(tr("for \(c)")).foregroundStyle(.quiet) }
            }
            .padding(18)
            RecipeShape(recipe: recipe).fill(.water).frame(height: 110)
        }
        .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
    }
}

struct RecipeBody: View {
    let recipe: Recipe
    let shared: SharedRecipe
    let way: SharedRecipe.Way
    /// What the page says already.
    var known: [(String, String?)] = []

    var body: some View {
        let r = recipe
        if let t = r.intent { Text(t).font(.serif(.title3)) }
        steps
        if let t = r.instructions { Block(tr("notes")) { Text(t) } }
        if shared.went == nil, let c = shared.thing(.coffee) as? Coffee { CoffeePart(coffee: c) }
        let rows = (RecipeWords.setup(r) + Self.settings(r.setup) + (shared.went == nil || way == .recipe ? Self.things(shared, way, r.setup) : [])).filter { row in row.1?.isEmpty == false && !known.contains { $0 == row } }
        if !rows.isEmpty { Block(shared.went == nil || way == .brew ? tr("made with") : tr("what it asks for")) { FactSheet(rows) } }
        if r.madeOn != nil, !r.machineNotes.isEmpty { Block(tr("on the \(r.madeOn!.name)")) { VStack(alignment: .leading, spacing: 10) { ForEach(r.machineNotes, id: \.self) { Text($0) } }.padding(18).frame(maxWidth: .infinity, alignment: .leading).block() } }
        FactSheet([(tr("kind"), r.brewKind.words), (tr("from", "source"), r.source.kind == .personal ? r.source.credit : RecipeWords.source(r.source)), (tr("link"), r.source.link), (tr("tags"), r.tags.isEmpty ? nil : r.tags.joined(separator: ", "))])
    }

    private var steps: some View {
        Block(tr("steps")) {
            VStack(alignment: .leading, spacing: 8) {
                let plan = recipe.plan(), whole = max(plan.map(\.to).max() ?? 1, 1)
                ForEach(plan, id: \.step.id) { p in StepLine(planned: p, whole: whole, isShort: false).environment(\.brewerDrain, (shared.thing(.brewer, way) as? Brewer)?.drain).environment(\.machineName, recipe.madeOn?.name).padding(14).frame(maxWidth: .infinity, alignment: .leading).block() }
                if plan.isEmpty { Text(tr("no steps are written down")).foregroundStyle(.quiet) }
                if let t = recipe.time { Text(RecipeWords.expect(t)).foregroundStyle(.quiet).padding(.top, 6) }
            }
        }
    }

    static func settings(_ s: Setup) -> [(String, String?)] { [(tr("soak before the pressure"), s.preinfusion.map { "\(Say.number($0)) s" }), (tr("pressure"), s.pressure.map { "\(Say.number($0)) bar" }), (tr("heat"), s.heatLevel)] }
    /// Everything that comes along is here, also what somebody wrote about a thing long ago.
    static func things(_ shared: SharedRecipe, _ way: SharedRecipe.Way, _ s: Setup) -> [(String, String?)] {
        let b = shared.thing(.brewer, way) as? Brewer, g = shared.thing(.grinder, way) as? Grinder, w = shared.thing(.water, way) as? Water
        let brewer: [(String, String?)] = b.map { b in [(tr("model"), b.model == b.name ? nil : b.model), (tr("what it can do"), b.isMachine ? b.abilities.map { ThingWords.line($0) } : nil), (tr("material"), b.material), (tr("size"), b.size), (tr("its filter"), b.filter == s.filter ? nil : b.filter), (tr("its basket"), b.basket), (tr("holds"), b.holds.map { "\(Say.number($0)) g" })] + ThingWords.facts(b) } ?? []
        let grinder: [(String, String?)] = g.map { g in [(tr("grinder model"), g.model == g.name ? nil : g.model), (tr("its burrs"), g.burrs == s.burrs ? nil : g.burrs), (tr("burr shape"), g.burrGeometry), (tr("burr size"), g.burrDiameter.map { "\(Say.number($0)) mm" }), (tr("what the numbers mean"), g.settingReference), (tr("speed it can run at"), g.speedRange.map { "\(Say.number($0.low, 0))–\(Say.number($0.high, 0)) rpm" })] } ?? []
        return brewer + grinder + (w.map { w in [(tr("in the water"), WaterWords.line(w))] } ?? [])
    }
    /// What a shared recipe or brew was made with.
    static func rows(_ shared: SharedRecipe, _ way: SharedRecipe.Way) -> [(String, String?)] {
        guard way == .brew, let w = shared.went, let s = w.setup else { return [] }
        var r = Recipe(name: "", method: w.method, dose: 0); r.setup = s
        return (RecipeWords.setup(r) + settings(s) + things(shared, .brew, s)).filter { $0.1?.isEmpty == false }
    }
}

private struct CoffeePart: View {
    let coffee: Coffee
    /// How old it was.
    var more: [(String, String?)] = []
    var body: some View {
        let known = ([(tr("roaster"), coffee.roaster), (tr("notes on the bag"), coffee.roasterNotes.joined(separator: ", "))] + CoffeeWords.rows(coffee) + more).filter { $0.1?.isEmpty == false }
        Block(tr("the coffee")) { VStack(alignment: .leading, spacing: 8) { if known.isEmpty { Text(coffee.title) } else { FactSheet([(tr("name"), coffee.title)] + known) } } }
    }
}

// MARK: - A brew

/// The name of the coffee, the few numbers that say most, and the lines.
private struct BrewHead: View {
    let shared: SharedRecipe, went: HowItWent
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(shared.title).font(.serif(.largeTitle)).accessibilityAddTraits(.isHeader)
                Text([went.dose.map(Say.grams), (went.method.weighsBeverage ? went.beverage ?? went.finalWeight : went.finalWeight).map { "\(Say.weight($0)) g" }, went.ratio.map { "1:\(Say.number($0))" }, Say.clock(went.duration)].compactMap { $0 }.joined(separator: " · ")).font(.headline.monospacedDigit())
                if let r = shared.recipe { Text(tr("with the recipe “\(r.name)”")).foregroundStyle(.quiet) }
                if !went.changes.isEmpty { Text(tr("changed from the recipe")).font(.footnote).foregroundStyle(.quiet).padding(.top, 4); ChangeChips(changes: went.changes, most: 20) }
            }
            if let c = went.curve, !c.isEmpty { BrewGraph(trace: Trace(went, recipe: shared.recipe), height: 210) }
            else { Text(tr("there's no graph, because no scale or sensor was measuring.")).foregroundStyle(.quiet) }
        }
    }
}

private struct BrewBody: View {
    let shared: SharedRecipe, went: HowItWent
    var body: some View {
        let w = went
        if let t = w.tasting, !t.isEmpty { Block(tr("how it tasted")) { TastingSummary(tasting: t) } }
        if let n = w.notes { Block(tr("notes on this brew")) { Text(n) } }
        Block(tr("numbers")) { FactSheet(numbers) }
        if !w.pours.isEmpty { Block(tr("pours")) { VStack(spacing: 8) { ForEach(Array(w.pours.enumerated()), id: \.offset) { pour($0 + 1, $1) } } } }
        if !w.stages.isEmpty { Block(tr("stages")) { VStack(spacing: 8) { ForEach(Array(w.stages.enumerated()), id: \.offset) { stage($0 + 1, $1) } } } }
        if let c = shared.thing(.coffee, .brew) as? Coffee { CoffeePart(coffee: c, more: [(tr("brewed"), w.daysSinceRoast.map { $0 == 1 ? tr("one day after roasting") : tr("\($0) days after roasting") }), (tr("in the freezer"), w.daysFrozen.flatMap { $0 == 0 ? nil : $0 == 1 ? tr("one day") : tr("\($0) days") }), (tr("beans"), w.fromFrozen ? tr("straight from frozen") : nil)]) }
        let rows = RecipeBody.rows(shared, .brew)
        if !rows.isEmpty { Block(tr("made with")) { FactSheet(rows) } }
    }
    private var numbers: [(String, String?)] {
        let w = went, isShot = w.method.weighsBeverage
        func grams(_ v: Double?) -> String? { v.map { "\(Say.weight($0)) g" } }
        return [(tr("dose"), w.dose.map(Say.grams)), (tr("water"), isShot ? nil : grams(w.finalWeight)), (tr("in the cup"), isShot ? grams(w.beverage ?? w.finalWeight) : grams(w.beverage)), (tr("ice"), grams(w.ice)), (tr("water added after"), grams(w.addedWater)),
                (tr("ratio"), w.ratio.map { "1:\(Say.number($0))" }), (tr("aimed for"), w.targetRatio.map { "1:\(Say.number($0))" }), (tr("temperature"), w.temperature.map { "\(Say.number($0)) °C" }), (tr("time"), Say.clock(w.duration)), (tr("first drip"), w.firstDrip.map { Say.clock($0) }), (tr("drained by"), w.drawdownEnd.map { Say.clock($0) }),
                (tr("strength"), w.tds.map { "\(Say.number($0, 2)) %" }), (tr("extraction"), w.extraction.map { "\(Say.number($0)) %" }), (tr("kind"), RecipeWords.kind(w.method, w.methodName))]
    }
    private func pour(_ n: Int, _ p: HowItWent.Pour) -> some View {
        line(tr("\(n). \(Say.clock(p.from)) to \(Say.clock(p.to))"), tr("to \(Say.weight(p.total)) g"), [
            [p.added.map { "\(Say.weight($0)) g" }, p.flow.map { "\(Say.flow($0)) g/s" }].compactMap { $0 }.joined(separator: tr(" at ")),
            p.planned.flatMap { q in q.total.map { tr("the recipe asked for \(Say.number($0)) g") + (q.start.map { tr(" from \(Say.clock($0))") } ?? "") + (q.flow.map { tr(" at \(Say.flow($0)) g/s") } ?? "") } },
        ])
    }
    private func stage(_ n: Int, _ s: HowItWent.Stage) -> some View {
        line("\(n). \(s.name ?? tr("stage"))", "\(Say.number(s.to - s.from, 0)) s", [
            [tr("\(Say.clock(s.from)) to \(Say.clock(s.to))"), s.pressure.map { tr("\(Say.flow($0)) bar on average") }].compactMap { $0 }.joined(separator: ", "),
            s.gained.flatMap { $0 < 0.5 ? nil : tr("\(Say.weight($0)) g into the cup") + (s.flow.map { tr(" at \(Say.flow($0)) g/s") } ?? "") + (s.total.map { tr(", \(Say.weight($0)) g in all") } ?? "") },
            s.planned.flatMap { p in let all = [p.duration.map { "\(Say.number($0, 0)) s" }, p.total.map { "\(Say.number($0)) g" }].compactMap { $0 }; return all.isEmpty ? nil : tr("the recipe asked for \(all.joined(separator: tr(" or ")))") },
        ])
    }
    private func line(_ name: String, _ value: String, _ more: [String?]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) { Text(name).font(.headline.monospacedDigit()); Spacer(); Text(value).font(.serif(.title3)) }
            ForEach(more.compactMap { $0 }.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.quiet) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).block().accessibilityElement(children: .combine)
    }
}

extension Trace {
    /// The lines of a brew somebody shared. Where there is a gap, nobody knows why.
    nonisolated init(_ w: HowItWent, recipe: Recipe?) {
        beverage = w.method.weighsBeverage; end = max(w.duration, 1); isShared = true
        func dots(_ all: [HowItWent.Point], least: Double = -.infinity) -> [Dot] {
            var piece = 0, out: [Dot] = []
            for (i, p) in all.enumerated() { if let v = p.value { out.append(Dot(id: i, t: p.t, v: max(v, least), piece: piece)) } else { piece += 1 } }
            return out
        }
        weight = dots(w.curve?.weight ?? []); flow = dots(w.curve?.flow ?? [], least: 0); pressure = dots(w.curve?.pressure ?? [])
        for (a, b) in zip(weight, weight.dropFirst()) where b.piece != a.piece { gaps.append(Exclusion(from: a.t, to: b.t, reason: .handsOn)) }
        guard let r = recipe else { return }
        guard beverage else { plannedWeight = Plan.weight(r).enumerated().map { Dot(id: $0, t: $1.0, v: $1.1, piece: 0) }; plannedFlow = Plan.flow(r).enumerated().map { Dot(id: $0, t: $1.0, v: $1.1, piece: 0) }; return }
        // The target as the stages really went, when they can be told apart.
        var b = Brew(), next = 0; b.method = w.method; b.recipe = r; b.duration = w.duration
        for (i, s) in w.stages.enumerated() {
            guard let j = w.stages.count == r.steps.count ? i : r.steps.indices.dropFirst(next).first(where: { s.name != nil && r.steps[$0].name == s.name }) else { continue }
            b.events.append(BrewEvent(.step, at: s.from, step: j)); next = j + 1
        }
        let line = (w.curve?.weight ?? []).map { CurvePoint(t: $0.t, grams: $0.value, flow: nil) }, stops = stride(from: 0, through: end, by: max(end / 160, 0.1))
        plannedPressure = stops.enumerated().compactMap { i, t in Analysis.pressureTarget(at: t, brew: b, grams: Analysis.grams(at: t, in: line)).map { Dot(id: i, t: t, v: $0, piece: 0) } }
        if r.steps.contains(where: { $0.flowCurve != nil || $0.flow != nil }), !b.events.isEmpty { plannedFlow = stops.enumerated().map { i, t in Dot(id: i, t: t, v: Analysis.flowTarget(at: t, brew: b, grams: Analysis.grams(at: t, in: line)) ?? 0, piece: 0) } }
    }
}

enum WaterWords {
    static func line(_ w: Water) -> String {
        let parts: [(String, Double?)] = [(tr("hardness"), w.hardness), (tr("alkalinity"), w.alkalinity), (tr("calcium"), w.calcium), (tr("magnesium"), w.magnesium), (tr("bicarbonate"), w.bicarbonate), (tr("sodium"), w.sodium), (tr("potassium"), w.potassium), (tr("chloride"), w.chloride), (tr("sulfate"), w.sulfate), (tr("dissolved solids"), w.dissolvedSolids)]
        return (parts.compactMap { n, v in v.map { "\(n) \(Say.number($0))" } } + [w.basis].compactMap { $0 }).joined(separator: ", ")
    }
}

/// A picture of a shared recipe, whole.
private struct LinkPicture: View {
    let shot: SharedRecipe.Shot
    @State private var shown: (image: UIImage, light: Double?)?
    @ScaledMetric private var high = 190.0
    var body: some View {
        let h = min(high, 260), ratio = shown.map { min(max($0.image.size.width / max($0.image.size.height, 1), 0.5), 2) } ?? 1
        ZStack {
            Theme.block
            if let shown { if let l = shown.light { CutOutTile(light: l) }; Image(uiImage: shown.image).resizable().scaledToFit() }
        }
        .frame(width: h * ratio, height: h).clipShape(.rect(cornerRadius: 18)).accessibilityLabel(tr("a picture of the \(tr(choice: shot.of.rawValue))"))
        .task(id: shot.data?.count) {
            guard let d = shot.data else { return }
            shown = await Task.detached { UIImage(data: d).map { i in (i, i.cgImage.flatMap { Pictures.isCutOut($0) ? Pictures.light($0) : nil }) } }.value
        }
    }
}
