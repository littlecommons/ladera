import Exchange
import Model
import SwiftUI

/// A shared recipe as people see it who open the link. The page before sharing shows the very same thing, made from the small
/// copy, so nothing can go online that isn't here.
struct SharedRecipeView: View {
    let shared: SharedRecipe
    /// Before it goes online each picture can be left out.
    var leaveOut: ((UUID) -> Void)?

    var body: some View {
        let r = shared.recipe
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.name).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                    Text([RecipeWords.line(r), r.ratio.map { "1:\(Say.number($0))" }].compactMap { $0 }.joined(separator: " · "))
                    if let c = r.coffee?.name { Text("for \(c)").foregroundStyle(.quiet) }
                }
                .padding(18)
                RecipeShape(recipe: r).fill(.water).frame(height: 110)
            }
            .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
            if !shared.pictures.isEmpty {
                ScrollView(.horizontal) { HStack(alignment: .top, spacing: 12) { ForEach(shared.pictures) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        LinkPicture(shot: p)
                        if let leaveOut { Button("leave it out") { withAnimation(.snappy) { leaveOut(p.id) } }.buttonStyle(ChipButton(rest: Theme.block)).accessibilityLabel("leave out the picture of the \(p.of.rawValue)") }
                    }
                } } }
                .scrollIndicators(.hidden).scrollClipDisabled()
            }
            if let t = r.intent { Text(t).font(.serif(.title3)) }
            steps(r)
            if let t = r.instructions { Block("notes") { Text(t) } }
            if let c = shared.thing(.coffee) as? Coffee { part("the coffee", c, [("roaster", c.roaster), ("notes on the bag", c.roasterNotes.joined(separator: ", "))] + CoffeeWords.rows(c)) }
            things(r)
        }
    }

    private func steps(_ r: Recipe) -> some View {
        Block("steps") {
            VStack(alignment: .leading, spacing: 8) {
                let plan = r.plan(), whole = max(plan.map(\.to).max() ?? 1, 1)
                ForEach(plan, id: \.step.id) { p in StepLine(planned: p, whole: whole, isShort: false).environment(\.brewerDrain, (shared.thing(.brewer) as? Brewer)?.drain).environment(\.machineName, r.madeOn?.name).padding(14).frame(maxWidth: .infinity, alignment: .leading).block() }
                if plan.isEmpty { Text("no steps are written down").foregroundStyle(.quiet) }
                if let t = r.time { Text("expect \(Say.clock(t.low)) to \(Say.clock(t.high))").foregroundStyle(.quiet).padding(.top, 6) }
            }
        }
    }
    private func part(_ title: String, _ item: any Item, _ rows: [(String, String?)]) -> some View {
        let known = rows.filter { $0.1?.isEmpty == false }
        return Block(title) { VStack(alignment: .leading, spacing: 8) { if known.isEmpty { Text(item.title) } else { FactSheet([("name", item.title)] + known) } } }
    }
    @ViewBuilder private func things(_ r: Recipe) -> some View {
        let s = r.setup, b = shared.thing(.brewer) as? Brewer, g = shared.thing(.grinder) as? Grinder, w = shared.thing(.water) as? Water
        // Everything that comes along is here, also what somebody wrote about a thing long ago.
        let brewer: [(String, String?)] = b.map { b in [("model", b.model == b.name ? nil : b.model), ("what it can do", b.isMachine ? b.abilities.map { ThingWords.line($0) } : nil), ("material", b.material), ("size", b.size), ("its filter", b.filter == s.filter ? nil : b.filter), ("its basket", b.basket), ("holds", b.holds.map { "\(Say.number($0)) g" })] + ThingWords.facts(b) } ?? []
        let grinder: [(String, String?)] = g.map { g in [("grinder model", g.model == g.name ? nil : g.model), ("its burrs", g.burrs == s.burrs ? nil : g.burrs), ("burr shape", g.burrGeometry), ("burr size", g.burrDiameter.map { "\(Say.number($0)) mm" }), ("what the numbers mean", g.settingReference), ("speed it can run at", g.speedRange.map { "\(Say.number($0.low, 0))–\(Say.number($0.high, 0)) rpm" })] } ?? []
        let water: [(String, String?)] = w.map { w in [("in the water", WaterWords.line(w))] } ?? []
        let set: [(String, String?)] = [("soak before the pressure", s.preinfusion.map { "\(Say.number($0)) s" }), ("pressure", s.pressure.map { "\(Say.number($0)) bar" }), ("heat", s.heatLevel)]
        let rows = (RecipeWords.setup(r) + set + brewer + grinder + water).filter { $0.1?.isEmpty == false }
        if !rows.isEmpty { Block("made with") { FactSheet(rows) } }
        if r.madeOn != nil, !r.machineNotes.isEmpty { Block("on the \(r.madeOn!.name)") { VStack(alignment: .leading, spacing: 10) { ForEach(r.machineNotes, id: \.self) { Text($0) } }.padding(18).frame(maxWidth: .infinity, alignment: .leading).block() } }
        let more = [("kind", r.brewKind.words), ("from", r.source.kind == .personal ? r.source.credit : RecipeWords.source(r.source)), ("link", r.source.link), ("tags", r.tags.isEmpty ? nil : r.tags.joined(separator: ", "))].filter { $0.1 != nil }
        FactSheet(more)
    }
}

enum WaterWords {
    static func line(_ w: Water) -> String {
        let parts: [(String, Double?)] = [("hardness", w.hardness), ("alkalinity", w.alkalinity), ("calcium", w.calcium), ("magnesium", w.magnesium), ("bicarbonate", w.bicarbonate), ("sodium", w.sodium), ("potassium", w.potassium), ("chloride", w.chloride), ("sulfate", w.sulfate), ("dissolved solids", w.dissolvedSolids)]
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
        .frame(width: h * ratio, height: h).clipShape(.rect(cornerRadius: 18)).accessibilityLabel("a picture of the \(shot.of.rawValue)")
        .task(id: shot.data?.count) {
            guard let d = shot.data else { return }
            shown = await Task.detached { UIImage(data: d).map { i in (i, i.cgImage.flatMap { Pictures.isCutOut($0) ? Pictures.light($0) : nil }) } }.value
        }
    }
}
