import Brewing
import Model
import Storage
import SwiftUI

struct RecipeEditor: View {
    @State var recipe: Recipe
    let isNew: Bool
    var title: String?
    /// Takes the finished recipe instead of saving it, for a variation.
    var done: ((Recipe) -> Void)?
    @State private var movesVariations = true
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var original: Recipe?
    @State private var step: Step?
    @State private var isLeaving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    top
                    if done == nil { variations }
                    if recipe.parent != nil { Block(tr("what changes")) { VStack(alignment: .leading, spacing: 10) { FactFields(fields: [.long(tr("why"), $recipe.changes)]); if let old = library.recipe(recipe.parent?.id) { Differences(rows: Comparison.changes(from: old, to: recipe), names: [tr("before"), tr("now")]) } } } }
                    amounts
                    steps
                    EquipmentBlock(choices: SetupChoices(setup: $recipe.setup, grinder: part(\.grinder), brewer: part(\.brewer), water: part(\.water), library: library, isShot: recipe.method.weighsBeverage))
                    MadeForEditor(recipe: $recipe)
                    about
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(title ?? (isNew ? (recipe.parent == nil ? tr("new recipe") : tr("version \(recipe.version)")) : tr("correct recipe"))).navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { if recipe == original { dismiss() } else { isLeaving = true } } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { save() }.disabled(recipe.name.trimmingCharacters(in: .whitespaces).isEmpty || recipe.dose <= 0) }
            }
            .confirmationDialog(tr("leave without saving?"), isPresented: $isLeaving, titleVisibility: .visible) { Button(tr("don't save"), role: .destructive) { dismiss() }; Button(tr("keep editing"), role: .cancel) {} }
            .sheet(item: $step) { s in StepEditor(step: s, method: recipe.method, before: before(s), hands: hands, drain: drain, machine: recipe.madeOn?.name, isLast: recipe.steps.last?.id == s.id, isBeforePour: recipe.steps.firstIndex { $0.id == s.id }.flatMap { recipe.steps.indices.contains($0 + 1) ? recipe.steps[$0 + 1].kind == .pour : nil } ?? true) { new in if let new { if let i = recipe.steps.firstIndex(where: { $0.id == new.id }) { recipe.steps[i] = new } else { recipe.steps.append(new) } } else { recipe.steps.removeAll { $0.id == s.id } } } }
        }
        .tint(.ink)
        .interactiveDismissDisabled(recipe != original)
        .onAppear { if original == nil { original = recipe } }
    }

    private func save() {
        recipe.name = recipe.name.trimmingCharacters(in: .whitespaces)
        if let done { done(recipe); dismiss(); return }
        let new = recipe
        if isNew, movesVariations, let old = library.recipe(recipe.parent?.id), !following.isEmpty {
            let moved = following.map { $0.moved(from: old, to: new) }
            Task { if let first = try? Change.save(new), let rest = try? moved.map({ try Change.save($0) }), await library.apply([first] + rest, saying: tr("“\(new.name)”, version \(new.version), is in your recipes with its variations")) { dismiss() } }
            return
        }
        Task { if await library.save(recipe, saying: isNew ? tr("“\(recipe.name)”\(recipe.version > 1 ? tr(", version \(recipe.version),") : "") is in your recipes") : nil) { dismiss() } }
    }

    private var following: [Variation] { (isNew ? recipe.parent?.id : recipe.id).map { library.parcel.variations(of: $0).filter { !$0.isArchived } } ?? [] }
    /// What this change does to the variations under it, before it's saved.
    @ViewBuilder private var variations: some View {
        let all = following
        if !all.isEmpty {
            let names = all.prefix(4).map(\.title).joined(separator: ", ") + (all.count > 4 ? tr(" and \(all.count - 4) more") : "")
            VStack(alignment: .leading, spacing: 8) {
                if isNew {
                    SwitchBlock(tr("take its \(all.count == 1 ? tr("variation") : tr("\(all.count) variations")) along"), isOn: $movesVariations)
                    Text(movesVariations ? tr("\(names) will belong to this version and keep what is different about them.") : tr("\(names) will stay with the old version.")).font(.footnote).foregroundStyle(.quiet)
                } else { Text(tr("\(names) \(all.count == 1 ? tr("follows") : tr("follow")) this recipe. what you change here changes there too, except where \(all.count == 1 ? tr("it says") : tr("they say")) something else. brews that are done stay as they are.")).font(.footnote).foregroundStyle(.quiet) }
            }
        }
    }

    /// The name over the recipe's own hill, with the kind on the water.
    private var top: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeadlineField(tr("name"), text: $recipe.name, style: .title).padding(.horizontal, 18).padding(.top, 12)
            RecipeShape(recipe: recipe).fill(.water).frame(height: 92).padding(.top, 12).animation(.snappy, value: recipe.steps).accessibilityHidden(true)
            KindBand(kind: recipe.brewKind) { recipe.become($0) }
        }
        .block()
    }

    private var amounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            DialRow { isLarge in
                NumberDial(name: tr("coffee"), unit: "g", value: Binding(get: { recipe.dose }, set: { recipe.dose = $0 ?? 0 }), step: 0.5, tone: .soft, isWide: isLarge)
                if recipe.method.weighsBeverage { NumberDial(name: tr("cup"), unit: "g", value: $recipe.yield, step: 1, usual: Recipe.starter(recipe.method).yield, tone: .water, isWide: isLarge) }
                else { NumberDial(name: tr("water"), unit: "g", value: $recipe.water, step: 5, usual: Recipe.starter(recipe.method).water, tone: .water, isWide: isLarge) }
            }
            if let out = recipe.output, recipe.stepsFitKind, let poured = recipe.steps.compactMap(\.target).last, poured > 0, abs(poured - out) > 1 {
                Button(tr("fit the steps to \(Say.number(out)) g")) { withAnimation { var x = recipe; if x.method.weighsBeverage { x.yield = poured } else { x.water = poured }; recipe = x.scaled(to: out) } }.buttonStyle(ChipButton(isOn: true)).padding(.vertical, 4)
            }
            DialRow { isLarge in
                NumberDial(name: tr("ratio, 1 to"), unit: "", value: Binding(get: { recipe.ratio.map { ($0 * 100).rounded() / 100 } }, set: { if let r = $0, r >= 1, r <= 40, let out = recipe.poured(forRatio: r) { recipe = recipe.scaled(to: out.rounded()) } }), step: 0.5, isWide: isLarge)
                NumberDial(name: tr("temperature"), unit: "°C", value: $recipe.temperature, step: 1, usual: Recipe.starter(recipe.method).temperature, isWide: isLarge)
            }
            besides
            GrindDial(grind: $recipe.setup.grind, note: recipe.setup.grinder.map { tr("on \($0.name)") })
        }
    }

    /// Ice and water that never run through the coffee. Out of the way until a recipe has them.
    @ViewBuilder private var besides: some View {
        if !recipe.method.weighsBeverage {
            if recipe.ice != nil || recipe.addedWater != nil {
                DialRow { isLarge in
                    if recipe.ice != nil { NumberDial(name: tr("ice in the server"), unit: "g", value: $recipe.ice, step: 5, usual: 100, isWide: isLarge || recipe.addedWater == nil) }
                    if recipe.addedWater != nil { NumberDial(name: tr("water added after"), unit: "g", value: $recipe.addedWater, step: 5, usual: 50, isWide: isLarge || recipe.ice == nil) }
                }
                if recipe.besides > 0, let through = recipe.pouredRatio { Text(tr("the ratio counts all of it. only 1:\(Say.number(through)) runs through the coffee.")).font(.footnote).foregroundStyle(.quiet) }
            }
            FlowRow {
                if recipe.ice == nil { Button(tr("brew it on ice"), systemImage: "plus") { withAnimation { recipe.ice = 100 } } } else { Button(tr("no ice"), systemImage: "minus") { withAnimation { recipe.ice = nil } } }
                if recipe.addedWater == nil { Button(tr("add water after"), systemImage: "plus") { withAnimation { recipe.addedWater = 50 } } } else { Button(tr("no water after"), systemImage: "minus") { withAnimation { recipe.addedWater = nil } } }
            }
            .buttonStyle(ChipButton(rest: Theme.block)).padding(.vertical, 2)
        }
    }

    /// What this brewer can do besides being poured into. A recipe keeps a step it has, whatever it is made on.
    private var drain: Brewer.Drain? { library.drain(for: recipe.setup.brewer) }
    private var hands: [Step.Action] { recipe.hands(on: drain) }

    /// Grams poured when this step begins. A new one comes last.
    private func before(_ s: Step) -> Double { recipe.plan().first { $0.step.id == s.id }?.from ?? recipe.steps.compactMap(\.target).last ?? 0 }

    private var steps: some View {
        Block(tr("steps")) {
            VStack(spacing: 8) {
                if !recipe.stepsFitKind {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("these steps are for another kind of brew.")).font(.serif(.headline))
                        Button(tr("start with plain \(recipe.brewKind.words) steps")) { withAnimation(.snappy) { recipe.startOver() } }.buttonStyle(ChipButton(isOn: true))
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading).block(.soft)
                }
                let plan = recipe.plan(), whole = max(plan.map(\.to).max() ?? 0, 1)
                ForEach(plan, id: \.step.id) { p in
                    HStack(spacing: 0) {
                        Button { step = p.step } label: { StepLine(planned: p, whole: whole).contentShape(.rect) }.buttonStyle(.plain).accessibilityHint(tr("opens the step")).environment(\.brewerDrain, drain).environment(\.machineName, recipe.madeOn?.name)
                        Menu(tr("move or remove"), systemImage: "line.3.horizontal") {
                            Button(tr("move up"), systemImage: "arrow.up") { move(p.step.id, -1) }.disabled(p.step.id == recipe.steps.first?.id)
                            Button(tr("move down"), systemImage: "arrow.down") { move(p.step.id, 1) }.disabled(p.step.id == recipe.steps.last?.id)
                            Button(tr("remove"), systemImage: "trash", role: .destructive) { withAnimation { recipe.steps.removeAll { $0.id == p.step.id } } }
                        }
                        .labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
                    }
                    .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 10).block()
                }
                ForEach(recipe.problems().filter { $0 != tr("it needs a name") }, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.alert).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8) }
            }
        } trailing: {
            Menu(tr("add"), systemImage: "plus") {
                if recipe.method.weighsBeverage { Button(tr("a stage")) { var s = Step(.stage, name: "", duration: 8); s.pressure = .constant(6); step = s } }
                else {
                    Button(tr("pour")) { var s = Step(.pour); s.target = recipe.water; s.flow = FlowTarget(5); step = s }
                    Button(tr("wait")) { step = Step(.wait, duration: 10) }
                    Button(tr("swirl or stir")) { var s = Step(.handsOn, duration: 5); s.action = .swirl; s.strength = .gentle; step = s }
                    ForEach(hands.filter { $0.movesValve || $0 == .press }, id: \.self) { a in Button(a.words(on: drain)) { var s = Step(.handsOn, duration: a == .press ? 30 : 3); s.action = a; step = s } }
                    Button(tr("let it drain", "kind")) { step = Step(.drawdown) }
                }
            }
            .frame(minHeight: 44)
        }
    }
    private func move(_ id: UUID, _ by: Int) {
        guard let i = recipe.steps.firstIndex(where: { $0.id == id }), recipe.steps.indices.contains(i + by) else { return }
        withAnimation { recipe.steps.swapAt(i, i + by) }
    }

    /// The link holds the choice. The fields write it together with its name.
    private func part(_ key: WritableKeyPath<Setup, Model.Link?>) -> Binding<UUID?> { Binding(get: { recipe.setup[keyPath: key]?.id }, set: { if $0 == nil { recipe.setup[keyPath: key] = nil } }) }

    private var about: some View {
        Block(tr("about it")) {
            VStack(alignment: .leading, spacing: 10) {
                MenuField(tr("for the coffee"), value: recipe.coffee?.name ?? tr("any coffee")) {
                    Button(tr("any coffee")) { recipe.coffee = nil }
                    ForEach(library.parcel.coffees.filter { !$0.isArchived }) { c in Button(c.name) { recipe.coffee = Link(id: c.id, name: c.name) } }
                }
                FactFields(fields: [.long(tr("what it should taste like"), $recipe.intent), .long(tr("notes"), $recipe.instructions), .span(tr("total time"), "s", $recipe.time), .text(tr("credit"), $recipe.source.credit), .text(tr("link"), $recipe.source.link), .words(tr("tags"), $recipe.tags)])
                ChipChoice(tr("from", "source"), selection: $recipe.source.kind, options: [(.personal, tr("you")), (.roaster, tr("the roaster")), (.community, tr("someone else")), (.ai, tr("an assistant")), (.adaptation, tr("adapted"))]).padding(.vertical, 6)
                SwitchBlock(tr("i brewed it and approve it"), isOn: $recipe.validated) {
                    TextField("", text: Binding(get: { recipe.validationNote ?? "" }, set: { recipe.validationNote = $0.isEmpty ? nil : $0 }), prompt: Text(tr("why it's good")).foregroundStyle(.quiet), axis: .vertical).lineLimit(1...8).accessibilityLabel(tr("why it's good")).padding(.bottom, 8)
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// How the brewer of the recipe on screen lets go of its water, for the words of its steps.
    @Entry var brewerDrain: Brewer.Drain?
    /// The machine the recipe on screen was made for, for what is only said about that one.
    @Entry var machineName: String?
}

/// One step: how full it is afterwards, what happens, and when.
struct StepLine: View {
    let planned: PlannedStep
    /// Grams when everything is done.
    let whole: Double
    /// In the editor long instructions are cut, because touching a step shows them.
    var isShort = true
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.brewerDrain) private var drain
    @Environment(\.machineName) private var machine
    var body: some View {
        let title = RecipeWords.step(planned.step, on: drain)
        // The name somebody gave a swirl or a drawdown, where the whole step is shown and the name says more.
        let named = isShort || ![.handsOn, .drawdown].contains(planned.step.kind) ? nil : planned.step.name.flatMap { title.localizedStandardContains($0) || [tr("drawdown"), tr("drain")].contains($0.lowercased()) ? nil : $0 }
        let more = [named, RecipeWords.details(planned, on: machine)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        HStack(spacing: 14) {
            if !type.isAccessibilitySize { StepGlass(step: planned.step, level: planned.step.kind == .drawdown ? 0 : planned.to / whole) }
            VStack(alignment: .leading, spacing: 2) {
                if type.isAccessibilitySize, planned.knowsStart { Text(Say.clock(planned.start)).font(.serif(.body)).foregroundStyle(.quiet) }
                Text(title).font(.serif(.headline))
                if !more.isEmpty { Text(more).font(.footnote).foregroundStyle(.quiet).lineLimit(isShort ? 3 : nil) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if !type.isAccessibilitySize, planned.knowsStart { Text(Say.clock(planned.start)).font(.serif(.title3)) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A glass seen from the side, as full as it is after the step.
struct StepGlass: View {
    let step: Step
    let level: Double
    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.paper
            Rectangle().fill(.water).frame(height: 46 * min(max(level, 0), 1))
        }
        .frame(width: 38, height: 46)
        .overlay {
            switch step.kind {
            case .handsOn where step.action?.movesValve == true: glyph(ValveShape(turn: step.action == .openValve ? 0 : 1)).padding(.vertical, 5).padding(.horizontal, 9)
            case .handsOn where step.action == .press: glyph(PlungerShape(down: 0.35)).padding(8)
            case .handsOn: Swirl(loops: 2, isStir: step.action == .stir).stroke(Theme.block, style: StrokeStyle(lineWidth: 5, lineCap: .round)).overlay { Swirl(loops: 2, isStir: step.action == .stir).stroke(Theme.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round)) }.padding(7)
            case .drawdown: Image(systemName: "arrow.down").font(.body.weight(.semibold)).foregroundStyle(.water)
            default: EmptyView()
            }
        }
        .clipShape(.rect(topLeadingRadius: 6, bottomLeadingRadius: 13, bottomTrailingRadius: 13, topTrailingRadius: 6))
        .accessibilityHidden(true)
    }
    /// A thin line with a light edge, so it can be seen on water and above it.
    private func glyph(_ s: some Shape) -> some View { ZStack { s.stroke(Theme.block, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)); s.stroke(Theme.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)) } }
}

/// One step. Only the fields that kind of step has are there.
struct StepEditor: View {
    @State var step: Step
    let method: BrewMethod
    /// Grams poured before this step.
    var before = 0.0
    var hands: [Step.Action] = [.swirl, .stir, .tap, .other]
    var drain: Brewer.Drain?
    /// The machine the recipe is made for. A step can say something that only holds there.
    var machine: String?
    /// Nothing comes after it. Then a stage goes on to its weight.
    var isLast = false
    /// A pour comes next, or nobody knows yet. Only then can pouring end a wait.
    var isBeforePour = true
    let done: (Step?) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ChipChoice(tr("what happens"), selection: $step.kind.animation(.snappy), options: (method.weighsBeverage ? [(.stage, tr("stage"))] : []) + [(.pour, tr("pour", "kind")), (.wait, tr("wait", "kind")), (.handsOn, hands.contains { $0.movesValve || $0 == .press } ? tr("something by hand") : tr("swirl or stir")), (.drawdown, tr("let it drain", "kind"))])
                    if step.kind == .stage { EndingsEditor(step: $step, before: before, isLast: isLast) } else if step.kind == .wait { WaitEditor(step: $step, isBeforePour: isBeforePour) } else if step.kind != .drawdown { dials }
                    if step.kind == .handsOn { what }
                    if step.kind == .stage { CurveEditor(title: tr("pressure"), unit: "bar", curve: $step.pressure); CurveEditor(title: tr("flow in the cup"), unit: "g/s", curve: $step.flowCurve) }
                    if step.kind == .pour || step.kind == .handsOn { goesOn }
                    Block(tr("more")) { FactFields(fields: more) }
                    Button(tr("remove this step"), role: .destructive) { done(nil); dismiss() }.foregroundStyle(.alert).frame(maxWidth: .infinity, minHeight: 44)
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("step")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("done")) { if step.name?.isEmpty == true { step.name = nil }; done(step); dismiss() } } }
        }
        .tint(.ink)
    }

    private var flow: Binding<Double?> { Binding(get: { step.flow?.target }, set: { v in step.flow = v.map { FlowTarget($0, range: step.flow?.range) } }) }

    /// The number this kind of step is about comes first and largest.
    private var dials: some View {
        VStack(spacing: 8) {
            if step.kind == .pour { NumberDial(name: tr("pour to a total of"), unit: "g", value: $step.target, step: 5, usual: before + 50, tone: .water, isMain: true) }
            else { NumberDial(name: tr("lasts"), unit: "s", value: $step.duration, step: 1, usual: 10, isMain: true) }
            if step.kind == .pour {
                DialRow { isLarge in
                    NumberDial(name: tr("which adds"), unit: "g", value: Binding(get: { step.target.map { $0 - before } }, set: { step.target = $0.map { $0 + before } }), step: 5, usual: 50, isWide: isLarge)
                    NumberDial(name: tr("flow"), unit: "g/s", value: flow, step: 0.5, usual: 5, isWide: isLarge)
                }
            }
        }
    }

    private var what: some View {
        VStack(alignment: .leading, spacing: 18) {
            ChipChoice(tr("what"), selection: Binding(get: { step.action ?? .swirl }, set: { step.action = $0 }), options: hands.map { ($0, $0.words(on: drain)) })
            if step.action == nil || step.action == .swirl || step.action == .stir { ChipChoice(tr("how strong"), selection: $step.strength, options: Step.Strength.allCases.map { (Step.Strength?.some($0), tr(choice: $0.rawValue)) } + [(nil, tr("not set"))]) }
            Text(tr("the scale is ignored during this step, because a hand is on the brewer.")).font(.footnote).foregroundStyle(.quiet)
        }
    }

    private var goesOn: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChipChoice(tr("goes on"), selection: $step.advance, options: [(nil, tr("by itself")), (.time, tr("after its time")), (.weight, tr("at its weight"))] + [(.manual, tr("when i tap"))])
        }
    }

    private var more: [FactFields.Field] {
        var f: [FactFields.Field] = [.text(tr("name"), $step.name), .number(tr("starts at"), "s", $step.start)]
        if step.kind == .pour {
            f += [.number(tr("lasts"), "s", $step.duration), .number(tr("water at, if not as usual"), "°C", $step.temperature), .span(tr("height"), "cm", $step.height)]
            if step.flow != nil { f.append(.span(tr("flow that's still right"), "g/s", Binding(get: { step.flow?.range }, set: { step.flow?.range = $0 }))) }
            f.append(.long(tr("how to pour"), $step.style))
        }
        if step.kind == .stage, step.endings.first?.when != .time { f.append(.number(tr("usually lasts"), "s", $step.duration)) }
        if step.kind == .stage { f.append(.long(tr("what to do with the lever"), $step.lever)) }
        return f + [.long(tr("note"), $step.note)] + (machine != nil || step.machineNote != nil ? [.long(tr("only on the \(machine ?? tr("machine it's made for"))"), $step.machineNote)] : [])
    }
}

/// What ends a stage: one thing first, a time in case it never comes, and one more when someone wants it.
/// The sentence above it is the one the recipe, the brew screen and the files use.
private struct EndingsEditor: View {
    @Binding var step: Step
    /// Grams in the cup when the stage begins.
    let before: Double, isLast: Bool
    @State private var list: [Ending]
    /// A number that is being typed may be empty for a moment. Only whole endings go into the recipe.
    init(step: Binding<Step>, before: Double, isLast: Bool) { _step = step; self.before = before; self.isLast = isLast; _list = State(initialValue: step.wrappedValue.endings) }

    private var main: Ending.When? { list.first?.when }
    var body: some View {
        Block(tr("how it ends")) {
            VStack(alignment: .leading, spacing: 18) {
                Text(step.endingWords(isLast: isLast)).font(.serif(.title2)).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                ChipChoice(tr("when"), selection: Binding(get: { main }, set: choose), options: [(.time, tr("after a time")), (.weight, tr("at a weight")), (.pressureOver, tr("over a pressure")), (.pressureUnder, tr("under a pressure")), (.firstDrip, tr("at the first drops")), (.flowOver, tr("over a flow")), (.flowUnder, tr("under a flow")), (nil, tr("when i tap"))])
                if let first = list.first, first.when.hasValue { dial(first.when, isMain: true) }
                if list.contains(where: { $0.when == .flowOver || $0.when == .flowUnder }) { Text(tr("flow into the cup, from two seconds after the first drops. it has to stay there for a second, so the step ends a little after it.")).font(.footnote).foregroundStyle(.quiet) }
                if let main, main != .time { VStack(alignment: .leading, spacing: 8) { dial(.time); Text(isLast && has(.weight) ? tr("the last stage goes on to its weight. after this it says that it takes longer than planned.") : tr("if it hasn't come by then, the next stage begins all the same.")).font(.footnote).foregroundStyle(.quiet) } }
                if main != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("or sooner")).font(.subheadline).foregroundStyle(.quiet).accessibilityHidden(true)
                        FlowRow { ForEach(others, id: \.self) { w in Button(name(w)) { withAnimation(.snappy) { toggle(w) } }.buttonStyle(ChipButton(isOn: has(w), rest: Theme.block)).disabled(!has(w) && list.count >= Ending.most).accessibilityAddTraits(has(w) ? .isSelected : []) } }
                        ForEach(others.filter { has($0) && $0.hasValue }, id: \.self) { dial($0) }
                    }
                    .accessibilityElement(children: .contain).accessibilityLabel(tr("or sooner"))
                }
            }
        }
        .onChange(of: list) { step.end(when: list.filter { !$0.when.hasValue || $0.value != nil }) }
    }

    private var others: [Ending.When] { [.weight, .pressureOver, .pressureUnder, .firstDrip, .flowOver, .flowUnder].filter { $0 != main } }
    private func has(_ w: Ending.When) -> Bool { list.contains { $0.when == w } }
    private func name(_ w: Ending.When) -> String { switch w { case .time: tr("after a time"); case .weight: tr("at a weight"); case .pressureOver: tr("over a pressure"); case .pressureUnder: tr("under a pressure"); case .firstDrip: tr("at the first drops"); case .flowOver: tr("over a flow"); case .flowUnder: tr("under a flow"); case .pour: tr("when i pour") } }
    private func usual(_ w: Ending.When) -> Double? {
        switch w {
        case .time: step.limit ?? 10
        case .weight: step.target ?? before + 10
        case .pressureOver: step.pressure?.points.last?.value ?? 6
        case .pressureUnder: 4
        case .flowOver: step.flowCurve?.points.last?.value ?? 2
        case .flowUnder: 1
        case .firstDrip, .pour: nil
        }
    }
    private func choose(_ w: Ending.When?) {
        guard let w else { list = []; return }
        let old = list.first { $0.when == w } ?? Ending(w, usual(w)), time = list.first { $0.when == .time } ?? Ending(.time, usual(.time))
        // The one that was first makes room. The time stays, for when the new one never comes.
        list = [old] + (w == .time ? [] : [time]) + list.dropFirst().filter { $0.when != w && $0.when != .time }.prefix(1)
    }
    private func toggle(_ w: Ending.When) {
        if let i = list.firstIndex(where: { $0.when == w }) { list.remove(at: i); return }
        // The time is said last, as in the sentence.
        let e = Ending(w, usual(w)); if main != .time, let i = list.firstIndex(where: { $0.when == .time }) { list.insert(e, at: i) } else { list.append(e) }
    }
    private func dial(_ w: Ending.When, isMain: Bool = false) -> some View {
        let words = switch w { case .time: isMain ? tr("after") : isLast && has(.weight) ? tr("should take at most") : tr("at the latest after"); case .weight: tr("in the cup, all together"); case .pressureOver, .flowOver: tr("over"); case .pressureUnder, .flowUnder: tr("under"); case .firstDrip, .pour: "" }
        return NumberDial(name: words, unit: w == .time ? "s" : w == .weight ? "g" : w.needsPressure ? "bar" : "g/s", value: Binding(get: { list.first { $0.when == w }?.value }, set: { v in if let i = list.firstIndex(where: { $0.when == w }) { list[i].value = v } else { list.append(Ending(w, v)) } }),
                          step: w.needsPressure ? 0.5 : w == .flowOver || w == .flowUnder ? 0.2 : 1, usual: usual(w), tone: isMain ? .water : .plain, isWide: true, isMain: isMain)
    }
}

/// What ends a wait. Most go by the recipe's clock, so the pours stay on time. Some coffee has to stand for as long as it says,
/// and some people watch the bed and pour when they see it.
private struct WaitEditor: View {
    @Binding var step: Step
    let isBeforePour: Bool
    private enum Way: Hashable { case clock, time, pour, tap }
    private var way: Way { step.until.contains { $0.when == .pour } ? .pour : !step.until.isEmpty ? .time : step.ends == .manual ? .tap : .clock }

    var body: some View {
        Block(tr("how it ends")) {
            VStack(alignment: .leading, spacing: 18) {
                Text(sentence).font(.serif(.title2)).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                ChipChoice(tr("when"), selection: Binding(get: { way }, set: choose), options: [(.clock, tr("by the recipe's clock")), (.time, tr("after a time"))] + (isBeforePour || way == .pour ? [(.pour, tr("when i pour again"))] : []) + [(.tap, tr("when i tap"))])
                if way != .tap { NumberDial(name: way == .pour ? tr("at the latest after") : way == .time ? tr("after") : tr("lasts"), unit: "s", value: seconds, step: 1, usual: 30, tone: .water, isWide: true, isMain: true) }
                Text(words).font(.footnote).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var sentence: String { way == .clock ? step.duration.map { tr("for \(Say.number($0)) seconds, by the recipe's clock") } ?? tr("by the recipe's clock") : step.endingWords() }
    private var words: String {
        switch way {
        case .clock: tr("after a slow pour this gets shorter, down to half, so the next pour is on time.")
        case .time: tr("counted from the end of the pour, however long that took. later steps move along.")
        case .pour: tr("you watch the coffee, the scale notices when you pour. write what to look for in the note, and you see it while you wait. if nobody has poured by then, it goes on all the same.")
        case .tap: tr("it waits until you tap.")
        }
    }
    private var seconds: Binding<Double?> {
        Binding(get: { way == .clock ? step.duration : step.limit }, set: { v in
            guard way != .clock else { step.duration = v; return }
            step.end(when: step.until.filter { $0.when != .time } + (v.map { [Ending(.time, $0)] } ?? []))
            if step.until.isEmpty { step.advance = nil }
            if way == .pour, v != nil { step.duration = v }
        })
    }
    private func choose(_ w: Way) {
        let s = step.limit ?? step.duration ?? 30
        switch w {
        case .clock: step.end(when: []); step.advance = nil; step.duration = s
        case .time: step.end(when: [Ending(.time, s)])
        case .pour: step.end(when: [Ending(.pour), Ending(.time, s)]); step.duration = step.duration ?? s
        case .tap: step.end(when: [])
        }
    }
}

/// A target that changes: points, with straight lines between them.
struct CurveEditor: View {
    let title: String, unit: String
    @Binding var curve: Curve?
    var body: some View {
        Block(title) {
            if let c = curve {
                VStack(alignment: .leading, spacing: 14) {
                    CurveLine(points: c.points).stroke(.water, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)).frame(height: 70).padding(.horizontal, 4).animation(.snappy, value: c.points).accessibilityHidden(true)
                    ForEach(c.points.indices, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            NumberField(name: tr("\(title), point \(i + 1)"), unit: unit, value: Binding(get: { curve?.points.indices.contains(i) == true ? curve?.points[i].value : nil }, set: { if curve?.points.indices.contains(i) == true { curve?.points[i].value = $0 ?? 0 } })).font(.serif(.title2))
                            Text(tr("at")).foregroundStyle(.quiet)
                            NumberField(name: tr("point \(i + 1), at"), unit: c.along == .time ? "s" : "g", value: Binding(get: { curve?.points.indices.contains(i) == true ? curve?.points[i].at : nil }, set: { if curve?.points.indices.contains(i) == true { curve?.points[i].at = $0 ?? 0 } })).font(.serif(.title3))
                            Spacer(minLength: 0)
                            Button(tr("remove point"), systemImage: "minus.circle") { withAnimation(.snappy) { curve?.points.remove(at: i); if curve?.points.isEmpty == true { curve = nil } } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
                        }
                        .frame(minHeight: 44)
                    }
                    Button(tr("add a point")) { withAnimation(.snappy) { let last = c.points.last; curve?.points.append(.init((last?.at ?? 0) + (c.along == .time ? 5 : 10), last?.value ?? 6)) } }.buttonStyle(KeyButton())
                    ChipChoice(tr("follows"), selection: Binding(get: { c.along }, set: { curve?.along = $0 }), options: [(.time, tr("the time in this stage")), (.yield, tr("the weight in the cup"))], rest: Theme.paper)
                    HStack(alignment: .firstTextBaseline) { Text(tr("still right within")).font(.subheadline).foregroundStyle(.quiet); NumberField(name: tr("still right within"), unit: unit, value: Binding(get: { curve?.tolerance }, set: { curve?.tolerance = $0 })).font(.serif(.headline)) }
                }
                .padding(18).block()
            } else { Button { withAnimation(.snappy) { curve = .constant(unit == "bar" ? 6 : 2) } } label: { Label(tr("set a target"), systemImage: "plus") }.buttonStyle(WaitingChip()) }
        }
    }
}

/// The target as a line. One point is a level line.
private struct CurveLine: Shape {
    let points: [Curve.Point]
    nonisolated func path(in r: CGRect) -> Path {
        guard let first = points.first, let last = points.last else { return Path() }
        let top = max(points.map(\.value).max() ?? 1, 0.1) * 1.1, wide = max(last.at - first.at, 0.1)
        func at(_ p: Curve.Point) -> CGPoint { CGPoint(x: r.minX + r.width * (p.at - first.at) / wide, y: r.maxY - r.height * p.value / top) }
        return Path { p in
            p.move(to: at(first))
            if points.count == 1 { p.addLine(to: CGPoint(x: r.maxX, y: at(first).y)) } else { for q in points.dropFirst() { p.addLine(to: at(q)) } }
        }
    }
}
