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
    /// A link that was pasted instead of a file.
    @State private var link: String?
    @State private var copied = false
    /// Saving can take a while with many photos, and can be stopped.
    @State private var saving: Task<Void, Never>?
    @State private var progress: (done: Int, of: Int)?
    @State private var isPicking = false
    @State private var trouble: String?
    /// Purchases of one coffee become bags of it. Only for a file where each is a coffee of its own.
    @State private var joining = false
    private struct Reading: Equatable { var size: Int?; var joining: Bool }

    /// Apple's own paste button gives the text without asking for permission each time.
    private var start: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(tr("copy what an assistant wrote, all of its answer is fine, and paste it here. or choose a file: one from this app, or the zip from Beanconqueror.\(Links.isOn ? tr(" a link to a shared recipe can be pasted here too.") : "")")).font(.serif(.title3))
            HStack(spacing: 12) {
                PasteButton(supportedContentTypes: [.json, .utf8PlainText, .plainText, .zip] + (Links.isOn ? [.url] : [])) { providers in
                    Task {
                        for p in providers { if let d = await Self.load(p) { if d.count < 5000, let id = Links.id(in: String(decoding: d, as: UTF8.self)) { withAnimation { link = id } } else { data = d }; return } }
                        trouble = tr("there was nothing in it that this app can read.")
                    }
                }
                .buttonBorderShape(.capsule).tint(.water).controlSize(.large)
                Button(tr("choose a file")) { isPicking = true }.buttonStyle(ChipButton(rest: Theme.block))
            }
            if let trouble { Text(trouble).foregroundStyle(.alert) }
            Block(tr("don't have one yet?")) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("copy these instructions, paste them to any assistant and tell it what you want. it answers in a way this app can read.")).foregroundStyle(.quiet)
                    FlowRow { copy(tr("for a coffee"), .coffee); copy(tr("for a recipe"), .recipe); copy(tr("for anything"), .anything) }.buttonStyle(ChipButton(rest: Theme.block))
                }
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json, .zip, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let mine = url.startAccessingSecurityScopedResource(); defer { if mine { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url, options: .mappedIfSafe) { data = d } else { trouble = tr("that file couldn't be opened.") }
        }
    }
    private func copy(_ words: String, _ task: AssistantGuide.Task) -> some View {
        Button(guide == task ? tr("copied") : words) { UIPasteboard.general.string = AssistantGuide.text(for: task, with: library.parcel); guide = task }
    }
    @State private var guide: AssistantGuide.Task?
    private static func load(_ p: NSItemProvider) async -> Data? {
        if Links.isOn, p.canLoadObject(ofClass: URL.self), let u = await withCheckedContinuation({ (c: CheckedContinuation<URL?, Never>) in _ = p.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }), !u.isFileURL { return Data(u.absoluteString.utf8) }
        guard let type = [UTType.zip, .json, .utf8PlainText, .plainText].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { return nil }
        return await withCheckedContinuation { c in _ = p.loadDataRepresentation(for: type) { d, _ in c.resume(returning: d) } }
    }

    var body: some View { if let link { OpenLink(id: link) } else { file } }

    private var file: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let plan {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(headline(plan)).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                            if let origin = plan.origin { Text(tr("from \(origin). nothing changes there, and what you already have here stays as it is.")).foregroundStyle(.quiet) }
                        }
                        if plan.isPartial { Block(tr("graphs and photos")) { VStack(alignment: .leading, spacing: 12) {
                            Text(tr("they aren't in this file. Beanconqueror keeps them in its own folder. to bring them too:"))
                            Folder()
                            Text(tr("you can also do this later. what you bring now only gets its graphs and photos then.")).font(.subheadline).foregroundStyle(.quiet)
                        } } }
                        if plan.twins > 0 {
                            SwitchBlock(tr("put purchases of one coffee together"), isOn: $joining)
                            Text(tr("\(plan.twins == 1 ? tr("one coffee was") : tr("\(plan.twins) coffees were")) bought more than once. \(joining ? tr("each purchase is a bag of it now.") : tr("each purchase is a coffee of its own, as it was there."))")).font(.subheadline).foregroundStyle(.quiet).padding(.horizontal, 18)
                        }
                        if plan.origin == nil || !plan.canImport { ForEach(plan.issues, id: \.self) { IssueLine(issue: $0) } }
                        if !plan.problems.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(tr("if an assistant wrote this, it can fix it. copy the problems and paste them back to it.")).foregroundStyle(.quiet)
                                Button(copied ? tr("copied") : tr("copy the problems")) { UIPasteboard.general.string = plan.report; copied = true }.buttonStyle(ChipButton(rest: Theme.block))
                            }
                        }
                        if plan.entries.count > 10 {
                            ForEach(ItemKind.allCases.filter { k in plan.entries.contains { $0.kind == k } }, id: \.self) { kind in
                                Pile(kind: kind, plan: plan, set: { choose(kind, $0) }) { i in card(i, plan) }
                            }
                        } else { ForEach(plan.entries.indices, id: \.self) { i in card(i, plan) } }
                        if plan.origin != nil, plan.canImport, !plan.issues.isEmpty { Block(tr("good to know")) { VStack(alignment: .leading, spacing: 12) { ForEach(plan.issues, id: \.self) { IssueLine(issue: $0) } } } }
                        if !plan.links.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                SwitchBlock(tr("the keys to \(plan.links.count == 1 ? tr("a recipe") : tr("\(plan.links.count) recipes")) you shared"), isOn: Binding(get: { self.plan?.takesLinks ?? true }, set: { self.plan?.takesLinks = $0 }))
                                Text(tr("with them this device can change and delete the \(plan.links.count == 1 ? tr("link") : tr("links")) too. leave them out when the file isn't a copy of your own.")).font(.footnote).foregroundStyle(.quiet).padding(.horizontal, 18)
                            }
                        }
                    } else if data == nil { start } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
                }
                .column().padding(.vertical, 16)
            }
            .page().navigationTitle(tr("import")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(saving == nil ? tr("cancel") : tr("stop")) { if let saving { saving.cancel() } else { dismiss() } } } }
            .interactiveDismissDisabled(saving != nil)
            .safeAreaInset(edge: .bottom) {
                if let plan, plan.canImport { let n = plan.entries.count { $0.choice != .skip && !plan.isOrphan($0) }; Button(progress.map { tr("photo \($0.done + 1) of \($0.of)") } ?? (n == 0 ? tr("import") : tr("import \(n) \(n == 1 ? tr("item") : tr("items"))"))) { save(plan) }.buttonStyle(BigButton()).monospacedDigit().disabled(saving != nil).column().padding(.vertical, 10).background(.paper) }
            }
        }
        .tint(.ink)
        .task(id: Reading(size: data?.count, joining: joining)) { guard let d = data else { return }; let now = library.parcel, joins = joining, measured = await library.measured(), known = Set(library.links.map(\.id)); var new = await Task.detached { Importer.plan(d, into: now, joining: joins, measured: measured, links: known) }.value; if !Links.isOn { new.links = [] }; if !Task.isCancelled { plan = new } }
    }

    private func card(_ i: Int, _ plan: ImportPlan) -> some View {
        EntryView(entry: Binding(get: { self.plan!.entries[i] }, set: { self.plan!.entries[i] = $0 }), isOrphan: plan.isOrphan(plan.entries[i])) { r in withAnimation { self.plan?.choose(r, for: plan.entries[i].id) } }
    }
    /// All of one kind in or out. In means what was suggested for each at first.
    private func choose(_ kind: ItemKind, _ isIn: Bool) {
        for i in plan!.entries.indices where plan!.entries[i].kind == kind {
            let e = plan!.entries[i]
            plan!.entries[i].choice = isIn && (e.status == .new || e.status == .grows) ? .add : isIn && e.status == .conflict && plan!.origin == nil ? .keepBoth : .skip
        }
    }

    private func headline(_ p: ImportPlan) -> String {
        if p.entries.isEmpty { return tr("nothing to import here") }
        if p.canImport { return tr("have a look before it's saved") }
        return p.entries.allSatisfy { $0.status == .identical } ? tr("you already have all of this") : tr("this can't be imported yet")
    }

    /// Goes to what was imported, when it is a single coffee, recipe or brew.
    private func open(_ changes: [Change]) {
        let new = changes.compactMap { c in if case .put(let kind, let id, _) = c, [.coffee, .recipe, .brew].contains(kind) { (kind, id) } else { nil } }
        if new.isEmpty, let v = changes.compactMap({ c in if case .put(.variation, let id, _) = c { library.variation(id) } else { nil } }).first { navigator.show(RecipesScreen.Place.variation(v.id), in: .recipes); return }
        guard new.count == 1, let (kind, id) = new.first else { return }
        switch kind { case .coffee: navigator.show(CoffeesScreen.Place.coffee(id), in: .coffees); case .recipe: navigator.show(RecipesScreen.Place.recipe(id), in: .recipes); default: navigator.show(BrewsScreen.Place.brew(id), in: .brews) }
    }

    private func save(_ p: ImportPlan) {
        saving = Task {
            let chosen = p.entries.filter { $0.choice != .skip && !p.isOrphan($0) }
            if let changes = await library.bring(p, saying: chosen.isEmpty ? tr("the links are yours again") : chosen.count == 1 ? tr("“\(chosen[0].title)” was imported") : tr("\(chosen.count) items were imported"), progress: { progress = ($0, $1) }) { dismiss(); open(changes) }
            saving = nil; progress = nil
        }
    }
}

/// All items of one kind as one line, because a long history would be hundreds of cards. Open, it shows each.
private struct Pile<Card: View>: View {
    let kind: ItemKind
    let plan: ImportPlan
    let set: (Bool) -> Void
    @ViewBuilder let card: (Int) -> Card
    @State private var isOpen = false

    private var all: [Int] { plan.entries.indices.filter { plan.entries[$0].kind == kind } }
    private func count(_ status: ImportPlan.Status) -> Int { all.count { plan.entries[$0].status == status } }
    private var line: String {
        let n = all.count, taken = all.count { plan.entries[$0].choice != .skip }
        let parts = [count(.new) == n ? n == 1 ? tr("new") : tr("all new") : count(.new) > 0 ? tr("\(count(.new)) new") : nil, count(.grows) > 0 ? tr("\(count(.grows)) getting \(kind == .brew ? tr("a graph or pictures") : tr("pictures"))") : nil, count(.identical) == n ? n == 1 ? tr("you have it") : tr("you have all of them") : count(.identical) > 0 ? tr("\(count(.identical)) you have") : nil,
                     count(.conflict) > 0 ? tr("\(count(.conflict)) different from yours") : nil, count(.needsRecipe) > 0 ? tr("\(count(.needsRecipe)) need a recipe") : nil, count(.invalid) > 0 ? tr("\(count(.invalid)) with problems") : nil]
        return (parts.compactMap { $0 } + (taken < count(.new) + count(.grows) ? [taken == 0 ? tr("left out") : tr("\(taken) coming in")] : [])).joined(separator: ", ")
    }
    var body: some View {
        let some = all, taken = some.contains { plan.entries[$0].choice != .skip }, canChange = count(.new) + count(.grows) + count(.conflict) > 0
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Button { withAnimation { isOpen.toggle() } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(some.count)").font(.serif(.largeTitle)).monospacedDigit()
                        VStack(alignment: .leading, spacing: 2) { Text(kind.word(some.count)).font(.serif(.title3)); Text(line).font(.subheadline).foregroundStyle(count(.invalid) > 0 ? Theme.alert : Theme.quiet) }
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(isOpen ? 180 : 0)).foregroundStyle(.quiet).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityHint(isOpen ? tr("closes the list") : tr("shows each one"))
                if canChange, isOpen || !taken { Button(taken ? some.count == 1 ? tr("leave it out") : tr("leave them all out") : some.count == 1 ? tr("bring it in") : tr("bring them in")) { withAnimation { set(!taken) } }.buttonStyle(ChipButton(rest: Theme.paper)).accessibilityLabel(tr("\(taken ? tr("leave out") : tr("bring in")) the \(kind.word(some.count))")) }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
            if isOpen { LazyVStack(alignment: .leading, spacing: 12) { ForEach(some, id: \.self) { card($0) } }.padding(.leading, 14) }
        }
    }
}

/// How to get at another app's folder, in the words the Files app uses.
private struct Folder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array([tr("open the Files app and go to “On My iPhone” or “On My iPad”"), tr("hold down the folder “Beanconqueror” and choose “Compress”"), tr("come back here and choose the new “Beanconqueror.zip”")].enumerated()), id: \.offset) { n, line in
                HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(n + 1)").font(.serif(.title3)).foregroundStyle(.water); Text(line) }
            }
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
                VStack(alignment: .leading, spacing: 2) { Text(entry.kind.word()).font(.footnote).foregroundStyle(.quiet); Text(entry.title).font(.serif(.title3)) }
                Spacer()
                Text(status).font(.footnote.weight(.semibold)).foregroundStyle(entry.status == .invalid ? Theme.alert : Theme.quiet)
            }
            if entry.status == .grows { Text(gain).font(.subheadline) } else { preview }
            if !entry.differences.isEmpty { Differences(rows: entry.differences, names: entry.kind == .variation && entry.status != .conflict ? [tr("recipe"), tr("variation")] : [entry.status == .conflict ? tr("yours") : tr("before"), entry.status == .conflict ? tr("this file") : tr("now")], isBare: true) }
            let serious = entry.issues.filter { $0.level != .note }, notes = entry.issues.filter { $0.level == .note }
            ForEach(serious, id: \.self) { IssueLine(issue: $0) }
            if !notes.isEmpty { Button(showsNotes ? tr("hide small changes") : tr("\(notes.count) small \(notes.count == 1 ? tr("change was") : tr("changes were")) made to read it")) { withAnimation { showsNotes.toggle() } }.font(.footnote).frame(minHeight: 44); if showsNotes { ForEach(notes, id: \.self) { IssueLine(issue: $0) } } }
            if entry.status == .needsRecipe {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("which recipe does it change?")).font(.serif(.headline))
                    let some = entry.candidates.compactMap { library.recipe($0.id) }
                    FlowRow { ForEach(some) { r in Button(r.version > 1 ? tr("\(r.name), version \(r.version)") : r.name) { choose(r) }.buttonStyle(ChipButton(rest: Theme.paper)) } }
                    if some.isEmpty { Text(tr("you have no recipe yet that it could belong to. import its recipe first.")).font(.subheadline).foregroundStyle(.quiet) }
                }
            }
            if isOrphan, entry.choice != .skip { Text(tr("it is left out too, because the recipe it changes is.")).font(.subheadline).foregroundStyle(.quiet) }
            if entry.choices.count > 1 { FlowRow { ForEach(entry.choices, id: \.self) { c in Button(words(c)) { entry.choice = c }.buttonStyle(ChipButton(isOn: entry.choice == c, rest: Theme.paper)).accessibilityAddTraits(entry.choice == c ? .isSelected : []) } } }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
    }
    private var status: String { switch entry.status { case .new: tr("new"); case .identical: tr("you have it"); case .grows: tr("you have it, without this"); case .conflict: tr("different from yours"); case .invalid: tr("has problems"); case .needsRecipe: tr("which recipe?") } }
    private var gain: String {
        let n = entry.pictures.count, parts = [entry.hasRecording ? tr("its graph") : nil, n == 0 ? nil : n == 1 ? tr("its picture") : tr("its \(n) pictures")].compactMap { $0 }
        return tr("gets \(parts.joined(separator: tr(" and "))). everything else stays as you have it.")
    }
    private func words(_ c: ImportPlan.Choice) -> String { switch c { case .add: tr("add"); case .keepBoth: tr("keep both"); case .replace: tr("replace mine"); case .skip: tr("leave it out") } }

    @ViewBuilder private var preview: some View {
        if let r = entry.item as? Recipe {
            VStack(alignment: .leading, spacing: 8) {
                Text(RecipeWords.line(r)).font(.subheadline)
                RecipeShape(recipe: r).fill(.water).frame(height: 64).frame(maxWidth: .infinity).background(.paper).clipShape(.rect(cornerRadius: 14))
                if let c = r.changes { Text(c).font(.subheadline) }
                ForEach(r.plan(), id: \.step.id) { p in Text("\(p.knowsStart ? Say.clock(p.start) : tr("then"))  \(RecipeWords.step(p.step))").font(.subheadline.monospacedDigit()) }
            }
        } else if let v = entry.item as? Variation {
            Text([tr("a variation of \(v.base.name)"), v.coffee.map { tr("for \($0.name)") }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
        } else if let i = entry.item, [.grinder, .brewer, .accessory, .vessel, .water].contains(entry.kind) {
            let l = ThingWords.line(i); if !l.isEmpty { Text(l).font(.subheadline) }
        } else if let c = entry.item as? Coffee {
            Text([c.roaster, c.country, c.variety, c.process, c.bags.isEmpty ? nil : "\(c.bags.count) \(c.bags.count == 1 ? tr("bag") : tr("bags"))", entry.pictures.isEmpty ? nil : "\(entry.pictures.count) \(entry.pictures.count == 1 ? tr("picture") : tr("pictures"))"].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
        } else if let b = entry.item as? Brew {
            Text([Say.day(b.started), BrewWords.numbers(b), entry.hasRecording ? tr("with its graph") : tr("without a graph"), entry.pictures.isEmpty ? nil : "\(entry.pictures.count) \(entry.pictures.count == 1 ? tr("picture") : tr("pictures"))"].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
        }
    }
}
