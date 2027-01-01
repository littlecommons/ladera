import Brewing
import Exchange
import Model
import SwiftUI

/// First in the share page of a recipe or a brew: a link to it, or the one it already has.
struct LinkBlock: View {
    let shared: Shared
    @Environment(Library.self) private var library
    @State private var copied = false
    var body: some View {
        Block(tr("share it with a link")) {
            VStack(alignment: .leading, spacing: 12) {
                if let link = library.link(for: shared) {
                    LinkLine(link: link, now: library.behind(link))
                    ShareLink(item: Links.url(link.id)) { Text(tr("share the link")) }.buttonStyle(BigButton())
                    FlowRow {
                        Button(copied ? tr("copied") : tr("copy it")) { UIPasteboard.general.url = Links.url(link.id); copied = true }
                        NavigationLink(tr("update it")) { MakeLink(shared, link: link) }
                    }
                    .buttonStyle(ChipButton(rest: Theme.block))
                } else {
                    Text(shared.isBrew ? tr("anyone with the link can see how it went on the web, and brew it the same way with \(Brand.name). you'll see exactly what goes online first.") : tr("anyone with the link can see it on the web and keep a copy in \(Brand.name). you'll see exactly what goes online first.")).foregroundStyle(.quiet)
                    NavigationLink(tr("choose what goes along")) { MakeLink(shared) }.buttonStyle(BigButton())
                }
            }
        }
    }
}

/// The address of a link, and whether what it shows has changed since.
struct LinkLine: View {
    let link: MyLink
    /// The recipe or brew as it is today.
    let now: Shared?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Links.short(link.id)).font(.serif(.headline)).textSelection(.enabled)
            Text(link.changed.map { tr("updated \(Say.day($0))") } ?? tr("made \(Say.day(link.made))")).font(.subheadline).foregroundStyle(.quiet)
            if let now { if now.updated > (link.changed ?? link.made).addingTimeInterval(2) { Text(now.isBrew ? tr("your brew has changed since") : tr("your recipe has changed since")).font(.subheadline) } }
            else { Text(link.brew != nil ? tr("the brew isn't on this device anymore") : tr("the recipe isn't on this device anymore")).font(.subheadline) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Everything that goes online, before it does. Nothing is sent until the button at the bottom is touched.
struct MakeLink: View {
    let shared: Shared
    /// The link to change, or nil for a new one.
    @State var link: MyLink?
    @State private var choice: SmallCopy.Choice
    @State private var by: String
    @State private var shots: [SmallCopy.Shot]?
    @State private var recording: Recording?
    @State private var copy: SmallCopy?
    @State private var opened: SharedRecipe?
    @State private var work: Task<Void, Never>?
    @State private var problem: LinkProblem?
    @State private var done: MyLink?
    @State private var copied = false
    @FocusState private var isTyping: Bool
    @Environment(Library.self) private var library

    init(_ shared: Shared, link: MyLink? = nil) {
        self.shared = shared; _link = State(initialValue: link); _choice = State(initialValue: link?.choice ?? .init()); _by = State(initialValue: link?.by ?? "")
    }
    private struct Chosen: Equatable { var choice: SmallCopy.Choice, by: String, shots: Int? }

    var body: some View {
        ScrollView {
            if let done { finished(done) } else { choosing }
        }
        .page().background(Theme.paper.ignoresSafeArea()).navigationTitle(done != nil ? tr("it's online") : action).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
        .navigationBarBackButtonHidden(work != nil).interactiveDismissDisabled(work != nil)
        .safeAreaInset(edge: .bottom) { if done == nil { bottom } }
        .task { if shots == nil { if shared.isBrew { recording = await library.recording(shared.id) }; shots = await library.shots(of: shared) } }
        .task(id: Chosen(choice: choice, by: by, shots: shots?.count)) {
            // A brew without its lines would only be there for a moment.
            guard shots != nil || !shared.isBrew else { return }
            let make = copying(with: shots ?? [])
            let new = await Task.detached { let copy = make(); return (copy, copy.problems.isEmpty ? copy.asOpened : nil) }.value
            if !Task.isCancelled { copy = new.0; if copy?.problems.isEmpty == true { opened = new.1 } }
        }
    }

    /// The small copy of what is chosen now. The preview and what is sent are both made here.
    private func copying(with shots: [SmallCopy.Shot]) -> @Sendable () -> SmallCopy {
        let s = shared, rec = recording, p = library.parcel, c = choice, b = by
        return { switch s { case .recipe(let r): SmallCopy(of: r, with: p, choice: c, by: b, pictures: shots); case .brew(let x): SmallCopy(of: x, rec, with: p, choice: c, by: b, pictures: shots) } }
    }

    // MARK: Before

    private var choosing: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("this is what goes online")).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                Text(tr("anyone with the link can see it and keep a copy. nothing is sent before you touch “\(action)”.")).foregroundStyle(.quiet)
            }
            switches
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("who it's from")).font(.footnote).foregroundStyle(.quiet).accessibilityHidden(true)
                TextField("", text: $by, prompt: Text(tr("nobody. type a name if you want one")).foregroundStyle(.quiet)).font(.serif(.headline)).textContentType(nil).autocorrectionDisabled().submitLabel(.done).focused($isTyping).accessibilityLabel(tr("who it's from")).frame(minHeight: 32)
            }
            .padding(.horizontal, 18).padding(.vertical, 12).block().contentShape(.rect).onTapGesture { isTyping = true }
            if let opened {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("what people will see")).font(.serif(.title3)).accessibilityAddTraits(.isHeader)
                    if let by = copy?.by { Text(tr("“\(by)” shared this")).foregroundStyle(.quiet) }
                    SharedRecipeView(shared: opened) { choice.without.insert($0) }
                }
            } else if copy == nil || copy?.problems.isEmpty == true { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40) }
            Text((shared.isBrew ? tr("not in it: the date and time, the bag and its price, your scale and sensor, other brews, and your own notes on the coffee and equipment.") : tr("not in it: your brews and ratings, bags, prices and dates, and your own notes on the coffee and equipment.")) + tr(" a link that nobody opens for 12 months is deleted.")).font(.footnote).foregroundStyle(.quiet)
        }
        .column().padding(.vertical, 12)
        .disabled(work != nil)
    }

    private var brew: Brew? { if case .brew(let b) = shared { b } else { nil } }
    private var recipe: Recipe? { if case .recipe(let r) = shared { r } else { brew?.recipe } }

    private var switches: some View {
        let s = brew?.used ?? recipe?.setup ?? Setup(), things = [s.brewer?.name, s.grinder?.name, s.water?.name].compactMap { $0 } + s.accessories.map(\.name), coffee = brew?.coffee?.name ?? recipe?.coffee?.name
        let hasNotes = recipe.map { r in r.intent != nil || r.instructions != nil || !r.tags.isEmpty || !r.machineNotes.isEmpty || r.steps.contains { $0.note != nil || $0.machineNote != nil } } == true && (brew == nil || choice.recipe)
        let hasThings = !things.isEmpty || s.filter != nil || s.burrs != nil || s.speed != nil || s.slowFeeding != nil || recipe?.madeFor != nil, tasted = brew?.tasting.map { !$0.isEmpty } == true
        return Group {
            if coffee != nil || hasThings || hasNotes || shots?.isEmpty == false || brew?.recipe != nil || tasted || brew?.notes != nil {
                SwitchList {
                    if let r = brew?.recipe { row(tr("the recipe"), r.name, $choice.recipe) }
                    if let coffee { row(tr("the coffee"), coffee, $choice.coffee) }
                    if hasThings { row(tr("the equipment"), things.isEmpty ? tr("filter and settings") : things.joined(separator: ", "), $choice.equipment) }
                    if tasted { row(tr("how it tasted"), tr("your ratings and words"), $choice.tasting) }
                    if let shots, !shots.isEmpty { row(tr("pictures"), shots.count == 1 ? tr("one, of the \(tr(choice: shots[0].of.rawValue))") : tr("\(shots.count), only what is in the frame"), Binding(get: { choice.pictures && !shots.allSatisfy { choice.without.contains($0.id) } }, set: { choice.pictures = $0; if $0 { choice.without = [] } })) }
                    if hasNotes { row(brew == nil ? tr("notes") : tr("the recipe's notes"), tr("what it should taste like, tips and tags"), $choice.notes) }
                    if let n = brew?.notes { row(tr("your notes on this brew"), n, $choice.brewNotes) }
                }
            }
        }
    }
    private func row(_ name: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn.animation(.snappy)) { VStack(alignment: .leading, spacing: 2) { Text(name); Text(detail).font(.footnote).foregroundStyle(.quiet).lineLimit(2) } }.frame(minHeight: 58)
    }

    private var action: String { link == nil || problem == .gone ? tr("make a link") : tr("update the link") }
    private var bottom: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let words = copy?.problems.first { note(words + (words.hasSuffix(".") ? "" : (shared.isBrew ? tr(". change that in the brew first") : tr(". change that in the recipe first")))) }
            else if let problem { note(problem == .gone && link != nil ? tr("it isn't online anymore. you can make a new link, but the old one stays empty.") : problem.words) }
            if problem == .gone, let old = link { Button(tr("make a new link")) { problem = nil; link = nil; Task { await library.forget(old) } }.buttonStyle(BigButton()) }
            else {
                Button { send() } label: { HStack(spacing: 10) { if work != nil { ProgressView().tint(.onWater) }; Text(work != nil ? tr("sending…") : problem != nil ? tr("try again") : action) } }
                    .buttonStyle(BigButton()).disabled(work != nil || copy?.problems.isEmpty != true || shots == nil)
            }
        }
        .column().padding(.vertical, 10).background(.paper)
    }
    private func note(_ words: String) -> some View { Label(words, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).fixedSize(horizontal: false, vertical: true) }

    private func send() {
        // Just what is on the page now, also when the last letter was typed a moment ago.
        isTyping = false
        let copy = copying(with: shots ?? [])()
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
                    guard let key = await library.newLinkKey(for: shared.id) else { return }
                    let stored = try await Links.client.store(copy, key: key)
                    new = MyLink(id: stored.id, key: key, recipe: nil, name: shared.name, by: nil, choice: choice, revision: stored.revision)
                }
                if shared.isBrew { new.brew = shared.id } else { new.recipe = shared.id }; new.name = shared.name; new.by = copy.by; new.choice = choice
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
                    Text(l.changed == nil ? tr("here's your link") : tr("the link has your newest version")).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                    Text(Links.short(l.id)).font(.serif(.title3)).textSelection(.enabled)
                }
                .padding(18)
                Group { if let brew { BrewCurve(brew: brew) } else if let recipe { RecipeShape(recipe: recipe).fill(.water) } }.frame(height: 110)
            }
            .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 24))
            VStack(alignment: .leading, spacing: 12) {
                ShareLink(item: Links.url(l.id)) { Text(tr("share the link")) }.buttonStyle(BigButton())
                FlowRow { Button(copied ? tr("copied") : tr("copy it")) { UIPasteboard.general.url = Links.url(l.id); copied = true }; Link(tr("see it on the web"), destination: Links.url(l.id)) }.buttonStyle(ChipButton(rest: Theme.block))
            }
            Text(l.changed == nil ? tr("it's in settings, under “what you shared”. you can change or delete it there. only this device can do that, or another one with a complete copy of your \(Brand.name).") : tr("people who kept it before still have their own copy. they can look for the newer one.")).foregroundStyle(.quiet)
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
                if library.links.isEmpty { EmptyState(title: tr("nothing shared yet"), text: tr("open a recipe or a brew, choose share, and make a link.")) }
                else { Text(tr("anyone with a link can see what's behind it. only you can change or delete it.")).foregroundStyle(.quiet).padding(.bottom, 6) }
                ForEach(library.links) { SharedLinkCard(link: $0) }
                if !library.links.isEmpty { Text(tr("the keys to these links are only on this device. they go along in a complete copy of everything, and in no other file.")).font(.footnote).foregroundStyle(.quiet).padding(.top, 8) }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("what you shared"))
    }
}

private struct SharedLinkCard: View {
    let link: MyLink
    @Environment(Library.self) private var library
    @State private var copied = false
    @State private var isUpdating = false
    @State private var isAsking = false
    @State private var work: Task<Void, Never>?
    @State private var problem: LinkProblem?

    var body: some View {
        let now = library.behind(link)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) { Text(link.name).font(.serif(.title3)).accessibilityAddTraits(.isHeader); if link.brew != nil { Text(tr("a brew")).foregroundStyle(.quiet) }; LinkLine(link: link, now: now); if let by = link.by { Text(tr("from “\(by)”")).font(.subheadline).foregroundStyle(.quiet) } }
            if let problem {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(problem == .unsure ? tr("it may still be online.") : tr("it's still online.")) \(problem.words)", systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).fixedSize(horizontal: false, vertical: true)
                    // This phone can do nothing with it anymore.
                    if problem == .key { Button(tr("take it off this list")) { Task { await library.forget(link) } }.buttonStyle(ChipButton(rest: Theme.paper)) }
                }
            }
            FlowRow {
                Link(tr("open", "verb"), destination: Links.url(link.id))
                ShareLink(tr("share"), item: Links.url(link.id)).labelStyle(.titleOnly)
                Button(copied ? tr("copied") : tr("copy the link")) { UIPasteboard.general.url = Links.url(link.id); copied = true }
                if now != nil { Button(tr("update")) { isUpdating = true } }
                Button(work == nil ? tr("delete") : tr("deleting…")) { isAsking = true }.disabled(work != nil).foregroundStyle(.alert)
            }
            .buttonStyle(ChipButton(rest: Theme.paper))
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
        .sheet(isPresented: $isUpdating) { if let now { NavigationStack { MakeLink(now, link: link).modifier(DoneButton()) }.tint(.ink) } }
        .sheet(isPresented: $isAsking) { DeleteLinkQuestion(link: link) { delete() } }
    }

    private func delete() {
        problem = nil
        work = Task {
            defer { work = nil }
            do { try await Links.client.delete(link.id, key: link.key); if await library.forget(link) { withAnimation { library.notice = .init(text: tr("“\(link.name)” isn't online anymore"), undo: []) } } }
            catch is CancellationError {} catch { withAnimation { problem = error as? LinkProblem ?? .broke } }
        }
    }
}

private struct DoneButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View { content.toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("done")) { dismiss() } } } }
}

private struct DeleteLinkQuestion: View {
    let link: MyLink, delete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var height = 300.0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("delete the link to “\(link.name)”?")).font(.serif(.title2)).accessibilityAddTraits(.isHeader)
                    Text(tr("the page goes away for everyone, and that can't be undone. copies that others kept stay with them. your own stays here."))
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) { answer(tr("delete the link"), .alert) { dismiss(); delete() }; answer(tr("cancel"), .ink) { dismiss() } }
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
