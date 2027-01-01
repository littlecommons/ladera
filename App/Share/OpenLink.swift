import Exchange
import Model
import Storage
import SwiftUI

/// A recipe or a brew somebody shared. It is only looked at until someone chooses to keep something of it.
struct OpenLink: View {
    let id: String
    @State private var shared: SharedRecipe?
    @State private var problem: LinkProblem?
    @State private var tries = 0
    @State private var way: SharedRecipe.Way?
    /// What was in the library when it was opened. The pages keep to it, or they would change under the hand while they close.
    @State private var had = Parcel()
    @Environment(\.dynamicTypeSize) private var type
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    init(id: String, shared: SharedRecipe? = nil) { self.id = id; _shared = State(initialValue: shared) }

    var body: some View {
        NavigationStack {
            Group {
                if let shared, shared.went != nil { brew(shared) }
                else if let shared { KeepShared(shared: shared, way: .recipe, had: had, isWhole: true) { dismiss() } }
                else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            if let problem {
                                EmptyState(title: tr("it can't be opened"), text: problem.words)
                                if problem != .gone { FlowRow { Button(tr("try again")) { self.problem = nil; tries += 1 }; Link(tr("open it on the web"), destination: Links.url(id)) }.buttonStyle(ChipButton(rest: Theme.block)) }
                            } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 80) }
                        }
                        .column().padding(.vertical, 12)
                    }
                    .page().navigationTitle(tr("a shared link")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
                }
            }
            .navigationDestination(item: $way) { w in if let shared { KeepShared(shared: shared, way: w, had: had) { dismiss() } } }
        }
        .tint(.ink)
        .task(id: tries) { await open() }
    }

    private func open() async {
        if shared == nil { had = library.parcel } else if had.count == 0 { had = library.parcel }
        do {
            var new: SharedRecipe
            if let shared { new = shared } else { new = try await Links.client.open(id) }
            if shared == nil { shared = new; rehearse(new) }
            for i in new.pictures.indices where new.pictures[i].data == nil {
                // Without its picture it is still what was shared.
                if let d = try? await Links.client.picture(new.pictures[i]) { new.pictures[i].data = d; shared = new }
            }
        } catch is CancellationError {} catch { withAnimation { problem = error as? LinkProblem ?? .broke } }
    }
    private func rehearse(_ s: SharedRecipe) {
        #if DEBUG
        if let w = Rehearsals.value("-way") { way = w == "brew" ? .brew : .recipe }
        #endif
    }

    /// A brew: how it went, and the ways to have it. Only those that are possible are there.
    private func brew(_ s: SharedRecipe) -> some View {
        let isOwn = library.links.contains { $0.id == id }
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isOwn ? tr("you shared this brew") : s.by.map { tr("“\($0)” shared a brew") } ?? tr("someone shared a brew")).foregroundStyle(.quiet)
                    if s.ways.isEmpty { Text(tr("nothing was measured and no recipe came along, so there's nothing to keep.")).foregroundStyle(.quiet) }
                }
                SharedRecipeView(shared: s)
                ReportLink(id: id, isBrew: true)
            }
            .column().padding(.vertical, 12)
        }
        .page().navigationTitle(tr("a shared brew")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("done")) { dismiss() } } }
        .safeAreaInset(edge: .bottom) {
            if !s.ways.isEmpty {
                // Side by side, so that the brew keeps the page.
                let both = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                both {
                    if s.ways.contains(.brew) { Button(s.ways.count > 1 ? tr("copy the brew") : tr("copy the brew as a recipe")) { way = .brew }.buttonStyle(BigButton()).accessibilityHint(tr("as a recipe, with what was really poured")) }
                    if s.ways.contains(.recipe) { Button(tr("keep the recipe")) { way = .recipe }.buttonStyle(BigButton(isQuiet: s.ways.count > 1)) }
                }
                .column().padding(.vertical, 10).background(.paper)
            }
        }
    }
}

private struct ReportLink: View {
    let id: String
    let isBrew: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Link(isBrew ? tr("report this brew") : tr("report this recipe"), destination: RecipeLink.report(id, isBrew: isBrew, at: Links.origin)).buttonStyle(ChipButton(rest: Theme.block))
            Text(tr("this opens a mail to us with the link in it.")).font(.footnote).foregroundStyle(.quiet)
        }
    }
}

/// A recipe from a link before it's saved: one that was shared, or a brew as a recipe of its own.
private struct KeepShared: View {
    let shared: SharedRecipe
    let way: SharedRecipe.Way
    let had: Parcel
    /// The only page, with everything that was shared on it.
    var isWhole = false
    let close: () -> Void
    @State private var takes: [SharedRecipe.Part: SharedRecipe.Take] = [:]
    @State private var isSaving = false
    @State private var trouble: String?
    /// The copy of a brew, when somebody changed it first.
    @State private var edited: Recipe?
    @State private var isEditing = false
    /// Kept a moment ago, and made on another machine than the person's own.
    @State private var kept: Recipe?
    @State private var isFitting = false
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator

    private var id: String { shared.id }
    private var before: Recipe? { way == .recipe ? had.kept(from: id) : had.copied(from: id)?.recipe }
    private var variation: Variation? { way == .brew ? had.copied(from: id)?.variation : nil }
    private var isOwn: Bool { library.links.contains { $0.id == id } }
    private var isNewer: Bool { before.map { shared.revision > ($0.sharedFrom?.revision ?? 0) } ?? false }
    private var original: Recipe? { way == .brew && before == nil ? shared.original(in: had) : nil }
    private var recipe: Recipe? { way == .recipe ? shared.recipe : edited ?? shared.copy(in: had) }
    /// One copy of a brew is enough. It can be changed like any recipe.
    private var isDone: Bool { way == .brew && (variation != nil || before != nil && !isNewer) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) { if let kept { fit(kept) } else { look } }
                .column().padding(.vertical, 12)
        }
        .page().navigationTitle(isWhole ? tr("a shared recipe") : way == .recipe ? tr("keep the recipe") : tr("copy the brew")).navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(kept != nil)
        .toolbar { if isWhole || kept != nil { ToolbarItem(placement: .cancellationAction) { Button(kept == nil ? tr("cancel") : tr("done")) { if let kept { finish(kept.id) } else { close() } } } } }
        .safeAreaInset(edge: .bottom) {
            if kept == nil, !isDone {
                VStack(alignment: .leading, spacing: 10) {
                    if let trouble { Label(trouble, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert) }
                    Button(isNewer ? tr("keep the newer one") : way == .brew ? (original == nil ? tr("save the recipe") : tr("save the variation")) : before != nil || isOwn && isWhole ? tr("keep another copy") : tr("keep it")) { keep() }.buttonStyle(BigButton()).disabled(isSaving)
                }
                .column().padding(.vertical, 10).background(.paper)
            }
        }
        .onAppear { if takes.isEmpty { takes = shared.suggested(in: had, way, after: before) } }
        .sheet(isPresented: $isFitting) { if let kept { FitScreen(base: kept, whole: kept, machine: machines.first?.id) { v in close(); navigator.show(RecipesScreen.Place.variation(v.id), in: .recipes) } } }
        .sheet(isPresented: $isEditing) { if let recipe { RecipeEditor(recipe: recipe, isNew: true, title: tr("change it first")) { new in withAnimation { edited = new } } } }
    }

    // MARK: Looking

    @ViewBuilder private var look: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.serif(.title)).accessibilityAddTraits(.isHeader)
            if isDone {
                Text(variation != nil ? tr("you copied it already, as a variation of your recipe. there's no need for a second one.") : tr("you copied it already. there's no need for a second one.")).foregroundStyle(.quiet)
                Button(tr("open yours")) { if let variation { close(); navigator.show(RecipesScreen.Place.variation(variation.id), in: .recipes) } else if let before { finish(before.id) } }.buttonStyle(ChipButton(rest: Theme.block))
            } else if let before {
                Text(isNewer ? tr("you kept an older one of it. the newer one becomes version \(before.version + 1) of yours, and yours stays as it is.") : tr("you kept it already.")).foregroundStyle(.quiet)
                Button(tr("open yours")) { finish(before.id) }.buttonStyle(ChipButton(rest: Theme.block))
            } else if way == .brew { Text(about).foregroundStyle(.quiet) }
            else if isWhole { Text(isOwn ? tr("it's your own link. this is what others see.") : tr("have a look. nothing is saved before you touch “keep it”.")).foregroundStyle(.quiet) }
            else { Text(tr("just as it was followed, without what was different that day.")).foregroundStyle(.quiet) }
        }
        if isWhole { SharedRecipeView(shared: shared) }
        else if let recipe {
            if let original { VStack(alignment: .leading, spacing: 8) { Text(tr("what is different from “\(original.name)”")).font(.footnote).foregroundStyle(.quiet); ChangeChips(changes: original.changes(to: recipe).filter { $0.name != tr("time") }, most: 12) } }
            if way == .brew, !isDone { FlowRow { Button(edited == nil ? tr("change something first") : tr("change it again"), systemImage: "square.and.pencil") { isEditing = true }; if edited != nil { Button(tr("as it was brewed")) { withAnimation { edited = nil } } } }.buttonStyle(ChipButton(rest: Theme.block)) }
            RecipeHead(recipe: recipe)
            RecipeBody(recipe: recipe, shared: shared, way: way)
        }
        if !isDone { choices }
        if isWhole { ReportLink(id: id, isBrew: false) }
    }
    private var title: String {
        guard isWhole else { return way == .recipe ? tr("the recipe it followed") : tr("this brew as a recipe") }
        return isOwn ? tr("you shared this recipe") : shared.by.map { tr("“\($0)” shared a recipe") } ?? tr("someone shared a recipe")
    }
    private var about: String {
        let isShot = shared.went?.method.weighsBeverage == true
        let real = isShot ? tr("the dose, the stages and the yield are what really happened.") : tr("the dose, the pours and their times are what really happened.")
        if let original { return real + tr(" you have “\(original.name)”, so this becomes a variation of it, and your recipe stays as it is.") }
        return real + (shared.recipe == nil ? "" : isShot ? tr(" notes on the steps come from the recipe it followed.") : tr(" swirls and notes come from the recipe it followed."))
    }

    /// What becomes of the coffee and the equipment. Nobody has to choose: the person's own things are found, and nothing new
    /// comes in without being asked for.
    @ViewBuilder private var choices: some View {
        let s = shared
        let parts = SharedRecipe.Part.allCases.filter { p in s.name(p, way) != nil && (s.thing(p, way) != nil || s.own(p, in: had, way) != nil) && !isChosen(p) }
        if !parts.isEmpty {
            Block(tr("in your \(Brand.name)")) {
                VStack(spacing: 8) {
                    ForEach(parts, id: \.self) { p in
                        let mine = s.own(p, in: had, way), theirs = s.thing(p, way), take = takes[p] ?? .name
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 14) {
                                if p != .coffee, let item = mine ?? theirs { ThingPicture(item: item, size: DrawingStyle.row) }
                                VStack(alignment: .leading, spacing: 1) { Text(tr(choice: p.rawValue)).font(.footnote).foregroundStyle(.quiet); Text(s.name(p, way) ?? "").font(.serif(.headline)) }
                            }
                            .accessibilityElement(children: .combine)
                            FlowRow {
                                if let mine { chip(tr("use yours"), take == .mine(mine.id)) { takes[p] = .mine(mine.id) }.accessibilityLabel(tr("use yours, \(mine.title)")) }
                                others(p, besides: mine?.id, take)
                                if theirs != nil { chip(p == .coffee ? tr("add it to your coffees") : tr("add it to your equipment"), take == .add) { takes[p] = .add } }
                                chip(tr("only its name"), take == .name) { takes[p] = .name }
                            }
                            if p == .grinder, let g = s.made(way)?.setup.grind, edited == nil || edited?.setup.grind == g, g.contains(where: \.isNumber), take != mine.map({ .mine($0.id) }) {
                                Text(tr("“\(g.shownSetting)” is a setting of this grinder. on another one it's another number.") + (Self.isMine(take) ? tr(" your recipe will say “\(s.grind(onAnother: true, way) ?? g)”.") : "")).font(.footnote).foregroundStyle(.quiet)
                            }
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                    }
                }
            }
        }
    }
    /// Whether the person picked something else for it while changing the copy.
    private func isChosen(_ p: SharedRecipe.Part) -> Bool {
        guard let edited, let was = shared.made(way) else { return false }
        return switch p { case .coffee: edited.coffee != was.coffee; case .brewer: edited.setup.brewer != was.setup.brewer; case .grinder: edited.setup.grinder != was.setup.grinder; case .water: edited.setup.water != was.setup.water }
    }
    private static func isMine(_ t: SharedRecipe.Take) -> Bool { if case .mine = t { true } else { false } }
    /// Another one of the person's own, when nothing has the same name.
    @ViewBuilder private func others(_ p: SharedRecipe.Part, besides mine: UUID?, _ take: SharedRecipe.Take) -> some View {
        let l = had, isShot = shared.made(way)?.method.weighsBeverage ?? false
        let all: [any Item] = switch p { case .coffee: l.coffees; case .brewer: l.brewers.filter { $0.isMachine == isShot }; case .grinder: l.grinders; case .water: l.waters }
        let some = all.filter { !$0.isArchived && $0.id != mine }
        if !some.isEmpty {
            let chosen = some.first { take == .mine($0.id) }
            Menu(chosen?.title ?? (mine == nil ? tr("one of yours") : tr("another of yours"))) { ForEach(some, id: \.id) { i in Button(i.title) { takes[p] = .mine(i.id) } } }
                .buttonStyle(ChipButton(isOn: chosen != nil, rest: Theme.paper)).accessibilityAddTraits(chosen != nil ? .isSelected : [])
        }
    }
    private func chip(_ words: String, _ isOn: Bool, act: @escaping () -> Void) -> some View { Button(words) { withAnimation(.snappy) { act() } }.buttonStyle(ChipButton(isOn: isOn, rest: Theme.paper)).accessibilityAddTraits(isOn ? .isSelected : []) }

    // MARK: Keeping

    private var machines: [Brewer] { library.parcel.brewers.filter { $0.isMachine && !$0.isArchived } }

    private func keep() {
        isSaving = true; trouble = nil
        Task {
            defer { isSaving = false }
            let now = library.parcel, takes = takes, old = isNewer ? before : nil, s = shared, way = way, edited = edited
            let plan = await Task.detached { s.plan(takes, way, edited: edited, into: now, after: old, at: Links.origin) }.value
            guard plan.problems.isEmpty, plan.canImport else { trouble = tr("something in it can't be used, so nothing was saved. ask for a file instead."); return }
            let base = plan.entries.lazy.compactMap { $0.item as? Variation }.first.flatMap { library.recipe($0.base.id) }
            guard let changes = await library.bring(plan, saying: base.map { tr("it's a variation of “\($0.name)” now") } ?? tr("“\(recipe?.name ?? "")” is in your recipes"), progress: { _, _ in }) else { trouble = tr("that couldn't be saved. is the phone full?"); return }
            for c in changes {
                if case .put(.variation, let id, _) = c { close(); return navigator.show(RecipesScreen.Place.variation(id), in: .recipes) }
                guard case .put(.recipe, let id, _) = c, let new = library.recipe(id) else { continue }
                // A shot made on another machine can be made to fit right away.
                if new.method.weighsBeverage, let on = new.madeOn, library.mine(on) == nil, !machines.isEmpty { withAnimation { kept = new } } else { finish(id) }
                return
            }
            trouble = tr("that couldn't be saved. is the phone full?")
        }
    }
    private func finish(_ id: UUID) { close(); navigator.show(RecipesScreen.Place.recipe(id), in: .recipes) }

    @ViewBuilder private func fit(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("it's in your recipes")).font(.serif(.title)).accessibilityAddTraits(.isHeader)
            Text(tr("it was made on the \(r.madeOn?.name ?? ""). \(machines.count == 1 ? tr("you have the \(machines[0].name).") : tr("you have other machines.")) \(Brand.name) can fit it, and shows what is different before you save it.")).foregroundStyle(.quiet)
        }
        RecipeTile(recipe: r)
        VStack(spacing: 10) {
            Button(machines.count == 1 ? tr("fit it to the \(machines[0].name)") : tr("fit it to your machine")) { isFitting = true }.buttonStyle(BigButton())
            Button(tr("leave it as it is")) { finish(r.id) }.buttonStyle(BigButton(isQuiet: true))
        }
    }
}

/// On a recipe that came from a link. The app looks only when the button is touched.
struct SharedFromBlock: View {
    let recipe: Recipe
    let from: Recipe.Shared
    @Environment(Navigator.self) private var navigator
    @State private var isLooking = false
    @State private var words: String?
    var body: some View {
        Block(tr("from a link")) {
            VStack(alignment: .leading, spacing: 10) {
                Text(words ?? tr("whoever shared it may have changed it since. yours stays as it is.")).foregroundStyle(.quiet)
                FlowRow {
                    Button(isLooking ? tr("looking…") : tr("look for a newer version")) { look() }.disabled(isLooking)
                    Link(tr("open the link"), destination: Links.url(from.id))
                }
                .buttonStyle(ChipButton())
            }
        }
    }
    private func look() {
        isLooking = true
        Task {
            defer { isLooking = false }
            do {
                let new = try await Links.client.open(from.id)
                if new.revision > from.revision { words = nil; navigator.open(link: from.id, new) } else { words = tr("you have the newest one.") }
            } catch is CancellationError {} catch { words = error as? LinkProblem == .gone ? tr("it isn't online anymore. yours stays.") : Links.words(error) }
        }
    }
}
