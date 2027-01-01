import Exchange
import Model
import SwiftUI

/// First in the share page of a recipe: a link to it, or the one it already has.
struct LinkBlock: View {
    let recipe: Recipe
    @Environment(Library.self) private var library
    @State private var copied = false
    var body: some View {
        Block("share it with a link") {
            VStack(alignment: .leading, spacing: 12) {
                if let link = library.link(for: recipe) {
                    LinkLine(link: link, recipe: library.newest(link.recipe))
                    ShareLink(item: Links.url(link.id)) { Text("share the link") }.buttonStyle(BigButton())
                    FlowRow {
                        Button(copied ? "copied" : "copy it") { UIPasteboard.general.url = Links.url(link.id); copied = true }
                        NavigationLink("update it") { MakeLink(recipe: recipe, link: link) }
                    }
                    .buttonStyle(ChipButton(rest: Theme.block))
                } else {
                    Text("anyone with the link can see it on the web and keep a copy in \(Brand.name). you'll see exactly what goes online first.").foregroundStyle(.quiet)
                    NavigationLink("choose what goes along") { MakeLink(recipe: recipe) }.buttonStyle(BigButton())
                }
            }
        }
    }
}

/// The address of a link, and whether the recipe has changed since.
struct LinkLine: View {
    let link: MyLink
    /// The recipe as it is today.
    let recipe: Recipe?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Links.short(link.id)).font(.serif(.headline)).textSelection(.enabled)
            Text(link.changed.map { "updated \(Say.day($0))" } ?? "made \(Say.day(link.made))").font(.subheadline).foregroundStyle(.quiet)
            if let recipe { if recipe.updated > (link.changed ?? link.made).addingTimeInterval(2) { Text("your recipe has changed since").font(.subheadline) } }
            else { Text("the recipe isn't on this device anymore").font(.subheadline) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Everything that goes online, before it does. Nothing is sent until the button at the bottom is touched.
struct MakeLink: View {
    let recipe: Recipe
    /// The link to change, or nil for a new one.
    @State var link: MyLink?
    @State private var choice: SmallCopy.Choice
    @State private var by: String
    @State private var shots: [SmallCopy.Shot]?
    @State private var copy: SmallCopy?
    @State private var opened: SharedRecipe?
    @State private var work: Task<Void, Never>?
    @State private var problem: LinkProblem?
    @State private var done: MyLink?
    @State private var copied = false
    @FocusState private var isTyping: Bool
    @Environment(Library.self) private var library

    init(recipe: Recipe, link: MyLink? = nil) {
        self.recipe = recipe; _link = State(initialValue: link); _choice = State(initialValue: link?.choice ?? .init()); _by = State(initialValue: link?.by ?? "")
    }
    private struct Chosen: Equatable { var choice: SmallCopy.Choice, by: String, shots: Int? }

    var body: some View {
        ScrollView {
            if let done { finished(done) } else { choosing }
        }
        .page().background(Theme.paper.ignoresSafeArea()).navigationTitle(done != nil ? "it's online" : action).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
        .navigationBarBackButtonHidden(work != nil).interactiveDismissDisabled(work != nil)
        .safeAreaInset(edge: .bottom) { if done == nil { bottom } }
        .task { if shots == nil { shots = await library.shots(of: recipe) } }
        .task(id: Chosen(choice: choice, by: by, shots: shots?.count)) {
            let r = recipe, p = library.parcel, c = choice, b = by, s = shots ?? []
            let new = await Task.detached { let copy = SmallCopy(of: r, with: p, choice: c, by: b, pictures: s); return (copy, copy.problems.isEmpty ? copy.asOpened : nil) }.value
            if !Task.isCancelled { copy = new.0; if copy?.problems.isEmpty == true { opened = new.1 } }
        }
    }

    // MARK: Before

    private var choosing: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                Text("this is what goes online").font(.serif(.title)).accessibilityAddTraits(.isHeader)
                Text("anyone with the link can see it and keep a copy. nothing is sent before you touch “\(action)”.").foregroundStyle(.quiet)
            }
            switches
            VStack(alignment: .leading, spacing: 2) {
                Text("who it's from").font(.footnote).foregroundStyle(.quiet).accessibilityHidden(true)
                TextField("", text: $by, prompt: Text("nobody. type a name if you want one").foregroundStyle(.quiet)).font(.serif(.headline)).textContentType(nil).autocorrectionDisabled().submitLabel(.done).focused($isTyping).accessibilityLabel("who it's from").frame(minHeight: 32)
            }
            .padding(.horizontal, 18).padding(.vertical, 12).block().contentShape(.rect).onTapGesture { isTyping = true }
            if let opened {
                VStack(alignment: .leading, spacing: 16) {
                    Text("what people will see").font(.serif(.title3)).accessibilityAddTraits(.isHeader)
                    if let by = copy?.by { Text("“\(by)” shared this").foregroundStyle(.quiet) }
                    SharedRecipeView(shared: opened) { choice.without.insert($0) }
                }
            } else if copy == nil || copy?.problems.isEmpty == true { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40) }
            Text("not in it: your brews and ratings, bags, prices and dates, and your own notes on the coffee and equipment. a link that nobody opens for 12 months is deleted.").font(.footnote).foregroundStyle(.quiet)
        }
        .column().padding(.vertical, 12)
        .disabled(work != nil)
    }

    private var switches: some View {
        let s = recipe.setup, things = [s.brewer?.name, s.grinder?.name, s.water?.name].compactMap { $0 } + s.accessories.map(\.name)
        let hasNotes = recipe.intent != nil || recipe.instructions != nil || !recipe.tags.isEmpty || !recipe.machineNotes.isEmpty || recipe.steps.contains { $0.note != nil || $0.machineNote != nil }
        let hasThings = !things.isEmpty || s.filter != nil || s.burrs != nil || s.speed != nil || s.slowFeeding != nil || recipe.madeFor != nil
        return Group {
            if recipe.coffee != nil || hasThings || hasNotes || shots?.isEmpty == false {
                SwitchList {
                    if let c = recipe.coffee { row("the coffee", c.name, $choice.coffee) }
                    if hasThings { row("the equipment", things.isEmpty ? "filter and settings" : things.joined(separator: ", "), $choice.equipment) }
                    if let shots, !shots.isEmpty { row("pictures", shots.count == 1 ? "one, of the \(shots[0].of.rawValue)" : "\(shots.count), only what is in the frame", Binding(get: { choice.pictures && !shots.allSatisfy { choice.without.contains($0.id) } }, set: { choice.pictures = $0; if $0 { choice.without = [] } })) }
                    if hasNotes { row("notes", "what it should taste like, tips and tags", $choice.notes) }
                }
            }
        }
    }
    private func row(_ name: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn.animation(.snappy)) { VStack(alignment: .leading, spacing: 2) { Text(name); Text(detail).font(.footnote).foregroundStyle(.quiet).lineLimit(2) } }.frame(minHeight: 58)
    }

    private var action: String { link == nil || problem == .gone ? "make a link" : "update the link" }
    private var bottom: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let words = copy?.problems.first { note(words + (words.hasSuffix(".") ? "" : ". change that in the recipe first")) }
            else if let problem { note(problem == .gone && link != nil ? "this recipe isn't online anymore. you can make a new link, but the old one stays empty." : problem.words) }
            if problem == .gone, let old = link { Button("make a new link") { problem = nil; link = nil; Task { await library.forget(old) } }.buttonStyle(BigButton()) }
            else {
                Button { send() } label: { HStack(spacing: 10) { if work != nil { ProgressView().tint(.onWater) }; Text(work != nil ? "sending…" : problem != nil ? "try again" : action) } }
                    .buttonStyle(BigButton()).disabled(work != nil || copy?.problems.isEmpty != true || shots == nil)
            }
        }
        .column().padding(.vertical, 10).background(.paper)
    }
    private func note(_ words: String) -> some View { Label(words, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).fixedSize(horizontal: false, vertical: true) }

    private func send() {
        // Just what is on the page now, also when the last letter was typed a moment ago.
        isTyping = false
        let copy = SmallCopy(of: recipe, with: library.parcel, choice: choice, by: by, pictures: shots ?? [])
        guard copy.problems.isEmpty else { self.copy = copy; return }
        problem = nil
        work = Task {
            defer { work = nil }
            do {
                var new: MyLink
                if let link {
                    let stored = try await Links.client.store(copy, key: link.key, at: link.id)
                    new = link; new.revision = stored.revision; new.changed = .now
                } else {
                    guard let key = await library.newLinkKey(for: recipe.id) else { return }
                    let stored = try await Links.client.store(copy, key: key)
                    new = MyLink(id: stored.id, key: key, recipe: recipe.id, name: recipe.name, by: nil, choice: choice, revision: stored.revision)
                }
                new.recipe = recipe.id; new.name = recipe.name; new.by = copy.by; new.choice = choice
                await library.keep(new)
                withAnimation { done = new }
            } catch is CancellationError {} catch { withAnimation { problem = error as? LinkProblem ?? .broke } }
        }
    }

    // MARK: After

    private func finished(_ l: MyLink) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.changed == nil ? "here's your link" : "the link has your newest version").font(.serif(.title)).accessibilityAddTraits(.isHeader)
                    Text(Links.short(l.id)).font(.serif(.title3)).textSelection(.enabled)
                }
                .padding(18)
                RecipeShape(recipe: recipe).fill(.water).frame(height: 110)
            }
            .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
            VStack(alignment: .leading, spacing: 12) {
                ShareLink(item: Links.url(l.id)) { Text("share the link") }.buttonStyle(BigButton())
                FlowRow { Button(copied ? "copied" : "copy it") { UIPasteboard.general.url = Links.url(l.id); copied = true }; Link("see it on the web", destination: Links.url(l.id)) }.buttonStyle(ChipButton(rest: Theme.block))
            }
            Text(l.changed == nil ? "it's in settings, under “recipes you shared”. you can change or delete it there. only this device can do that, or another one with a complete copy of your \(Brand.name)." : "people who kept it before still have their own copy. they can look for the newer one.").foregroundStyle(.quiet)
        }
        .column().padding(.vertical, 12)
    }
}

// MARK: - The list in settings

struct SharedLinksScreen: View {
    @Environment(Library.self) private var library
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if library.links.isEmpty { EmptyState(title: "nothing shared yet", text: "open a recipe, choose share, and make a link.") }
                else { Text("anyone with a link can see its recipe. only you can change or delete it.").foregroundStyle(.quiet).padding(.bottom, 6) }
                ForEach(library.links) { SharedLinkCard(link: $0) }
                if !library.links.isEmpty { Text("the keys to these links are only on this device. they go along in a complete copy of everything, and in no other file.").font(.footnote).foregroundStyle(.quiet).padding(.top, 8) }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle("recipes you shared")
    }
}

private struct SharedLinkCard: View {
    let link: MyLink
    @Environment(Library.self) private var library
    @State private var copied = false
    @State private var updating: Recipe?
    @State private var isAsking = false
    @State private var work: Task<Void, Never>?
    @State private var problem: LinkProblem?

    var body: some View {
        let recipe = library.newest(link.recipe)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) { Text(link.name).font(.serif(.title3)).accessibilityAddTraits(.isHeader); LinkLine(link: link, recipe: recipe); if let by = link.by { Text("from “\(by)”").font(.subheadline).foregroundStyle(.quiet) } }
            if let problem {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(problem == .unsure ? "it may still be online." : "it's still online.") \(problem.words)", systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).fixedSize(horizontal: false, vertical: true)
                    // This phone can do nothing with it anymore.
                    if problem == .key { Button("take it off this list") { Task { await library.forget(link) } }.buttonStyle(ChipButton(rest: Theme.paper)) }
                }
            }
            FlowRow {
                Link("open", destination: Links.url(link.id))
                ShareLink("share", item: Links.url(link.id)).labelStyle(.titleOnly)
                Button(copied ? "copied" : "copy the link") { UIPasteboard.general.url = Links.url(link.id); copied = true }
                if let recipe { Button("update") { updating = recipe } }
                Button(work == nil ? "delete" : "deleting…") { isAsking = true }.disabled(work != nil).foregroundStyle(.alert)
            }
            .buttonStyle(ChipButton(rest: Theme.paper))
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
        .sheet(item: $updating) { r in NavigationStack { MakeLink(recipe: r, link: link).modifier(DoneButton()) }.tint(.ink) }
        .sheet(isPresented: $isAsking) { DeleteLinkQuestion(link: link) { delete() } }
    }

    private func delete() {
        problem = nil
        work = Task {
            defer { work = nil }
            do { try await Links.client.delete(link.id, key: link.key); if await library.forget(link) { withAnimation { library.notice = .init(text: "“\(link.name)” isn't online anymore", undo: []) } } }
            catch is CancellationError {} catch { withAnimation { problem = error as? LinkProblem ?? .broke } }
        }
    }
}

private struct DoneButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View { content.toolbar { ToolbarItem(placement: .confirmationAction) { Button("done") { dismiss() } } } }
}

private struct DeleteLinkQuestion: View {
    let link: MyLink, delete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var height = 300.0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("delete the link to “\(link.name)”?").font(.serif(.title2)).accessibilityAddTraits(.isHeader)
                    Text("the page goes away for everyone, and that can't be undone. copies that others kept stay with them. your recipe stays here.")
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) { answer("delete the link", .alert) { dismiss(); delete() }; answer("cancel", .ink) { dismiss() } }
            }
            .padding(20).padding(.top, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.ink).background(.paper).presentationBackground(Theme.paper)
        .presentationDetents([.height(height + 8), .large]).presentationDragIndicator(.visible)
    }
    private func answer(_ words: String, _ color: Color, act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(words).font(.headline).foregroundStyle(color).padding(.vertical, 8).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 52).background(Theme.block, in: .rect(cornerRadius: 16)).contentShape(.rect) }.buttonStyle(.plain)
    }
}
