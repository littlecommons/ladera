import Brewing
import Exchange
import Model
import Storage
import SwiftUI

extension Library {
    /// A variation to begin with. When its coffee is in a calendar, it knows the day.
    func newVariation(of r: Recipe, for c: Coffee? = nil) -> Variation {
        var v = Variation(of: r)
        if let c { v.coffee = Link(id: c.id, name: c.name); place(&v) }
        return v
    }
    /// What a brew changed about its recipe, kept under that recipe.
    func variation(from b: Brew) -> Variation? {
        guard let used = b.recipe, let base = recipe(used.id) else { return nil }
        var v = Variation(of: base), new = used.nextVersion(using: b)
        new.id = base.id; new.steps = used.steps; new.coffee = base.coffee; new.time = used.time
        v.take(new, over: base)
        if let c = coffee(b.coffee?.id) { v.coffee = Link(id: c.id, name: c.name); place(&v) }
        return v
    }
    private func place(_ v: inout Variation) {
        guard let l = parcel.collections.first(where: { l in !l.isArchived && l.numbered && l.entries.contains { $0.coffee?.id == v.coffee?.id } }), let n = l.entries.first(where: { $0.coffee?.id == v.coffee?.id })?.number else { return }
        v.collection = Link(id: l.id, name: l.name); v.number = n
    }
}

/// What is different, a few words for each thing.
struct ChangeChips: View {
    let changes: [FieldChange]
    var most = 6
    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(changes.prefix(most)) { c in Text(c.short).font(.footnote.weight(.medium)).lineLimit(2).padding(.horizontal, 10).padding(.vertical, 5).background(Theme.soft, in: .rect(cornerRadius: 9)) }
            if changes.count > most { Text(tr("\(changes.count - most) more")).font(.footnote).foregroundStyle(.quiet).padding(.vertical, 5) }
            if changes.isEmpty { Text(tr("exactly the recipe")).font(.footnote).foregroundStyle(.quiet) }
        }
    }
}

struct VariationRow: View {
    let variation: Variation, base: Recipe
    /// On a coffee's page the recipe says more than the coffee.
    var isForCoffee = false
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if let n = variation.number { Text("\(n)").font(.number(28)).foregroundStyle(.water).frame(minWidth: 34, alignment: .leading).accessibilityLabel(tr("day \(n)")) }
            VStack(alignment: .leading, spacing: 6) {
                if isForCoffee { Text(tr("a variation of \(base.name)")).font(.serif(.headline)) }
                else { Text(variation.name.isEmpty ? variation.coffee?.name ?? (variation.number == nil ? tr("variation") : tr("no coffee yet")) : variation.name).font(.serif(.headline)); if !variation.name.isEmpty, let c = variation.coffee { Text(tr("for \(c.name)")).font(.subheadline).foregroundStyle(.quiet) } }
                ChangeChips(changes: base.changes(to: base.with(variation)), most: 4)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).padding(.top, 5).accessibilityHidden(true)
        }
        .padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).block().contentShape(.rect(cornerRadius: 22)).opacity(variation.isArchived ? 0.55 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// The small changes kept under a recipe.
struct VariationsBlock: View {
    let recipe: Recipe
    let add: () -> Void
    @Environment(Library.self) private var library
    @State private var showsAll = false
    var body: some View {
        let all = library.parcel.variations(of: recipe.id).filter { !$0.isArchived }
        if !all.isEmpty {
            Block(all.count == 1 ? tr("1 variation") : tr("\(all.count) variations")) {
                VStack(spacing: 8) {
                    ForEach(showsAll ? all : Array(all.prefix(4))) { v in NavigationLink(value: RecipesScreen.Place.variation(v.id)) { VariationRow(variation: v, base: recipe) }.buttonStyle(.plain).itemMenu(v) }
                    if all.count > 4 { Button(showsAll ? tr("show fewer") : tr("show all \(all.count)")) { withAnimation { showsAll.toggle() } }.buttonStyle(ChipButton()).padding(.top, 4) }
                }
            } trailing: { Button(tr("add a variation"), systemImage: "plus", action: add).labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44) }
        }
    }
}

struct VariationPage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(Navigator.self) private var navigator
    @State private var editing = false
    @State private var steps: Recipe?

    var body: some View {
        if let v = library.variation(id), let base = library.recipe(v.base.id) {
            let whole = base.with(v), changes = base.changes(to: whole)
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(v.title).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                            NavigationLink(value: RecipesScreen.Place.recipe(base.id)) { Say.underlined(base.name, in: tr("a variation of \(base.name)")).frame(minHeight: 30) }.buttonStyle(.plain)
                            if let c = v.coffee, c.name != v.title { Text(tr("for \(c.name)")) }
                            if let l = v.collection { Text([l.name, v.number.map { tr("day \($0)") }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.quiet) }
                            Text(RecipeWords.line(whole)).font(.subheadline)
                        }
                        .padding(18)
                        RecipeShape(recipe: whole).fill(.water).frame(height: 96)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
                    Button(tr("brew this")) { navigator.brew(plan(v, base)) }.buttonStyle(BigButton())
                    Block(tr("what's different")) {
                        VStack(alignment: .leading, spacing: 10) {
                            if changes.isEmpty { Text(tr("nothing yet. it is brewed exactly like the recipe.")).foregroundStyle(.quiet) }
                            else { VStack(spacing: 0) { ForEach(changes) { row($0, v, base) } }.padding(.horizontal, 18).padding(.vertical, 6).block() }
                            FlowRow { Button(tr("change something"), systemImage: "pencil") { editing = true }; Button(tr("change its steps"), systemImage: "list.bullet") { steps = whole } }.buttonStyle(ChipButton())
                            Text(tr("the rest comes from \(base.name). when that changes, this changes with it.")).font(.footnote).foregroundStyle(.quiet)
                        }
                    }
                    if let n = v.notes { Block(tr("notes")) { Text(n) } }
                    let made = library.parcel.brews.filter { $0.variation?.id == v.id }
                    if !made.isEmpty { Block(tr("brewed with it")) { VStack(spacing: 0) { ForEach(made.prefix(6)) { b in NavigationLink(value: BrewsScreen.Place.brew(b.id)) { BrewRow(brew: b) }.buttonStyle(.plain) } } } }
                    FlowRow { Button(tr("make it a recipe of its own"), systemImage: "arrow.up.right.square") { free(v, base) } }.buttonStyle(ChipButton())
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(v.title).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
            .itemMenu(v, isRow: false) { dismiss() }
            .sheet(isPresented: $editing) { VariationEditor(variation: v, base: base) }
            .sheet(item: $steps) { r in RecipeEditor(recipe: r, isNew: false, title: tr("change its steps")) { new in var x = v; x.take(new, over: base); let y = x; Task { await library.save(y) } } }
        } else { EmptyState(title: tr("this variation is gone"), text: tr("brews made with it keep what they used.")).column().page() }
    }

    private func plan(_ v: Variation, _ base: Recipe) -> BrewPlan {
        var p = BrewPlan(recipe: base, variation: v, in: library)
        if let c = library.coffee(v.coffee?.id) { p.coffee = c.id; p.chooseBag(in: library) }
        return p
    }
    private func row(_ c: FieldChange, _ v: Variation, _ base: Recipe) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.footnote).foregroundStyle(.quiet)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let f = c.from { Text(f).foregroundStyle(.quiet).strikethrough().accessibilityLabel(tr("instead of \(f)")); Image(systemName: "arrow.right").font(.caption).foregroundStyle(.quiet).accessibilityHidden(true) }
                    Text(c.to ?? tr("left out")).font(.serif(.headline))
                }
            }
            Spacer(minLength: 0)
            Button(tr("as in the recipe"), systemImage: "arrow.uturn.backward") { let back = v.undoing(c, over: base); Task { await library.save(back, saying: tr("\(c.name) is as in the recipe again")) } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .frame(minHeight: 56)
    }
    private func free(_ v: Variation, _ base: Recipe) {
        let new = base.own(from: v); var old = v; old.archived = .now
        Task {
            if let a = try? Change.save(new), let b = try? Change.save(old), await library.apply([a, b], saying: tr("“\(new.name)” is a recipe of its own now. the variation is archived")) { navigator.open(RecipesScreen.Place.recipe(new.id)) }
        }
    }
}

/// The few things that usually change, large. The rest is behind the steps.
struct VariationEditor: View {
    @State var variation: Variation
    let base: Recipe
    var isNew = false
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var isChoosing = false
    @State private var steps: Recipe?
    /// The whole recipe as it would be brewed. Whatever is set to the recipe's own value isn't kept.
    private func field<T>(_ key: WritableKeyPath<Recipe, T>, _ change: @escaping (inout Recipe, T) -> Void) -> Binding<T> {
        Binding(get: { base.with(variation)[keyPath: key] }, set: { new in var r = base.with(variation); change(&r, new); r.coffee = base.coffee; let c = variation.coffee; variation.take(r, over: base); variation.coffee = c })
    }
    var body: some View {
        let whole = base.with(variation)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        HeadlineField(variation.title, text: $variation.name, style: .title)
                        Text(tr("a variation of \(base.name)")).foregroundStyle(.quiet)
                    }
                    .padding(20).block()
                    PageField(tr("for"), value: variation.coffee?.name ?? tr("any coffee")) { isChoosing = true }
                    VStack(alignment: .leading, spacing: 8) {
                        GrindDial(grind: field(\.setup.grind) { $0.setup.grind = $1 }, usual: base.setup.grind, note: base.setup.grind.map { tr("\($0.shownSetting) in the recipe") })
                        DialRow { l in
                            NumberDial(name: tr("coffee"), unit: "g", value: field(\.dose) { r, d in r.dose = d }.asOptional(0), step: 0.5, tone: .soft, isWide: l)
                            NumberDial(name: base.method.weighsBeverage ? tr("cup") : tr("water"), unit: "g", value: Binding(get: { whole.output }, set: { new in if let new, new > 0 { let b = field(\.self) { r, _ in r = r.scaled(to: new) }; b.wrappedValue = whole } }), step: base.method.weighsBeverage ? 1 : 5, tone: .water, isWide: l)
                            NumberDial(name: tr("temperature"), unit: "°C", value: field(\.temperature) { $0.temperature = $1 }, step: 1, usual: base.temperature ?? 93, isWide: l)
                        }
                        if whole.ice != nil || whole.addedWater != nil || base.ice != nil || base.addedWater != nil {
                            DialRow { l in
                                if whole.ice != nil || base.ice != nil { NumberDial(name: tr("ice in the server"), unit: "g", value: field(\.ice) { $0.ice = $1 == 0 ? nil : $1 }, step: 5, usual: base.ice, isWide: l) }
                                if whole.addedWater != nil || base.addedWater != nil { NumberDial(name: tr("water added after"), unit: "g", value: field(\.addedWater) { $0.addedWater = $1 == 0 ? nil : $1 }, step: 5, usual: base.addedWater, isWide: l) }
                            }
                        }
                        FlowRow { Button(tr("change its steps"), systemImage: "list.bullet") { steps = whole } }.buttonStyle(ChipButton(rest: Theme.block)).padding(.top, 6)
                    }
                    Block(tr("what's different")) { ChangeChips(changes: base.changes(to: whole), most: 20) }
                    FactFields(fields: [.number(tr("day"), "", Binding(get: { variation.number.map(Double.init) }, set: { variation.number = $0.map { Int(min(max($0, 0), 9999)) } })), .long(tr("notes"), $variation.notes)])
                    Text(tr("only what is different is kept. everything else comes from \(base.name).")).font(.footnote).foregroundStyle(.quiet)
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(isNew ? tr("new variation") : tr("variation")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { let v = variation; Task { if await library.save(v, saying: isNew ? tr("it's kept under “\(base.name)”") : nil) { dismiss() } } } }
            }
            .sheet(isPresented: $isChoosing) { CoffeePicker(selected: variation.coffee?.id) { id in variation.coffee = library.coffee(id).map { Link(id: $0.id, name: $0.name) } } }
            .sheet(item: $steps) { r in RecipeEditor(recipe: r, isNew: false, title: tr("change its steps")) { new in let c = variation.coffee; var new = new; new.coffee = base.coffee; variation.take(new, over: base); variation.coffee = c } }
        }
        .tint(.ink)
    }
}

extension Binding where Value == Double {
    func asOptional(_ empty: Double) -> Binding<Double?> { Binding<Double?>(get: { wrappedValue }, set: { wrappedValue = $0 ?? empty }) }
}

/// How a coffee has been made: its own recipes, variations of others, and recipes that were changed for a brew.
struct HowYouBrewIt: View {
    let coffee: Coffee
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    private struct Changed: Identifiable { let recipe: Recipe, brew: Brew; var id: UUID { recipe.id } }
    var body: some View {
        let own = library.recipes(for: coffee), varied = library.parcel.variations.filter { $0.coffee?.id == coffee.id && !$0.isArchived }
        let brews = library.parcel.brews.filter { $0.coffee?.id == coffee.id && !$0.simulated }
        let others: [Changed] = {
            var seen = Set(own.map(\.id) + varied.compactMap(\.base.id)), out: [Changed] = []
            for b in brews { if let r = library.recipe(b.recipe?.id), seen.insert(r.id).inserted { out.append(Changed(recipe: r, brew: b)) } }
            return out
        }()
        if !own.isEmpty || !varied.isEmpty || !others.isEmpty {
            Block(tr("how you brew it")) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(varied) { v in if let base = library.recipe(v.base.id) { NavigationLink(value: RecipesScreen.Place.variation(v.id)) { VariationRow(variation: v, base: base, isForCoffee: true) }.buttonStyle(.plain).itemMenu(v) } }
                    ForEach(others) { o in
                        NavigationLink(value: RecipesScreen.Place.recipe(o.recipe.id)) {
                            HStack(alignment: .top, spacing: 14) {
                                VStack(alignment: .leading, spacing: 6) { Text(o.brew.differences.isEmpty ? tr("with \(o.recipe.name)") : tr("based on \(o.recipe.name), changed")).font(.serif(.headline)); if !o.brew.differences.isEmpty { ChangeChips(changes: o.brew.differences, most: 4) } }.multilineTextAlignment(.leading)
                                Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).padding(.top, 5).accessibilityHidden(true)
                            }
                            .padding(.horizontal, 18).padding(.vertical, 14).block().contentShape(.rect(cornerRadius: 22))
                        }
                        .buttonStyle(.plain)
                    }
                    if !own.isEmpty { RecipeGrid(recipes: own) { r in NavigationLink(value: RecipesScreen.Place.recipe(r.id)) { RecipeTile(recipe: r) }.buttonStyle(.plain) } }
                }
            }
        }
    }
}

// MARK: - Classic recipes

/// Well-known recipes to look through. Adding one makes it theirs; nothing is in the list by itself.
struct ClassicsScreen: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text(tr("a few that are worth knowing. add what you'd like to try, then change it as you please.")).font(.serif(.title3))
                    group(tr("good to start with"), Classic.ways.filter(\.isSuggested)); group(tr("pour-over"), Classic.pours); group(tr("other ways to pour"), Classic.ways.filter { !$0.isSuggested }); group(tr("espresso"), Classic.shots)
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("classic recipes")).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("done")) { dismiss() } } }
        }
        .tint(.ink)
    }
    private func group(_ name: String, _ all: [Classic]) -> some View { Block(name) { VStack(spacing: 8) { ForEach(all) { row($0) } } } }
    /// A brewer of theirs that can do it, or could with less water.
    private func brewer(for c: Classic) -> String? {
        let able = library.parcel.brewers.filter { b in !b.isArchived && !b.isMachine && b.drains != nil && b.drains != .open && (b.misfits(c.recipe).isEmpty || b.fitting(c.recipe) != nil) }
        if let b = able.first(where: { $0.misfits(c.recipe).isEmpty }) { return tr("works with your \(b.name)") }
        return able.first.flatMap { b in b.fitting(c.recipe).map { tr("your \(b.name) holds \(Say.number($0.output)) g of it, so brew it smaller") } }
    }
    private func row(_ c: Classic) -> some View {
        let r = c.recipe, mine = library.recipe(r.id), machines = library.parcel.brewers.filter { $0.isMachine && !$0.isArchived && $0.abilities != nil }
        // Only when no machine of theirs can do it.
        let misfits = r.method.weighsBeverage && !machines.isEmpty && machines.allSatisfy { !$0.misfits(r).isEmpty } ? machines[0].misfits(r) : []
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.name).font(.serif(.title3)); Text([RecipeWords.line(r), r.setup.brewer?.name].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                    Text(c.line).font(.subheadline).foregroundStyle(.quiet)
                    if let credit = r.source.credit, !credit.hasPrefix(tr("a common way to make it")) { Text(credit).font(.footnote).foregroundStyle(.quiet) }
                    // Said once and plainly, because it decides whether it can be made at all.
                    if let needs = c.needs { let mine = brewer(for: c); Label(mine ?? needs, systemImage: mine == nil ? "info.circle" : "checkmark.circle").font(.footnote.weight(.medium)) }
                    ForEach(misfits, id: \.self) { Text($0).font(.footnote).foregroundStyle(.alert) }
                }
                Spacer(minLength: 0)
                Button { add(c, mine) } label: { Image(systemName: mine == nil || mine!.isArchived ? "plus" : "checkmark").font(.title3.weight(.semibold)).foregroundStyle(mine == nil || mine!.isArchived ? Theme.ink : Theme.water).frame(width: 48, height: 48).background(.paper, in: .circle) }
                    .buttonStyle(.plain).disabled(mine.map { !$0.isArchived } ?? false).accessibilityLabel(mine == nil ? tr("add \(r.name)") : tr("\(r.name) is in your recipes"))
            }
            .padding(18)
            if !r.method.weighsBeverage { RecipeShape(recipe: r).fill(.water).frame(height: 40).accessibilityHidden(true) }
        }
        .block()
    }
    private func add(_ c: Classic, _ mine: Recipe?) {
        // One that was put away comes back as it was left.
        var r = mine ?? c.recipe; r.archived = nil; if mine == nil { r.created = .now }
        let new = r; Task { await library.save(new, saying: tr("“\(new.name)” is in your recipes")) }
    }
}
