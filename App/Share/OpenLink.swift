import Exchange
import Model
import Storage
import SwiftUI

/// A recipe somebody shared. It is only looked at until "keep it" is touched.
struct OpenLink: View {
    let id: String
    @State private var shared: SharedRecipe?
    @State private var problem: LinkProblem?
    @State private var takes: [SharedRecipe.Part: SharedRecipe.Take] = [:]
    @State private var tries = 0
    @State private var isSaving = false
    @State private var trouble: String?
    /// Kept a moment ago, and made on another machine than the person's own.
    @State private var kept: Recipe?
    @State private var isFitting = false
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss

    init(id: String, shared: SharedRecipe? = nil) { self.id = id; _shared = State(initialValue: shared) }

    /// What was in the library when the recipe was opened. The page keeps to it, or it would change under the hand while it closes.
    @State private var had = Parcel()
    /// The newest one kept from this link before.
    private var before: Recipe? { had.recipes.filter { $0.sharedFrom?.id == id && !$0.isArchived }.max { ($0.sharedFrom!.revision, $0.version) < ($1.sharedFrom!.revision, $1.version) } }
    private var isOwn: Bool { library.links.contains { $0.id == id } }
    private var isNewer: Bool { before.map { b in (shared?.revision ?? 0) > b.sharedFrom!.revision } ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let kept { fit(kept) } else if let shared { look(shared) }
                    else if let problem {
                        EmptyState(title: "it can't be opened", text: problem.words)
                        if problem != .gone { FlowRow { Button("try again") { self.problem = nil; tries += 1 }; Link("open it on the web", destination: Links.url(id)) }.buttonStyle(ChipButton(rest: Theme.block)) }
                    } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 80) }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle("a shared recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(kept == nil ? "cancel" : "done") { if let kept { finish(kept.id) } else { dismiss() } } } }
            .safeAreaInset(edge: .bottom) {
                if let shared, kept == nil {
                    VStack(alignment: .leading, spacing: 10) {
                        if let trouble { Label(trouble, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert) }
                        Button(isNewer ? "keep the newer one" : before != nil || isOwn ? "keep another copy" : "keep it") { keep(shared) }.buttonStyle(BigButton()).disabled(isSaving)
                    }
                    .column().padding(.vertical, 10).background(.paper)
                }
            }
        }
        .tint(.ink)
        .task(id: tries) { await open() }
        .sheet(isPresented: $isFitting) { if let kept { FitScreen(base: kept, whole: kept, machine: machines.first?.id) { v in dismiss(); navigator.show(RecipesScreen.Place.variation(v.id), in: .recipes) } } }
    }

    private func open() async {
        had = library.parcel
        do {
            var new: SharedRecipe
            if let shared { new = shared } else { new = try await Links.client.open(id) }
            if shared == nil { shared = new; takes = new.suggested(in: had, after: before) } else if takes.isEmpty { takes = new.suggested(in: had, after: before) }
            for i in new.pictures.indices where new.pictures[i].data == nil {
                // Without its picture the recipe is still the recipe.
                if let d = try? await Links.client.picture(new.pictures[i]) { new.pictures[i].data = d; shared = new }
            }
        } catch is CancellationError {} catch { withAnimation { problem = error as? LinkProblem ?? .broke } }
    }

    // MARK: Looking

    @ViewBuilder private func look(_ s: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isOwn ? "you shared this recipe" : s.by.map { "“\($0)” shared a recipe" } ?? "someone shared a recipe").font(.serif(.title)).accessibilityAddTraits(.isHeader)
            if isOwn { Text("it's your own link. this is what others see.").foregroundStyle(.quiet) }
            else if let before {
                Text(isNewer ? "you kept an older one of it. the newer one becomes version \(before.version + 1) of yours, and yours stays as it is." : "you kept it already.").foregroundStyle(.quiet)
                Button("open yours") { finish(before.id) }.buttonStyle(ChipButton(rest: Theme.block))
            } else { Text("have a look. nothing is saved before you touch “keep it”.").foregroundStyle(.quiet) }
        }
        SharedRecipeView(shared: s)
        choices(s)
        VStack(alignment: .leading, spacing: 8) {
            Link("report this recipe", destination: RecipeLink.report(id, at: Links.origin)).buttonStyle(ChipButton(rest: Theme.block))
            Text("this opens a mail to us with the link in it.").font(.footnote).foregroundStyle(.quiet)
        }
    }

    /// What becomes of the coffee and the equipment. Nobody has to choose: the person's own things are found, and nothing new
    /// comes in without being asked for.
    @ViewBuilder private func choices(_ s: SharedRecipe) -> some View {
        let parts = SharedRecipe.Part.allCases.filter { p in s.name(p) != nil && (s.thing(p) != nil || s.own(p, in: had) != nil) }
        if !parts.isEmpty {
            Block("in your \(Brand.name)") {
                VStack(spacing: 8) {
                    ForEach(parts, id: \.self) { p in
                        let mine = s.own(p, in: had), theirs = s.thing(p), take = takes[p] ?? .name
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 14) {
                                if p != .coffee, let item = mine ?? theirs { ThingPicture(item: item, size: DrawingStyle.row) }
                                VStack(alignment: .leading, spacing: 1) { Text(p.rawValue).font(.footnote).foregroundStyle(.quiet); Text(s.name(p) ?? "").font(.serif(.headline)) }
                            }
                            .accessibilityElement(children: .combine)
                            FlowRow {
                                if let mine { chip("use yours", take == .mine(mine.id)) { takes[p] = .mine(mine.id) }.accessibilityLabel("use yours, \(mine.title)") }
                                others(p, besides: mine?.id, take)
                                if theirs != nil { chip(p == .coffee ? "add it to your coffees" : "add it to your equipment", take == .add) { takes[p] = .add } }
                                chip("only its name", take == .name) { takes[p] = .name }
                            }
                            if p == .grinder, let g = s.recipe.setup.grind, g.contains(where: \.isNumber), take != mine.map({ .mine($0.id) }) {
                                Text("“\(g)” is a setting of this grinder. on another one it's another number." + (Self.isMine(take) ? " your recipe will say “\(s.grind(onAnother: true) ?? g)”." : "")).font(.footnote).foregroundStyle(.quiet)
                            }
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                    }
                }
            }
        }
    }
    private static func isMine(_ t: SharedRecipe.Take) -> Bool { if case .mine = t { true } else { false } }
    /// Another one of the person's own, when nothing has the same name.
    @ViewBuilder private func others(_ p: SharedRecipe.Part, besides mine: UUID?, _ take: SharedRecipe.Take) -> some View {
        let l = had
        let all: [any Item] = switch p { case .coffee: l.coffees; case .brewer: l.brewers.filter { $0.isMachine == (shared?.recipe.method.weighsBeverage ?? false) }; case .grinder: l.grinders; case .water: l.waters }
        let some = all.filter { !$0.isArchived && $0.id != mine }
        if !some.isEmpty {
            let chosen = some.first { take == .mine($0.id) }
            Menu(chosen?.title ?? (mine == nil ? "one of yours" : "another of yours")) { ForEach(some, id: \.id) { i in Button(i.title) { takes[p] = .mine(i.id) } } }
                .buttonStyle(ChipButton(isOn: chosen != nil, rest: Theme.paper)).accessibilityAddTraits(chosen != nil ? .isSelected : [])
        }
    }
    private func chip(_ words: String, _ isOn: Bool, act: @escaping () -> Void) -> some View { Button(words) { withAnimation(.snappy) { act() } }.buttonStyle(ChipButton(isOn: isOn, rest: Theme.paper)).accessibilityAddTraits(isOn ? .isSelected : []) }

    // MARK: Keeping

    private var machines: [Brewer] { library.parcel.brewers.filter { $0.isMachine && !$0.isArchived } }

    private func keep(_ s: SharedRecipe) {
        isSaving = true; trouble = nil
        Task {
            defer { isSaving = false }
            let now = library.parcel, takes = takes, old = isNewer ? before : nil
            let plan = await Task.detached { s.plan(takes, into: now, after: old) }.value
            guard plan.problems.isEmpty, plan.canImport else { trouble = "something in it can't be used, so nothing was saved. ask for the recipe as a file."; return }
            guard let changes = await library.bring(plan, saying: "“\(s.recipe.name)” is in your recipes", progress: { _, _ in }),
                  let id = changes.lazy.compactMap({ c in if case .put(.recipe, let id, _) = c { id } else { nil } }).first, let new = library.recipe(id) else { trouble = "that couldn't be saved. is the phone full?"; return }
            // A shot made on another machine can be made to fit right away.
            if new.method.weighsBeverage, let on = new.madeOn, library.mine(on) == nil, !machines.isEmpty { withAnimation { kept = new } } else { finish(id) }
        }
    }
    private func finish(_ id: UUID) { dismiss(); navigator.show(RecipesScreen.Place.recipe(id), in: .recipes) }

    @ViewBuilder private func fit(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("it's in your recipes").font(.serif(.title)).accessibilityAddTraits(.isHeader)
            Text("it was made on the \(r.madeOn?.name ?? ""). \(machines.count == 1 ? "you have the \(machines[0].name)." : "you have other machines.") \(Brand.name) can fit it, and shows what is different before you save it.").foregroundStyle(.quiet)
        }
        RecipeTile(recipe: r)
        VStack(spacing: 10) {
            Button(machines.count == 1 ? "fit it to the \(machines[0].name)" : "fit it to your machine") { isFitting = true }.buttonStyle(BigButton())
            Button("leave it as it is") { finish(r.id) }.buttonStyle(BigButton(isQuiet: true))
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
        Block("from a link") {
            VStack(alignment: .leading, spacing: 10) {
                Text(words ?? "whoever shared it may have changed it since. yours stays as it is.").foregroundStyle(.quiet)
                FlowRow {
                    Button(isLooking ? "looking…" : "look for a newer version") { look() }.disabled(isLooking)
                    Link("open the link", destination: Links.url(from.id))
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
                if new.revision > from.revision { words = nil; navigator.open(link: from.id, new) } else { words = "you have the newest one." }
            } catch is CancellationError {} catch { words = error as? LinkProblem == .gone ? "it isn't online anymore. yours stays." : Links.words(error) }
        }
    }
}
