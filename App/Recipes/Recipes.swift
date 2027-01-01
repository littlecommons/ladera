import Brewing
import Exchange
import Model
import SwiftUI

enum RecipeWords {
    static func line(_ r: Recipe) -> String {
        ["\(Say.grams(r.dose))", (r.method.weighsBeverage ? r.yield : r.water).map { "\(Say.number($0)) g" + (r.ice.map { tr(" on \(Say.number($0)) g of ice") } ?? "") + (r.addedWater.map { tr(" and \(Say.number($0)) g after") } ?? "") }, r.temperature.map { "\(Say.number($0)) °C" }].compactMap { $0 }.joined(separator: " · ")
    }
    static func expect(_ t: Span) -> String { Say.clock(t.low) == Say.clock(t.high) ? tr("expect \(Say.clock(t.low))") : tr("expect \(Say.clock(t.low)) to \(Say.clock(t.high))") }
    static func kind(_ m: BrewMethod, _ name: String?) -> String { var r = Recipe(name: "", method: m, dose: 0); r.methodName = name; return r.brewKind.words }
    static func source(_ s: Source) -> String {
        let kind = switch s.kind { case .roaster: tr("from the roaster"); case .community: tr("from others"); case .personal: tr("yours", "recipes"); case .ai: tr("written by an assistant"); case .adaptation: tr("adapted") }
        return s.credit.map { "\(kind). \($0)" } ?? kind
    }
    /// Everything it is made with, each with its name.
    static func setup(_ r: Recipe) -> [(String, String?)] {
        let s = r.setup
        return [(tr("brewer"), s.brewer?.name), (tr("filter"), s.filter), (tr("grinder"), s.grinder?.name), (tr("burrs"), s.burrs), (tr("grind"), s.grind?.shownSetting), (tr("speed"), s.speed.map { "\(Say.number($0, 0)) rpm" }),
                (tr("slow feeding"), s.slowFeeding.map { f in [f.feeder, f.setting?.shownSetting, f.rate.map { "\(Say.number($0, 2)) g/s, \(f.rateIsMeasured ? tr("measured") : tr("estimated"))" }].compactMap { $0 }.joined(separator: ", ") }), (tr("water"), s.water?.name)] + s.accessoryRows.map { ($0.name, $0.value) }
    }
    static func step(_ s: Step, on drain: Brewer.Drain? = nil) -> String {
        switch s.kind {
        case .pour: s.target.map { tr("pour to \(Say.number($0)) g") } ?? tr("pour")
        case .wait: tr("wait")
        case .handsOn: s.action == nil ? tr("swirl") : s.handsWords(on: drain)
        case .drawdown: tr("let it drain")
        case .stage: s.name ?? tr("stage")
        }
    }
    static func details(_ p: PlannedStep, on machine: String? = nil) -> String {
        let s = p.step
        return Say.kept([s.kind == .pour || s.kind == .wait ? s.name : nil, s.temperature.map { tr("water at \(Say.number($0)) °C") }, s.kind == .pour && p.from > 0 && p.to > p.from ? tr("\(Say.number(p.to - p.from)) g more") : nil, s.flow.map { f in "\(Say.flow(f.target)) g/s" + (f.range.map { " (\(Say.flow($0.low))–\(Say.flow($0.high)))" } ?? "") },
                s.pressure.map { c in c.points.map { Say.number($0.value) }.joined(separator: tr(" to ")) + " bar" + (c.along == .yield ? tr(", by weight") : "") }, s.flowCurve.map { c in c.points.map { Say.flow($0.value) }.joined(separator: tr(" to ")) + tr(" g/s in the cup") },
                s.kind == .stage || !s.until.isEmpty ? p.ending : s.kind != .pour ? s.duration.map { "\(Say.number($0)) s" } : nil, s.style, s.height.map { tr("\(Say.number($0.low))–\(Say.number($0.high)) cm high") }, s.lever, s.note, s.machineNote.map { (machine.map { tr("on the \($0): ") } ?? "") + $0 }].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A recipe as its own landscape with its name on it.
struct RecipeTile: View {
    let recipe: Recipe
    var isSelected = false
    @ScaledMetric private var high = 74.0
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(recipe.name).font(.serif(.title3)).multilineTextAlignment(.leading)
                    if recipe.favorite { Image(systemName: "star.fill").font(.footnote).accessibilityLabel(tr("favorite")) }
                    if recipe.validated { Image(systemName: "checkmark.seal.fill").font(.footnote).accessibilityLabel(tr("approved")) }
                }
                Text(RecipeWords.line(recipe) + (recipe.version > 1 ? tr(" · version \(recipe.version)") : "")).font(.subheadline)
                if let c = recipe.coffee?.name { Text(tr("for \(c)")).font(.subheadline).foregroundStyle(.quiet) }
            }
            .padding(16)
            Spacer(minLength: 0)
            RecipeShape(recipe: recipe).fill(.water).frame(height: high)
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
        .background(.field, in: .rect(cornerRadius: 22)).clipShape(.rect(cornerRadius: 22))
        .overlay { if isSelected { RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.ink, lineWidth: 3) } }
        .opacity(recipe.isArchived ? 0.55 : 1)
        .contentShape(.rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

struct RecipeGrid<Tile: View>: View {
    let recipes: [Recipe]
    @ViewBuilder let tile: (Recipe) -> Tile
    var body: some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], spacing: 16) { ForEach(recipes) { tile($0) } } }
}

struct RecipesScreen: View {
    @Environment(Library.self) private var library
    @Environment(Preferences.self) private var preferences
    @State private var search = ""
    @State private var showsArchived = false
    @State private var isAdding = false
    @State private var showsClassics = false
    @State private var showsOld = false

    /// Older versions step back: only the newest of each family is in the list.
    private var shown: [Recipe] {
        let all = library.parcel.recipes.filter { showsArchived || !$0.isArchived }
        let parents = Set(all.compactMap { $0.parent?.id })
        return all.filter { showsOld || !parents.contains($0.id) || !search.isEmpty }.filter { search.isEmpty || [$0.name, $0.coffee?.name ?? "", $0.tags.joined(separator: " "), $0.brewKind.words].joined(separator: " ").localizedStandardContains(search) }
            .sorted { ($0.favorite ? 0 : 1, $0.name.lowercased()) < ($1.favorite ? 0 : 1, $1.name.lowercased()) }
    }
    private var olds: Int { let all = library.parcel.recipes.filter { !$0.isArchived }; let p = Set(all.compactMap { $0.parent?.id }); return all.filter { p.contains($0.id) }.count }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                RecipeGrid(recipes: shown) { r in NavigationLink(value: Place.recipe(r.id)) { RecipeTile(recipe: r) }.buttonStyle(.plain).itemMenu(r) }
                if shown.isEmpty { EmptyState(title: search.isEmpty ? tr("no recipes yet") : tr("nothing found"), text: search.isEmpty ? tr("write one, or ask an assistant for one and import it from settings.") : tr("try another word.")) }
                if search.isEmpty { Button(tr("look through classic recipes"), systemImage: "books.vertical") { showsClassics = true }.buttonStyle(ChipButton()).padding(.top, 8) }
                if olds > 0, search.isEmpty { Button(showsOld ? tr("hide older versions") : tr("show \(olds) older \(olds == 1 ? tr("version") : tr("versions"))")) { withAnimation { showsOld.toggle() } }.buttonStyle(ChipButton()).padding(.top, 8) }
                ArchivedToggle(count: library.parcel.recipes.filter(\.isArchived).count, isShown: $showsArchived)
            }
            .column(1100).padding(.vertical, 8)
        }
        .page().navigationTitle(tr("recipes")).searchable(text: $search, prompt: tr("name, coffee or kind"))
        .toolbar { ToolbarItem(placement: .primaryAction) { Menu(tr("add"), systemImage: "plus") { Button(tr("write a recipe"), systemImage: "square.and.pencil") { isAdding = true }; Button(tr("classic recipes"), systemImage: "books.vertical") { showsClassics = true }; ImportButtons(); AssistantButton(task: .recipe) } } }
        .sheet(isPresented: $showsClassics) { ClassicsScreen() }
        .sheet(isPresented: $isAdding) { RecipeEditor(recipe: .starter(preferences.kinds.first ?? BrewKind(.pourOver)), isNew: true) }
    }
    enum Place: Hashable { case recipe(UUID), variation(UUID) }
}

struct RecipePicker: View {
    let selected: UUID?
    var variation: UUID?
    let choose: (Recipe?, Variation?) -> Void
    @Environment(Library.self) private var library
    @State private var search = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button(tr("no recipe, just measure")) { choose(nil, nil) }.buttonStyle(BigButton(isQuiet: true))
                RecipeGrid(recipes: library.parcel.newestRecipes.filter { (search.isEmpty || "\($0.name) \($0.coffee?.name ?? "")".localizedStandardContains(search)) }) { r in
                    VStack(alignment: .leading, spacing: 8) {
                        Button { choose(r, nil) } label: { RecipeTile(recipe: r, isSelected: r.id == selected && variation == nil) }.buttonStyle(.plain)
                        let mine = library.parcel.variations(of: r.id).filter { !$0.isArchived }
                        if !mine.isEmpty { FlowRow { ForEach(mine) { v in Button(v.title) { choose(r, v) }.buttonStyle(ChipButton(isOn: v.id == variation)).accessibilityLabel(tr("\(v.title), a variation of \(r.name)")) } } }
                    }
                }
            }
            .column(1100).padding(.vertical, 12)
        }
        .page().navigationTitle(tr("choose a recipe")).navigationBarTitleDisplayMode(.inline).searchable(text: $search)
    }
}

struct RecipePage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(Navigator.self) private var navigator
    @State private var editing: Recipe?
    @State private var isNew = false
    @State private var varying: Variation?
    @State private var isFitting = false

    var body: some View {
        if let r = library.recipe(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header(r)
                    Button(tr("brew this")) { navigator.brew(BrewPlan(recipe: r, in: library)) }.buttonStyle(BigButton())
                    MadeForBlock(recipe: r) { isFitting = true }
                    lastTime(r)
                    VariationsBlock(recipe: r) { varying = library.newVariation(of: r) }
                    if let intent = r.intent { Text(intent).font(.serif(.title3)) }
                    steps(r)
                    facts(r)
                    if let t = r.instructions { Block(tr("notes")) { Text(t) } }
                    versions(r)
                    if Links.isOn, let from = r.sharedFrom, RecipeLink.isID(from.id) { SharedFromBlock(recipe: r, from: from) }
                    brews(r)
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(r.name).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
            .itemMenu(r, isRow: false) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(r.favorite ? tr("not a favorite") : tr("favorite"), systemImage: r.favorite ? "star.fill" : "star") { var x = r; x.favorite.toggle(); Task { await library.save(x) } } }
                ToolbarItem(placement: .topBarTrailing) { Menu(tr("change"), systemImage: "square.and.pencil") {
                    Button(tr("make a variation"), systemImage: "arrow.triangle.branch") { varying = library.newVariation(of: r) }
                    if r.method.weighsBeverage, r.madeOn != nil { Button(tr("fit it to another machine"), systemImage: "arrow.left.arrow.right") { isFitting = true } }
                    Button(tr("make a new version"), systemImage: "plus.square.on.square") { isNew = true; editing = r.nextVersion() }
                    Button(tr("correct this one"), systemImage: "pencil") { isNew = false; editing = r }
                    Button(tr("copy as another recipe"), systemImage: "doc.on.doc") { var c = r.nextVersion(); c.version = 1; c.parent = nil; c.name += tr(", copy"); isNew = true; editing = c }
                } }
            }
            .sheet(item: $editing) { RecipeEditor(recipe: $0, isNew: isNew) }
            .sheet(item: $varying) { VariationEditor(variation: $0, base: r, isNew: true) }
            .sheet(isPresented: $isFitting) { FitScreen(base: r, whole: r) { navigator.open(RecipesScreen.Place.variation($0.id)) } }
        } else { EmptyState(title: tr("this recipe is gone"), text: tr("brews made with it keep their own copy.")).column().page() }
    }

    /// The starting recipe was approved by whoever made it, until the person has brewed it here.
    private func isOurs(_ r: Recipe) -> Bool { Seeds.recipes.contains { $0.id == r.id } && !library.parcel.brews.contains { $0.recipe?.id == r.id && !$0.simulated } }

    private func header(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(r.name).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                Text([RecipeWords.line(r), r.ratio.map { "1:\(Say.number($0))" }].compactMap { $0 }.joined(separator: " · "))
                if r.besides > 0, let through = r.pouredRatio { Text(tr("1:\(Say.number(through)) of it runs through the coffee")).font(.subheadline) }
                if r.validated { Label(isOurs(r) ? tr("brewed and approved before it came with ladera") : tr("you brewed it and approved it"), systemImage: "checkmark.seal.fill").font(.subheadline) }
                if r.isArchived { Label(tr("archived"), systemImage: "archivebox").font(.subheadline) }
            }
            .padding(18)
            RecipeShape(recipe: r).fill(.water).frame(height: 120)
        }
        .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
    }

    private func steps(_ r: Recipe) -> some View {
        Block(tr("steps")) {
            VStack(alignment: .leading, spacing: 8) {
                let plan = r.plan(), whole = max(plan.map(\.to).max() ?? 1, 1)
                ForEach(plan, id: \.step.id) { p in StepLine(planned: p, whole: whole, isShort: false).environment(\.brewerDrain, library.drain(for: r.setup.brewer)).environment(\.machineName, r.madeOn?.name).padding(14).frame(maxWidth: .infinity, alignment: .leading).block() }
                if let t = r.time { Text(RecipeWords.expect(t)).foregroundStyle(.quiet).padding(.top, 6) }
                ForEach(r.problems(), id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).padding(.top, 6) }
            }
        }
    }

    private func facts(_ r: Recipe) -> some View {
        Block(tr("with")) {
            VStack(spacing: 0) {
                let rows: [(String, String?)] = [(tr("coffee"), r.coffee?.name)] + RecipeWords.setup(r) + [(tr("kind"), r.brewKind.words), (tr("from", "source"), RecipeWords.source(r.source)), (tr("link"), r.source.link), (tr("approval"), r.validationNote), (tr("tags"), r.tags.isEmpty ? nil : r.tags.joined(separator: ", "))]
                FactSheet(rows)
            }
        }
    }

    @ViewBuilder private func versions(_ r: Recipe) -> some View {
        let newer = library.parcel.recipes.filter { $0.parent?.id == r.id }
        if r.parent != nil || !newer.isEmpty {
            Block(tr("versions")) {
                VStack(alignment: .leading, spacing: 12) {
                    if let c = r.changes { Text(c) }
                    if let p = r.parent {
                        if let old = library.recipe(p.id) { NavigationLink(value: RecipesScreen.Place.recipe(old.id)) { Text(tr("from \(p.name)")).underline() }; Differences(rows: Comparison.changes(from: old, to: r), names: [tr("before"), tr("now")]) }
                        else { Text(tr("from \(p.name)")).foregroundStyle(.quiet) }
                    }
                    ForEach(newer) { n in NavigationLink(value: RecipesScreen.Place.recipe(n.id)) { Text(tr("newer: version \(n.version)\(n.changes.map { ", \($0)" } ?? "")")).underline() } }
                }
            }
        }
    }

    /// What the last brew of it really used, when that wasn't what the recipe says.
    @ViewBuilder private func lastTime(_ r: Recipe) -> some View {
        if let b = library.lastBrew(recipe: r.id) {
            let used = (b.recipe ?? r).nextVersion(using: b), rows = Comparison.changes(from: r, to: used)
            if !rows.isEmpty, b.variation == nil {
                Block(tr("last time was different")) {
                    VStack(alignment: .leading, spacing: 12) {
                        Differences(rows: rows, names: [tr("recipe"), tr("last brew")])
                        FlowRow { Button(tr("brew it like last time")) { navigator.brew(BrewPlan(again: b, in: library)) }; if let v = library.variation(from: b), !v.isPlain { Button(tr("keep it as a variation")) { varying = v } }; Button(tr("make that a new version")) { isNew = true; editing = library.next(from: b) } }.buttonStyle(ChipButton())
                    }
                }
            }
        }
    }

    @ViewBuilder private func brews(_ r: Recipe) -> some View {
        let made = library.parcel.brews.filter { $0.recipe?.id == r.id }
        if !made.isEmpty { Block(tr("brewed with it")) { VStack(spacing: 0) { ForEach(showsAllBrews ? made : Array(made.prefix(6))) { b in NavigationLink(value: BrewsScreen.Place.brew(b.id)) { BrewRow(brew: b) }.buttonStyle(.plain) }; if made.count > 6 { Button(showsAllBrews ? tr("show fewer") : tr("show all \(made.count)")) { withAnimation { showsAllBrews.toggle() } }.buttonStyle(ChipButton()).padding(.top, 12) } } } }
    }
    @State private var showsAllBrews = false
}

extension Library {
    /// The recipe a brew was made with, as its next version, with what the brew really used and the changes written down.
    func next(from b: Brew) -> Recipe? {
        guard let r = b.recipe else { return nil }
        var new = r.nextVersion(using: b)
        // Another version may have been written since.
        let family = parcel.recipes.filter { $0.id == r.id || $0.parent?.id == r.id }
        new.version = max((family.map(\.version).max() ?? 0) + 1, new.version)
        let rows = Comparison.changes(from: recipe(r.id) ?? r, to: new).filter { $0.name != tr("ratio") }
        if !rows.isEmpty { new.changes = rows.map { tr("\($0.name) \($0.values[0] ?? tr("not set")) to \($0.values[1] ?? tr("not set"))") }.joined(separator: ", ") }
        return new
    }
}

/// Two or more things next to each other, with what differs marked by weight as well as colour.
struct Differences: View {
    let rows: [Comparison.Row]
    let names: [String]
    /// Already on a block, such as an item of an import.
    var isBare = false
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        if rows.isEmpty { Text(tr("nothing measurable is different")).foregroundStyle(.quiet) }
        else if isBare { table } else { table.padding(18).block() }
    }
    private var table: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !type.isAccessibilitySize { line { i in Text(names[i]).font(.footnote.weight(.semibold)) }.accessibilityHidden(true) }
            ForEach(rows) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.footnote).foregroundStyle(.quiet)
                    line { i in
                        let v = r.values.indices.contains(i) ? r.values[i] : nil
                        Text((type.isAccessibilitySize ? "\(names[i]): " : "") + (v ?? "–")).font((v?.count ?? 0) > 24 ? .subheadline : .serif(.headline)).foregroundStyle(v == nil ? Theme.quiet : Theme.ink)
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(r.name).accessibilityValue(names.indices.map { "\(names[$0]): \((r.values.indices.contains($0) ? r.values[$0] : nil) ?? tr("not known"))" }.joined(separator: ", "))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func line<V: View>(@ViewBuilder _ value: @escaping (Int) -> V) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout { ForEach(names.indices, id: \.self) { value($0).frame(maxWidth: .infinity, alignment: .leading) } }
    }
}
