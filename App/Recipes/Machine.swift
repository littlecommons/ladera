import Model
import Storage
import SwiftUI

extension Library {
    /// The person's own one, by its id or by the name a file gave it.
    func mine(_ link: Model.Link?) -> Brewer? { brewer(link?.id) ?? parcel.brewers.first { !$0.isArchived && $0.isSame(as: link) } }
    /// The same, or the one from the list of common machines when nobody here has it.
    func machine(for link: Model.Link?) -> Brewer? {
        guard let link else { return nil }
        return mine(link) ?? Preset.machines.lazy.compactMap { $0.item as? Brewer }.first { $0.isSame(as: link) }
    }
}

// MARK: - Get ready

/// What to have ready, one thing under the other. The words are large and the number behind them small.
struct ReadyRows: View {
    let lines: [ReadyLine]
    var setup = Setup()
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(lines) { l in
                HStack(spacing: 14) {
                    if !type.isAccessibilitySize { picture(l).frame(width: DrawingStyle.tile, height: DrawingStyle.tile).accessibilityHidden(true) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.text).font(.serif(.headline))
                        if let d = l.detail { Text(d).font(.footnote).foregroundStyle(.quiet) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
    @ViewBuilder private func picture(_ l: ReadyLine) -> some View {
        switch l.kind {
        case .heat: Image(systemName: "thermometer.medium").font(.title2)
        case .kettle: DrawingView(drawing: .kettle)
        case .basket: drawing(.basket, .basket)
        case .under: drawing(.under, .paper)
        case .top: drawing(.top, .mesh)
        case .note: Image(systemName: "hand.point.right").font(.title3)
        }
    }
    /// The shape of the thing itself, so a step-down basket or a honeycomb screen looks like one.
    private func drawing(_ p: PuckPart, _ plain: Drawing) -> some View {
        DrawingView(drawing: setup.parts(p).first.map { u in var a = Accessory(name: u.name, use: u.use); a.innerDiameter = u.innerDiameter; return Drawing.of(a) } ?? plain)
    }
}

/// Near the top of a recipe: what it was made on and what that asks for. Not there at all when a recipe doesn't say.
struct MadeForBlock: View {
    let recipe: Recipe
    let fit: () -> Void
    @Environment(Library.self) private var library
    var body: some View {
        if recipe.isParticular {
            let link = recipe.madeOn, machine = library.machine(for: link)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 18) {
                    if let link {
                        HStack(spacing: 14) {
                            if let machine { ThingPicture(item: machine, size: DrawingStyle.row) }
                            VStack(alignment: .leading, spacing: 1) { Text(tr("made for")).font(.footnote).foregroundStyle(.quiet); Text(tr("the \(link.name)")).font(.serif(.title3)) }
                        }
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    }
                    let lines = recipe.ready(on: machine)
                    if !lines.isEmpty { ReadyRows(lines: lines, setup: recipe.setup) }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                if recipe.method.weighsBeverage, link != nil { Button(tr("fit it to another machine"), systemImage: "arrow.left.arrow.right", action: fit).buttonStyle(ChipButton()) }
            }
        }
    }
}

/// Before a brew: what to have ready on the machine that is chosen now, and what isn't as it was where the recipe was made.
struct GetReady: View {
    @Binding var plan: BrewPlan
    @Environment(Library.self) private var library
    @State private var isFitting = false
    @State private var showsOther = false

    /// Only a recipe that names its machine can be on the wrong one.
    static func differences(_ plan: BrewPlan, in library: Library) -> [MachineDifference] {
        guard let r = plan.used, r.madeOn != nil, let b = library.brewer(plan.brewer), b.isMachine else { return [] }
        return r.differences(on: b, with: plan.setup, made: library.machine(for: r.madeOn))
    }

    var body: some View {
        let machine = library.brewer(plan.brewer), r = plan.used ?? Self.blank(plan)
        let wanted = r.isParticular || !plan.setup.accessories.allSatisfy { $0.part == nil } || machine?.heatLevels.isEmpty == false
        let lines = wanted ? r.ready(on: machine, with: plan.setup, temperature: plan.temperature) : [], told = Self.differences(plan, in: library)
        let doubt = plan.method.weighsBeverage ? plan.setup.doubt(dose: plan.dose) : nil
        if !lines.isEmpty {
            Block(tr("get ready")) {
                VStack(alignment: .leading, spacing: 8) {
                    ReadyRows(lines: lines, setup: plan.setup).padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                    if let doubt { Label(doubt, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).padding(.vertical, 4) }
                }
            }
        }
        if let made = r.madeOn, !told.isEmpty || r.hasMachineNotes && machine != nil && !r.notesHold(on: machine) {
            let isOther = machine?.isSame(as: made) == false
            Block(isOther ? tr("made for the \(made.name)") : tr("not quite as it was made")) {
                VStack(alignment: .leading, spacing: 10) {
                    if !told.isEmpty { DifferenceRows(lines: told).padding(18).frame(maxWidth: .infinity, alignment: .leading).block() }
                    if isOther, r.hasMachineNotes { Others(recipe: r, name: made.name, isOpen: $showsOther) }
                    if plan.method.weighsBeverage, machine != nil, plan.recipe != nil, r.setup.brewer?.id != plan.brewer || told.contains(where: { $0.basis == .calculated }) { Button(tr("fit it to what i have"), systemImage: "arrow.left.arrow.right") { isFitting = true }.buttonStyle(ChipButton()) }
                    Text(tr("you can brew it as it is, too. the recipe itself never changes.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
            .sheet(isPresented: $isFitting) {
                if let base = plan.recipe, let whole = plan.whole {
                    FitScreen(base: base, whole: whole, machine: plan.brewer, setup: plan.setup) { v in
                        var p = BrewPlan(recipe: base, variation: v, in: library); p.source = plan.source; p.following = plan.following; p.again = plan.again; p.coffee = plan.coffee; p.bag = plan.bag; p.container = plan.container
                        plan = p
                    }
                }
            }
        }
    }
    /// Without a recipe there can still be a machine to heat.
    private static func blank(_ plan: BrewPlan) -> Recipe { var r = Recipe(name: "", dose: plan.dose ?? 18); r.method = plan.method; r.temperature = plan.temperature; r.setup = plan.setup; return r }

    /// What was written for the other machine. Out of the way, and still there to read.
    private struct Others: View {
        let recipe: Recipe, name: String
        @Binding var isOpen: Bool
        var body: some View {
            let steps = recipe.steps.compactMap { s in s.machineNote.map { "\(s.name ?? RecipeWords.step(s)): \($0)" } }
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                    HStack(spacing: 6) { Text(tr("what it says for the \(name)")).multilineTextAlignment(.leading); Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(isOpen ? 180 : 0)) }.font(.subheadline).foregroundStyle(.quiet).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityValue(isOpen ? tr("open") : tr("closed"))
                if isOpen { ForEach(recipe.machineNotes + steps, id: \.self) { Text($0).font(.subheadline) } }
            }
        }
    }
}

/// Each thing says whether it is known, worked out or only a guess.
struct DifferenceRows: View {
    let lines: [MachineDifference]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(lines) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.text).font(.subheadline.weight(.medium))
                    if l.basis != .known { Text(l.basis == .guess ? tr("a guess") : tr("calculated")).font(.footnote).foregroundStyle(.quiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - In the editor

/// What only holds for one machine. One button until someone wants it.
struct MadeForEditor: View {
    @Binding var recipe: Recipe
    @Environment(Library.self) private var library
    @State private var isOpen = false
    @FocusState private var line: Int?

    var body: some View {
        let isShot = recipe.method.weighsBeverage, machine = library.machine(for: recipe.setup.brewer), name = recipe.madeOn?.name ?? (isShot ? tr("machine") : tr("brewer"))
        if isOpen || recipe.isParticular {
            Block(isShot ? tr("for its machine") : tr("for its brewer")) {
                VStack(alignment: .leading, spacing: 10) {
                    if isShot { PuckChoice(setup: $recipe.setup) }
                    if isShot, let levels = machine?.heatLevels, !levels.isEmpty {
                        ChipChoice(tr("how hot"), selection: $recipe.setup.heatLevel, options: [(nil, tr("nearest to the temperature"))] + levels.map { (Optional($0.name), "\($0.name), \(Say.number($0.celsius)) °C") }).padding(.vertical, 6)
                    }
                    if recipe.madeOn == nil { Text(tr("choose the \(isShot ? tr("machine") : tr("brewer")) above, and you can write down what to do on that one only.")).font(.footnote).foregroundStyle(.quiet) }
                    else { lines(name) }
                    if let was = recipe.madeFor, let now = recipe.setup.brewer, was.name != now.name { Button(tr("they hold on the \(now.name) too")) { withAnimation { recipe.madeFor = nil } }.buttonStyle(ChipButton(rest: Theme.block)) }
                }
            }
        } else {
            Button(isShot ? tr("basket, papers, and what to do on this machine") : tr("what to do on this brewer only"), systemImage: "plus") { withAnimation(.snappy) { isOpen = true } }.buttonStyle(ChipButton())
        }
    }

    private func lines(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("to do on the \(name), before the brew")).font(.subheadline).foregroundStyle(.quiet)
            ForEach(recipe.machineNotes.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    TextField("", text: Binding(get: { recipe.machineNotes.indices.contains(i) ? recipe.machineNotes[i] : "" }, set: { if recipe.machineNotes.indices.contains(i) { recipe.machineNotes[i] = $0 } }), prompt: Text(tr("such as: turn it up to three lights")).foregroundStyle(.quiet), axis: .vertical)
                        .font(.serif(.headline)).lineLimit(1...5).focused($line, equals: i).accessibilityLabel(tr("line \(i + 1)"))
                    Button(tr("remove"), systemImage: "minus.circle") { withAnimation(.snappy) { line = nil; recipe.machineNotes.remove(at: i) } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(minWidth: 44, minHeight: 44)
                }
                .padding(.leading, 18).padding(.trailing, 4).padding(.vertical, 6).block()
            }
            if recipe.machineNotes.last?.isEmpty != true { Button { withAnimation(.snappy) { recipe.machineNotes.append("") }; line = recipe.machineNotes.count - 1 } label: { Label(tr("something to do"), systemImage: "plus") }.buttonStyle(WaitingChip()) }
            Text(tr("shown before the brew on the \(name) only. a step can have its own, under “more”.")).font(.footnote).foregroundStyle(.quiet)
        }
    }
}

/// The basket, what lies under the coffee and what lies on top.
struct PuckChoice: View {
    @Binding var setup: Setup
    @Environment(Library.self) private var library
    @State private var adding: PuckPart?
    var body: some View {
        VStack(spacing: 8) { row(.basket, tr("basket")); row(.under, tr("under the coffee")); row(.top, tr("on top of the coffee")) }
            .sheet(isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) { [adding] in
                AddEquipment(only: .accessory, made: { id in if let a = library.accessory(id), let adding, a.part != nil { put(a, adding) } }, fits: { ($0 as? Accessory).map { a in adding == .basket ? a.use == .basket : a.part != nil && a.use != .basket } ?? false })
            }
    }
    private func put(_ a: Accessory, _ p: PuckPart) {
        guard (p == .basket) == (a.use == .basket) else { return }
        withAnimation(.snappy) { for u in setup.parts(p) { setup.takeOut(u) }; setup.put(a, p) }
    }
    private func row(_ p: PuckPart, _ name: String) -> some View {
        let now = setup.parts(p), mine = library.parcel.accessories.filter { a in !a.isArchived && (p == .basket ? a.use == .basket : a.part != nil && a.use != .basket) }
        return MenuField(name, value: now.isEmpty ? nil : now.map { u in [u.name, u.sizeWords].compactMap { $0 }.joined(separator: ", ") }.joined(separator: tr(" and "))) {
            ForEach(mine) { a in Button { put(a, p) } label: { if now.contains(where: { $0.id == a.id }) { Label(a.name, systemImage: "checkmark") } else { Text(a.name) } } }
            Divider()
            Button(tr("choose from the list"), systemImage: "plus") { adding = p }
            if !now.isEmpty { Button(p == .basket ? tr("not said") : tr("nothing")) { withAnimation(.snappy) { for u in now { setup.takeOut(u) } } } }
        }
    }
}

// MARK: - On another machine

/// Makes a variation for another machine or basket. What was made for the first one stays as it is.
struct FitScreen: View {
    let base: Recipe
    /// The recipe with the variation in it that is being brewed.
    let whole: Recipe
    let done: (Variation) -> Void
    @State private var machine: UUID?
    @State private var setup: Setup
    @State private var keepsDepth = true
    @State private var name = ""
    @State private var isAdding = false
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    init(base: Recipe, whole: Recipe, machine: UUID? = nil, setup: Setup? = nil, done: @escaping (Variation) -> Void) {
        self.base = base; self.whole = whole; self.done = done
        _machine = State(initialValue: machine); _setup = State(initialValue: setup ?? whole.setup)
    }

    var body: some View {
        let machines = library.parcel.brewers.filter { $0.isMachine && !$0.isArchived }, chosen = library.brewer(machine), made = library.machine(for: whole.madeOn)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 4) { Text(whole.name).font(.serif(.title2)); if let m = whole.madeOn { Text(tr("made for the \(m.name)")).foregroundStyle(.quiet) } }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.field, in: .rect(cornerRadius: 24))
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("which machine")).font(.subheadline).foregroundStyle(.quiet).accessibilityHidden(true)
                        FlowRow {
                            ForEach(machines) { m in Button(m.name) { withAnimation(.snappy) { choose(m) } }.buttonStyle(ChipButton(isOn: machine == m.id, rest: Theme.block)).accessibilityAddTraits(machine == m.id ? .isSelected : []) }
                            Button { isAdding = true } label: { Label(tr("another"), systemImage: "plus") }.buttonStyle(WaitingChip()).accessibilityLabel(tr("add a machine"))
                        }
                    }
                    if let chosen {
                        Block(tr("what's in the basket")) { PuckChoice(setup: $setup) }
                        let told = whole.differences(on: chosen, with: setup, made: made)
                        if !told.isEmpty { Block(tr("what's different here")) { DifferenceRows(lines: told).padding(18).frame(maxWidth: .infinity, alignment: .leading).block() } }
                        let new = whole.adapted(to: chosen, with: setup, made: made, keepsDepth: keepsDepth)
                        Block(tr("your version")) {
                            VStack(alignment: .leading, spacing: 10) {
                                if told.contains(where: { $0.basis == .calculated }) { SwitchBlock(tr("change the coffee so it lies as deep"), isOn: $keepsDepth) }
                                VStack(alignment: .leading, spacing: 14) { Text(RecipeWords.line(new.recipe)).font(.serif(.title3)); DifferenceRows(lines: new.lines) }.padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                                FactFields(fields: [.text(tr("name"), $name.orNothing)])
                                Text(tr("it's kept as a variation under “\(base.name)”, and you can change anything in it. the recipe stays as it is.")).font(.footnote).foregroundStyle(.quiet)
                            }
                        }
                    }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("fit it to a machine")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { save(made) }.disabled(chosen == nil) }
            }
            .sheet(isPresented: $isAdding) { AddEquipment(only: .machine) { id in if let b = library.brewer(id) { choose(b) } } }
        }
        .tint(.ink)
        .onAppear { if let chosen, name.isEmpty { setup = setup.fitted(to: chosen); name = title(chosen) } }
    }
    private func title(_ m: Brewer) -> String { m.isSame(as: whole.madeOn) ? setup.basket.map { tr("with \($0.name)") } ?? tr("with another basket") : tr("for the \(m.name)") }
    private func choose(_ m: Brewer) {
        let old = library.brewer(machine); if name.isEmpty || old.map(title) == name { name = title(m) }
        machine = m.id; setup = setup.fitted(to: m)
    }
    private func save(_ made: Brewer?) {
        guard let m = library.brewer(machine) else { return }
        var v = Variation(of: base); v.take(whole.adapted(to: m, with: setup, made: made, keepsDepth: keepsDepth).recipe, over: base)
        v.name = name.trimmingCharacters(in: .whitespaces); if v.name.isEmpty { v.name = title(m) }
        let new = v
        Task { if await library.save(new, saying: tr("“\(new.name)” is kept under “\(base.name)”")) { dismiss(); done(new) } }
    }
}
