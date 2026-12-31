import Exchange
import Model
import Storage
import SwiftUI
import UniformTypeIdentifiers

/// What a file would bring in. Nothing is saved until the button is touched, and it can be undone after.
struct ImportScreen: View {
    /// Nil until something was pasted or chosen.
    @State var data: Data?
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var plan: ImportPlan?
    @State private var copied = false
    @State private var isSaving = false
    @State private var isPicking = false
    @State private var trouble: String?

    /// Apple's own paste button gives the text without asking for permission each time.
    private var start: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("copy what an assistant wrote, all of its answer is fine, and paste it here. or choose a file from this app.").font(.serif(.title3))
            HStack(spacing: 12) {
                PasteButton(supportedContentTypes: [.json, .utf8PlainText, .plainText, .zip]) { providers in
                    Task {
                        for p in providers { if let d = await Self.load(p) { data = d; return } }
                        trouble = "there was nothing in it that this app can read."
                    }
                }
                .buttonBorderShape(.capsule).tint(.water).controlSize(.large)
                Button("choose a file") { isPicking = true }.buttonStyle(ChipButton(rest: Theme.block))
            }
            if let trouble { Text(trouble).foregroundStyle(.alert) }
            Block("don't have one yet?") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("copy these instructions, paste them to any assistant and tell it what you want. it answers in a way this app can read.").foregroundStyle(.quiet)
                    FlowRow { copy("for a coffee", .coffee); copy("for a recipe", .recipe); copy("for anything", .anything) }.buttonStyle(ChipButton(rest: Theme.block))
                }
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json, .zip, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let mine = url.startAccessingSecurityScopedResource(); defer { if mine { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url) { data = d } else { trouble = "that file couldn't be opened." }
        }
    }
    private func copy(_ words: String, _ task: AssistantGuide.Task) -> some View {
        Button(guide == task ? "copied" : words) { UIPasteboard.general.string = AssistantGuide.text(for: task, with: library.parcel); guide = task }
    }
    @State private var guide: AssistantGuide.Task?
    private static func load(_ p: NSItemProvider) async -> Data? {
        guard let type = [UTType.zip, .json, .utf8PlainText, .plainText].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { return nil }
        return await withCheckedContinuation { c in _ = p.loadDataRepresentation(for: type) { d, _ in c.resume(returning: d) } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let plan {
                        Text(headline(plan)).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                        ForEach(plan.issues, id: \.self) { IssueLine(issue: $0) }
                        if !plan.problems.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("if an assistant wrote this, it can fix it. copy the problems and paste them back to it.").foregroundStyle(.quiet)
                                Button(copied ? "copied" : "copy the problems") { UIPasteboard.general.string = plan.report; copied = true }.buttonStyle(ChipButton(rest: Theme.block))
                            }
                        }
                        ForEach(plan.entries.indices, id: \.self) { i in EntryView(entry: Binding(get: { self.plan!.entries[i] }, set: { self.plan!.entries[i] = $0 }), isOrphan: plan.isOrphan(plan.entries[i])) { r in withAnimation { self.plan?.choose(r, for: plan.entries[i].id) } } }
                    } else if data == nil { start } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
                }
                .column().padding(.vertical, 16)
            }
            .page().navigationTitle("import").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                if let plan, plan.canImport { let n = plan.entries.count { $0.choice != .skip && !plan.isOrphan($0) }; Button("import \(n) \(n == 1 ? "item" : "items")") { save(plan) }.buttonStyle(BigButton()).disabled(isSaving).column().padding(.vertical, 10).background(.paper) }
            }
        }
        .tint(.ink)
        .task(id: data) { guard let d = data else { return }; let now = library.parcel; plan = await Task.detached { Importer.plan(d, into: now) }.value }
    }

    private func headline(_ p: ImportPlan) -> String {
        if p.entries.isEmpty { return "nothing to import here" }
        if p.canImport { return "have a look before it's saved" }
        return p.entries.allSatisfy { $0.status == .identical } ? "you already have all of this" : "this can't be imported yet"
    }

    /// Goes to what was imported, when it is a single coffee, recipe or brew.
    private func open(_ changes: [Change]) {
        let new = changes.compactMap { c in if case .put(let kind, let id, _) = c, [.coffee, .recipe, .brew].contains(kind) { (kind, id) } else { nil } }
        if new.isEmpty, let v = changes.compactMap({ c in if case .put(.variation, let id, _) = c { library.variation(id) } else { nil } }).first { navigator.show(RecipesScreen.Place.variation(v.id), in: .recipes); return }
        guard new.count == 1, let (kind, id) = new.first else { return }
        switch kind { case .coffee: navigator.show(CoffeesScreen.Place.coffee(id), in: .coffees); case .recipe: navigator.show(RecipesScreen.Place.recipe(id), in: .recipes); default: navigator.show(BrewsScreen.Place.brew(id), in: .brews) }
    }

    private func save(_ p: ImportPlan) {
        isSaving = true
        Task {
            let chosen = p.entries.filter { $0.choice != .skip && !p.isOrphan($0) }
            if let changes = try? p.changes(), await library.apply(changes, saying: chosen.count == 1 ? "“\(chosen[0].title)” was imported" : "\(chosen.count) items were imported") { dismiss(); open(changes) }
            else { withAnimation { library.notice = .init(text: "that couldn't be imported. nothing was changed", undo: []) }; isSaving = false }
        }
    }
}

private struct IssueLine: View {
    let issue: Issue
    var body: some View {
        Label { Text((issue.place.isEmpty ? "" : "\(issue.place): ") + issue.text) } icon: { Image(systemName: issue.level == .problem ? "xmark.octagon.fill" : issue.level == .warning ? "exclamationmark.triangle" : "info.circle") }
            .font(.subheadline).foregroundStyle(issue.level == .problem ? Theme.alert : issue.level == .warning ? Theme.ink : Theme.quiet)
    }
}

private struct EntryView: View {
    @Binding var entry: ImportPlan.Entry
    /// Its recipe is left out, so it would say nothing.
    let isOrphan: Bool
    let choose: (Recipe) -> Void
    @Environment(Library.self) private var library
    @State private var showsNotes = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) { Text(entry.kind.rawValue).font(.footnote).foregroundStyle(.quiet); Text(entry.title).font(.serif(.title3)) }
                Spacer()
                Text(status).font(.footnote.weight(.semibold)).foregroundStyle(entry.status == .invalid ? Theme.alert : Theme.quiet)
            }
            preview
            if !entry.differences.isEmpty { Differences(rows: entry.differences, names: entry.kind == .variation && entry.status != .conflict ? ["recipe", "variation"] : [entry.status == .conflict ? "yours" : "before", entry.status == .conflict ? "this file" : "now"], isBare: true) }
            let serious = entry.issues.filter { $0.level != .note }, notes = entry.issues.filter { $0.level == .note }
            ForEach(serious, id: \.self) { IssueLine(issue: $0) }
            if !notes.isEmpty { Button(showsNotes ? "hide small changes" : "\(notes.count) small \(notes.count == 1 ? "change was" : "changes were") made to read it") { withAnimation { showsNotes.toggle() } }.font(.footnote).frame(minHeight: 44); if showsNotes { ForEach(notes, id: \.self) { IssueLine(issue: $0) } } }
            if entry.status == .needsRecipe {
                VStack(alignment: .leading, spacing: 8) {
                    Text("which recipe does it change?").font(.serif(.headline))
                    let some = entry.candidates.compactMap { library.recipe($0.id) }
                    FlowRow { ForEach(some) { r in Button(r.version > 1 ? "\(r.name), version \(r.version)" : r.name) { choose(r) }.buttonStyle(ChipButton(rest: Theme.paper)) } }
                    if some.isEmpty { Text("you have no recipe yet that it could belong to. import its recipe first.").font(.subheadline).foregroundStyle(.quiet) }
                }
            }
            if isOrphan, entry.choice != .skip { Text("it is left out too, because the recipe it changes is.").font(.subheadline).foregroundStyle(.quiet) }
            if entry.choices.count > 1 { FlowRow { ForEach(entry.choices, id: \.self) { c in Button(words(c)) { entry.choice = c }.buttonStyle(ChipButton(isOn: entry.choice == c, rest: Theme.paper)).accessibilityAddTraits(entry.choice == c ? .isSelected : []) } } }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
    }
    private var status: String { switch entry.status { case .new: "new"; case .identical: "you have it"; case .conflict: "different from yours"; case .invalid: "has problems"; case .needsRecipe: "which recipe?" } }
    private func words(_ c: ImportPlan.Choice) -> String { switch c { case .add: "add"; case .keepBoth: "keep both"; case .replace: "replace mine"; case .skip: "leave it out" } }

    @ViewBuilder private var preview: some View {
        if let r = entry.item as? Recipe {
            VStack(alignment: .leading, spacing: 8) {
                Text(RecipeWords.line(r)).font(.subheadline)
                RecipeShape(recipe: r).fill(.water).frame(height: 64).frame(maxWidth: .infinity).background(.paper).clipShape(.rect(cornerRadius: 14))
                if let c = r.changes { Text(c).font(.subheadline) }
                ForEach(r.plan(), id: \.step.id) { p in Text("\(p.knowsStart ? Say.clock(p.start) : "then")  \(RecipeWords.step(p.step))").font(.subheadline.monospacedDigit()) }
            }
        } else if let v = entry.item as? Variation {
            Text(["a variation of \(v.base.name)", v.coffee.map { "for \($0.name)" }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
        } else if let i = entry.item, [.grinder, .brewer, .accessory, .vessel, .water].contains(entry.kind) {
            let l = ThingWords.line(i); if !l.isEmpty { Text(l).font(.subheadline) }
        } else if let c = entry.item as? Coffee {
            Text([c.roaster, c.country, c.variety, c.process, c.bags.isEmpty ? nil : "\(c.bags.count) \(c.bags.count == 1 ? "bag" : "bags")", entry.pictures.isEmpty ? nil : "\(entry.pictures.count) \(entry.pictures.count == 1 ? "picture" : "pictures")"].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
        } else if let b = entry.item as? Brew {
            Text([Say.day(b.started), BrewWords.numbers(b), entry.hasRecording ? "with its graph" : "without a graph"].joined(separator: ", ")).font(.subheadline)
        }
    }
}
