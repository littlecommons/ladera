import Exchange
import Brewing
import Model
import SwiftUI

/// Zero to ten as water filling ten small glasses. Touch one to set it, touch the same one again to clear it.
struct Rating: View {
    let name: String
    @Binding var value: Double?
    /// The question that matters most, with the answer as a large number.
    var isMain = false
    @ScaledMetric(relativeTo: .largeTitle) private var size = 60.0
    var body: some View {
        VStack(alignment: .leading, spacing: isMain ? 2 : 6) {
            HStack(alignment: .firstTextBaseline) { Text(name).font(isMain ? .serif(.title3) : .body); Spacer(); if !isMain { number } }
            HStack(alignment: .bottom, spacing: 14) {
                if isMain { number.frame(minWidth: 68, alignment: .leading) }
                glasses
            }
        }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value.map { tr("\(Say.number($0)) of 10") } ?? tr("not rated"))
        .accessibilityAdjustableAction { d in switch d { case .increment: value = min((value ?? 0) + 1, 10); case .decrement: value = value.flatMap { $0 <= 1 ? nil : $0 - 1 }; default: break } }
    }
    private var number: some View { Text(value.map { Say.number($0) } ?? "–").font(isMain ? .number(min(size, 80)) : .serif(.title3)).foregroundStyle(value == nil ? Theme.quiet : Theme.ink).lineLimit(1).minimumScaleFactor(0.6) }
    private var glasses: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...10, id: \.self) { n in
                let full = min(max((value ?? 0) - Double(n - 1), 0), 1)
                GeometryReader { g in ZStack(alignment: .leading) { Theme.paper; Theme.water.frame(width: g.size.width * full) } }
                    .frame(height: (14 + CGFloat(n) * 2.6) * (isMain ? 1.35 : 1)).clipShape(.rect(cornerRadius: 4))
                    .frame(maxHeight: .infinity, alignment: .bottom).contentShape(.rect)
                    .onTapGesture { withAnimation(.snappy(duration: 0.2)) { value = value == Double(n) ? nil : Double(n) } }
            }
        }
        .frame(height: isMain ? 60 : 44)
    }
}

struct TastingFields: View {
    @Binding var tasting: Tasting
    /// The coffee it was made with, for its roaster's words.
    var coffee: UUID?
    @Environment(Library.self) private var library
    @State private var showsAll = false
    @State private var offered: [String] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Rating(name: tr("how much did you like it?"), value: $tasting.enjoyment, isMain: true).padding(18).block()
            Block(tr("it tastes like")) {
                VStack(alignment: .leading, spacing: 10) {
                    FlowRow { ForEach(offered, id: \.self) { w in let isOn = tasting.words.contains(w); Button(w) { if isOn { tasting.words.removeAll { $0 == w } } else { tasting.words.append(w) } }.buttonStyle(ChipButton(isOn: isOn, rest: Theme.block)).accessibilityAddTraits(isOn ? .isSelected : []) } }
                    FactFields(fields: [.words(tr("your own words"), $tasting.words)])
                }
            }
            .task(id: coffee) { offered = library.tasteWords(for: coffee) }
            if showsAll || !tasting.ratings.isEmpty || tasting.notes != nil || tasting.hot != nil || tasting.warm != nil || tasting.cool != nil {
                Block(tr("in detail")) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(spacing: 18) { ForEach(Tasting.Quality.allCases, id: \.self) { q in Rating(name: BrewWords.quality(q), value: Binding(get: { tasting[q] }, set: { tasting[q] = $0 })) }; Rating(name: tr("how well extracted it seems"), value: $tasting.extractionQuality) }.padding(18).block()
                        FactFields(fields: [.long(tr("while hot"), $tasting.hot), .long(tr("while warm"), $tasting.warm), .long(tr("once cool"), $tasting.cool), .long(tr("more about the taste"), $tasting.notes)])
                    }
                }
            } else { Button(tr("rate sweetness, clarity and more")) { withAnimation { showsAll = true } }.buttonStyle(ChipButton(rest: Theme.block)) }
        }
    }
}

extension Library {
    /// Words to touch instead of typing: the roaster's for this coffee, then the ones written most often, then a few to begin with.
    func tasteWords(for id: UUID?) -> [String] {
        var times: [String: Int] = [:]
        for w in parcel.brews.flatMap({ $0.tasting?.words ?? [] }) { times[w, default: 0] += 1 }
        let mine = times.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
        var seen: Set<String> = []
        return Array(((coffee(id)?.roasterNotes ?? []).prefix(4) + mine.prefix(8) + [tr("sweet"), tr("juicy"), tr("floral"), tr("clear"), tr("full"), tr("weak"), tr("muted"), tr("dry finish")]).filter { seen.insert($0).inserted }.prefix(12))
    }
}

struct TastingSummary: View {
    let tasting: Tasting
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                if let e = tasting.enjoyment { Text(Say.number(e)).font(.system(.largeTitle, design: .serif, weight: .medium)).accessibilityLabel(tr("enjoyed \(Say.number(e)) of 10")) }
                if !tasting.words.isEmpty { Text(tasting.words.joined(separator: ", ")).font(.serif(.title3)) }
            }
            if !tasting.ratings.isEmpty || tasting.extractionQuality != nil {
                VStack(spacing: 8) {
                    ForEach(tasting.ratings, id: \.quality) { r in bar(BrewWords.quality(r.quality), r.value) }
                    if let x = tasting.extractionQuality { bar(tr("how well extracted"), x) }
                }
            }
            ForEach([(tr("while hot"), tasting.hot), (tr("while warm"), tasting.warm), (tr("once cool"), tasting.cool), (tr("notes"), tasting.notes)].filter { $0.1 != nil }, id: \.0) { n, t in VStack(alignment: .leading, spacing: 2) { Text(n).font(.footnote).foregroundStyle(.quiet); Text(t!) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func bar(_ name: String, _ v: Double) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.subheadline).frame(maxWidth: 130, alignment: .leading)
            GeometryReader { g in ZStack(alignment: .leading) { Theme.field; Theme.water.frame(width: g.size.width * min(max(v / 10, 0), 1)) } }.frame(height: 12).clipShape(.rect(cornerRadius: 4))
            Text(Say.number(v)).font(.serif(.body)).frame(minWidth: 26, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(tr("\(Say.number(v)) of 10"))
    }
}

extension Binding<Brew> {
    /// A tasting nobody wrote anything in is no tasting.
    var tasted: Binding<Tasting> { Binding<Tasting>(get: { wrappedValue.tasting ?? Tasting() }, set: { wrappedValue.tasting = $0.isEmpty ? nil : $0 }) }
}

/// What the scale couldn't know, notes and pictures.
struct BrewFields: View {
    @Binding var brew: Brew
    @Binding var added: [UUID: Data]
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                CupFields(brew: $brew)
                FactFields(fields: [.long(tr("notes about the brew"), $brew.notes)])
            }
            PicturePicker(pictures: $brew.pictures, added: $added)
        }
    }
}

/// What a brew was made with, for when it was written down wrong. The recipe it followed stays as it was.
struct UsedFields: View {
    @Binding var brew: Brew
    @Environment(Library.self) private var library
    @State private var isChoosing = false
    /// A number that is typed was not read from the scale any more.
    private func grams(_ w: Binding<Weighed?>) -> Binding<Double?> { Binding(get: { w.wrappedValue?.grams }, set: { if $0 != w.wrappedValue?.grams { w.wrappedValue = $0.map { Weighed($0, isMeasured: false) } } }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PageField(tr("coffee"), value: brew.coffee?.name) { isChoosing = true }
            if let c = library.coffee(brew.coffee?.id), !c.bags.isEmpty, !brew.simulated {
                HStack(spacing: 10) { Text(tr("taken from")).foregroundStyle(.quiet); SourceMenu(coffee: c, bag: brew.coffee?.bag, container: brew.coffee?.container, showsAll: true, isChip: true) { b, k in brew.coffee = BrewCoffee(c, bag: b, container: k?.id, on: Day(brew.started)) } }.font(.subheadline)
            }
            DialRow { isLarge in
                NumberDial(name: tr("dose"), unit: "g", value: $brew.dose, step: 0.1, usual: library.usualDose(brew.coffee?.id), tone: .soft, isWide: isLarge)
                NumberDial(name: tr("temperature"), unit: "°C", value: $brew.temperature, step: 1, usual: brew.recipe?.temperature ?? 93, isWide: isLarge)
            }
            if !brew.method.weighsBeverage {
                let ice = grams($brew.ice), added = grams($brew.addedWater)
                if brew.ice != nil || brew.addedWater != nil {
                    DialRow { isLarge in
                        if brew.ice != nil { NumberDial(name: tr("ice in the server"), unit: "g", value: ice, step: 1, isWide: isLarge || brew.addedWater == nil) }
                        if brew.addedWater != nil { NumberDial(name: tr("water added after"), unit: "g", value: added, step: 1, isWide: isLarge || brew.ice == nil) }
                    }
                }
                if brew.ice == nil || brew.addedWater == nil {
                    FlowRow {
                        if brew.ice == nil { Button(tr("it was on ice"), systemImage: "plus") { withAnimation { brew.ice = Weighed(brew.recipe?.ice ?? 100, isMeasured: false) } } }
                        if brew.addedWater == nil { Button(tr("i added water after"), systemImage: "plus") { withAnimation { brew.addedWater = Weighed(brew.recipe?.addedWater ?? 50, isMeasured: false) } } }
                    }
                    .buttonStyle(ChipButton(rest: Theme.block))
                }
            }
            GrindDial(grind: $brew.setup.grind, usual: brew.recipe?.setup.grind)
            EquipmentBlock(choices: SetupChoices(setup: $brew.setup, grinder: Binding(get: { brew.grinder?.id }, set: { brew.grinder = library.grinder($0) }), brewer: Binding(get: { brew.brewer?.id }, set: { brew.brewer = library.brewer($0) }), water: Binding(get: { brew.water?.id }, set: { brew.water = library.water($0) }), library: library, isShot: brew.method.weighsBeverage)).padding(.top, 16)
            AlsoUsed(setup: $brew.setup)
        }
        .sheet(isPresented: $isChoosing) {
            CoffeePicker(selected: brew.coffee?.id) { id in
                guard id != brew.coffee?.id else { return }
                let c = library.coffee(id), b = c?.openBags.first
                brew.coffee = c.map { BrewCoffee($0, bag: brew.simulated ? nil : b, on: Day(brew.started)) }
            }
        }
    }
}

/// Which bag, tube or dose the beans come from.
struct SourceMenu: View {
    let coffee: Coffee
    let bag: UUID?, container: UUID?
    /// Also what is empty or finished, for a brew that is over.
    var showsAll = false
    var isChip = false
    let choose: (Bag?, Model.Container?) -> Void
    var body: some View {
        Menu {
            ForEach(showsAll ? coffee.bags : coffee.openBags) { b in
                Section(b.roasted.map { tr("roasted \(Say.day($0))") } ?? tr("bag")) {
                    Button([tr("the bag\(b.isFrozen() ? tr(", frozen") : "")"), b.loose.map(Say.grams)].compactMap { $0 }.joined(separator: ", ")) { choose(b, nil) }
                    ForEach(b.containers.filter { showsAll || $0.archived == nil && b.left(in: $0) > 0.05 }) { k in Button("\(BagWords.name(k)), \(Say.grams(b.left(in: k)))\(b.isFrozen(k.id) ? tr(", frozen") : "")") { choose(b, k) } }
                }
            }
            Button(tr("don't count it")) { choose(nil, nil) }
        } label: {
            if isChip { HStack(spacing: 7) { Text(words); Image(systemName: "chevron.down").font(.caption.weight(.bold)) }.font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 44).foregroundStyle(.ink).background(Theme.block, in: .rect(cornerRadius: 14)) }
            else { Text(words).multilineTextAlignment(.trailing).frame(minHeight: 44) }
        }
    }
    private var words: String {
        guard let b = coffee[bag: bag] else { return tr("not counted") }
        guard let k = b[container: container] else { return b.isFrozen() ? tr("the bag, frozen") : tr("the bag") }
        return BagWords.name(k) + (b.isFrozen(k.id) ? tr(", straight from frozen") : "")
    }
}

/// What to do with a brew that is over: make it again, keep something of it as a recipe, or hold it beside another one.
struct NextSteps: View {
    let brew: Brew
    /// Brewing again is the one large button, once there is nothing else to do first.
    var isMain = false
    /// On a page that has no button for it at the top.
    var shares = false
    var compare: ((UUID) -> Void)?
    var start: (BrewPlan) -> Void
    @Environment(Library.self) private var library
    @State private var version: Recipe?
    @State private var variation: Variation?
    @State private var isSharing = false
    @State private var isKeeping = false
    @State private var chosen: KeepSheet.Way?
    /// This brew as a recipe of its own, when enough of it was measured.
    @State private var again: Recipe?
    @State private var copying: Recipe?
    var body: some View {
        let ways = ways, newer = library.newer(than: brew)
        VStack(alignment: .leading, spacing: 12) {
            if isMain { Button(newer.map { tr("brew version \($0.version)") } ?? tr("brew it again")) { newer == nil ? repeated() : next() }.buttonStyle(BigButton()) }
            FlowRow(spacing: 10) {
                if !isMain, let newer { Button(tr("brew version \(newer.version)"), systemImage: "drop.fill", action: next) }
                if !isMain || newer != nil { Button(tr("brew it again"), systemImage: "drop.fill", action: repeated) }
                if !ways.isEmpty { Button(tr("keep as a recipe"), systemImage: "book.closed") { isKeeping = true } }
                if let compare, let other = library.before(brew) { Button(tr("compare with \(Say.day(other.started))"), systemImage: "square.on.square") { compare(other.id) } }
                if shares { Button(tr("share or ask an assistant"), systemImage: "square.and.arrow.up") { isSharing = true } }
            }
            .buttonStyle(ChipButton(rest: Theme.block))
        }
        .sheet(isPresented: $isKeeping, onDismiss: keep) { KeepSheet(ways: ways, changed: changed) { chosen = $0; isKeeping = false } }
        .sheet(item: $version) { RecipeEditor(recipe: $0, isNew: true) }
        .sheet(item: $copying) { RecipeEditor(recipe: $0, isNew: true, title: tr("this brew as a recipe")) }
        .task(id: library.brew(brew.id)?.updated) {
            let b = library.brew(brew.id) ?? brew, r = await library.recording(b.id)
            again = await Task.detached { b.canBeShown ? HowItWent(b, r ?? Recording()).recipe(of: b) : nil }.value
            #if DEBUG
            if Rehearsals.has("-keep") { isKeeping = true }
            #endif
        }
        .sheet(item: $variation) { v in if let base = library.recipe(v.base.id) { VariationEditor(variation: v, base: base, isNew: true) } }
        .sheet(isPresented: $isSharing) { ShareSheet(items: [library.brew(brew.id) ?? brew]) }
    }
    private func repeated() { var p = BrewPlan(again: library.brew(brew.id) ?? brew, in: library); p.again = brew.id; start(p) }
    private func next() { var p = library.next(after: brew); p.again = brew.id; start(p) }

    /// What can be kept, the one that fits best first.
    private var ways: [KeepSheet.Way] {
        var all: [KeepSheet.Way] = []
        if let r = brew.recipe, library.recipe(r.id) == nil { all.append(.back(r.name)) }
        if let v = keepable { all.append(.variation(v.base.name)) }
        // With a change a new version is the other way to keep it. Without one the brew itself is what's new.
        let version = brew.recipe.map { KeepSheet.Way.version($0.name) }, own: KeepSheet.Way? = again == nil ? nil : .own
        all += (keepable != nil ? [version, own] : [own, version]).compactMap { $0 }
        return all
    }
    private func keep() {
        let way = chosen; chosen = nil
        switch way {
        case .back: if var r = brew.recipe { r.archived = nil; let r = r; Task { await library.save(r, saying: tr("the recipe is back in your list")) } }
        case .variation: variation = keepable
        case .version: version = library.next(from: library.brew(brew.id) ?? brew)
        case .own: copying = again
        case nil: break
        }
    }
    /// Only when something differs that isn't kept already.
    private var keepable: Variation? {
        guard let v = library.variation(from: brew), !v.isPlain, let base = library.recipe(v.base.id) else { return nil }
        let whole = base.with(v)
        return library.parcel.variations(of: base.id).contains { $0.coffee?.id == v.coffee?.id && base.with($0).changes(to: whole).isEmpty } ? nil : v
    }
    /// What this brew did differently, when that isn't kept yet.
    private var changed: String? {
        guard keepable != nil, let r = brew.recipe else { return nil }
        let rows = Comparison.changes(from: library.recipe(r.id) ?? r, to: r.nextVersion(using: brew)).filter { $0.name != tr("ratio") }
        return rows.isEmpty ? nil : rows.map { $0.values[0] == nil ? "\($0.name) \($0.values[1] ?? "")" : tr("\($0.name) \($0.values[1] ?? tr("not set")) instead of \($0.values[0] ?? "")") }.joined(separator: ", ")
    }
}

/// The ways to keep something of a brew as a recipe, each with what it does.
struct KeepSheet: View {
    enum Way: Hashable { case back(String), variation(String), version(String), own }
    let ways: [Way]
    let changed: String?
    let choose: (Way) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var height = 420.0
    private func words(_ w: Way) -> (name: String, what: String, icon: String) {
        switch w {
        case .back(let n): (tr("the recipe it was made with"), tr("“\(n)” isn't in your list any more. this puts it back as it was."), "arrow.uturn.backward")
        case .variation(let n): (tr("a variation"), tr("“\(n)” stays as it is, and this change is kept under it."), "arrow.triangle.branch")
        case .version(let n): (tr("a new version"), tr("takes the place of “\(n)”, for when this is how you want it from now on."), "square.and.pencil")
        case .own: (tr("a recipe of its own"), tr("the brew as it really went: its dose, weights and times."), "waveform.path")
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("keep as a recipe")).font(.serif(.title2)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(tr("close"), systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect).buttonStyle(.plain)
                }
                if let changed { Text(tr("this brew used \(changed).")).foregroundStyle(.quiet) }
                VStack(spacing: 10) {
                    ForEach(ways, id: \.self) { w in
                        let t = words(w), isFirst = w == ways.first
                        Button { choose(w) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Image(systemName: t.icon).font(.body.weight(.semibold)).frame(minWidth: 24).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) { Text(t.name).font(.serif(.headline)); Text(t.what).font(.subheadline) }.multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading).block(isFirst ? .water : .plain, corner: 18).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(tr("you can change it before it's saved.")).font(.footnote).foregroundStyle(.quiet)
            }
            .fixedSize(horizontal: false, vertical: true).padding(20).padding(.top, 6)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.ink).presentationBackground(Theme.paper)
        .presentationDetents([.height(height + 8), .large]).presentationDragIndicator(.visible)
    }
}

/// Everything the app noticed while brewing, and what was marked. Notes can get better words here.
struct WhatHappened: View {
    let brew: Brew
    let rename: (UUID, String?) -> Void
    @State private var isOpen = false
    @State private var editing: BrewEvent?
    @State private var words = ""
    @State private var found: Marks?
    @Environment(Library.self) private var library
    private struct Line: Identifiable { let id: String, at: Double, words: String; var event: BrewEvent?; var isMain = false }
    /// What was seen while brewing, with what the readings say about the beginning and the end in between.
    private var lines: [Line] {
        let m = found ?? brew.marks
        var out = brew.events.map { Line(id: $0.id.uuidString, at: $0.at, words: Self.say($0, brew), event: $0, isMain: $0.kind == .note || $0.kind == .firstDrip) }
        for (words, t) in [(tr("first pressure"), m?.firstPressure), (tr("the flow ended"), m?.flowEnd), (tr("where you say it began"), m?.begin), (tr("where you say it was over"), m?.end)] { if let t { out.append(Line(id: words, at: t, words: words, isMain: true)) } }
        return out.sorted { $0.at < $1.at }
    }
    var body: some View {
        let all = lines, main = all.filter(\.isMain)
        if !all.isEmpty {
            Block(tr("what happened")) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(isOpen ? all : main) { l in
                        let isNote = l.event?.kind == .note
                        Button { if let e = l.event { words = e.text ?? ""; editing = e } } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(clock(l.at)).monospacedDigit().foregroundStyle(.quiet).frame(width: 52, alignment: .leading)
                                Text(l.words).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if isNote { Image(systemName: "pencil").foregroundStyle(.quiet).accessibilityHidden(true) }
                            }
                            .frame(minHeight: 44).contentShape(.rect).overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
                        }
                        .buttonStyle(.plain).allowsHitTesting(isNote).accessibilityHint(isNote ? tr("changes the words") : "")
                    }
                    Button(isOpen ? tr("only the main moments") : tr("show all \(all.count) moments")) { withAnimation { isOpen.toggle() } }.buttonStyle(ChipButton(rest: Theme.block)).padding(.top, 10)
                }
            }
            .task(id: brew.updated) { if brew.method.weighsBeverage, let r = await library.recording(brew.id) { found = brew.marks(in: r) } }
            .alert(tr("what happened at \(clock(editing?.at ?? 0))?"), isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { e in
                TextField(tr("words"), text: $words)
                Button(tr("save")) { rename(e.id, words.isEmpty ? nil : words) }
                Button(tr("remove"), role: .destructive) { rename(e.id, nil) }
                Button(tr("cancel"), role: .cancel) {}
            }
        }
    }
    /// Counted from where the brew began. What came before has a minus.
    private func clock(_ t: Double) -> String { let s = t - brew.from; return s < -0.5 ? "-\(Say.clock(-s))" : Say.clock(max(s, 0)) }
    static func words(_ s: Step, _ b: Brew) -> String { s.name ?? (s.kind == .handsOn ? RecipeWords.step(s, on: b.brewer?.drains) : s.kind == .drawdown ? tr("draining") : tr(choice: s.kind.rawValue)) }
    static func say(_ e: BrewEvent, _ b: Brew) -> String {
        switch e.kind {
        case .step: e.text ?? e.step.flatMap { i in b.recipe.flatMap { $0.steps.indices.contains(i) ? $0.steps[i] : nil } }.map { words($0, b) } ?? tr("next step")
        case .tare: tr("set to zero")
        case .skipped: tr("went on to the next step early")
        case .handsOnStart: tr("hands on the brewer")
        case .handsOnEnd: tr("hands off")
        case .lifted: tr("lifted off the scale")
        case .returned: tr("back on the scale")
        case .scaleLost: tr("the scale stopped answering")
        case .scaleBack: tr("the scale is back")
        case .pressureLost: tr("the pressure sensor stopped answering")
        case .pressureBack: tr("the pressure sensor is back")
        case .firstDrip: tr("first drip")
        case .drawdownEnd: tr("drained")
        case .note: e.text ?? tr("a moment you marked")
        case .recovered: tr("the app closed and this brew was recovered")
        case .finished: tr("finished")
        }
    }
}
extension Brew {
    /// New words for a marked moment. Without words it goes away.
    mutating func rename(_ event: UUID, _ words: String?) {
        guard let i = events.firstIndex(where: { $0.id == event }) else { return }
        if let words { events[i].text = words } else { events.remove(at: i) }
    }
}

struct BrewEditor: View {
    @State var brew: Brew
    @State private var original: Brew?
    @State private var added: [UUID: Data] = [:]
    @State private var isLeaving = false
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    TastingFields(tasting: $brew.tasted, coffee: brew.coffee?.id)
                    BrewFields(brew: $brew, added: $added)
                    Block(tr("what was used")) { UsedFields(brew: $brew) }
                }
                .column().padding(.vertical, 16)
            }
            .page().navigationTitle(tr("edit brew")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { if brew == original { dismiss() } else { isLeaving = true } } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { Task { await library.save(brew, pictures: added); dismiss() } } } }
            .confirmationDialog(tr("leave without saving?"), isPresented: $isLeaving, titleVisibility: .visible) { Button(tr("don't save"), role: .destructive) { dismiss() }; Button(tr("keep editing"), role: .cancel) {} }
        }
        .tint(.ink).interactiveDismissDisabled(brew != original)
        .onAppear { if original == nil { original = brew } }
    }
}

/// Right after a brew. It is already saved, and whatever is written here is saved as it is written.
struct AfterBrew: View {
    let brewID: UUID
    var keepGoing: (() -> Void)?
    let again: (BrewPlan) -> Void
    let done: () -> Void
    @Environment(Library.self) private var library
    @State private var brew: Brew?
    @State private var added: [UUID: Data] = [:]
    @State private var isDeleting = false
    @State private var showsUsed = false
    @State private var timing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let b = brew {
                    VStack(alignment: .leading, spacing: 30) {
                        VStack(alignment: .leading, spacing: 4) {
                            if b.simulated { SimulatedTag() }
                            Text(tr("done")).font(.system(size: 64, weight: .medium, design: .serif)).accessibilityAddTraits(.isHeader)
                            Text(BrewWords.numbers(b)).font(.serif(.title3))
                        }
                        let mine = Binding(get: { brew ?? b }, set: { brew = $0 })
                        LaterWater(brew: mine)
                        TastingFields(tasting: mine.tasted, coffee: b.coffee?.id)
                        if !b.method.weighsBeverage { CupButton(brew: mine) }
                        NextSteps(brew: b, shares: true) { p in Task { await save(); again(p) } }
                        BrewResults(brew: library.brew(brewID) ?? b, time: { timing = true }) { EmptyView() }
                        WhatHappened(brew: b) { brew?.rename($0, $1) }
                        BrewFields(brew: mine, added: $added)
                        VStack(alignment: .leading, spacing: 14) {
                            Button(showsUsed ? tr("hide what was used") : tr("correct what was used")) { withAnimation { showsUsed.toggle() } }.buttonStyle(ChipButton(rest: Theme.block))
                            if showsUsed { UsedFields(brew: mine) }
                        }
                        FlowRow { if let keepGoing { Button(tr("it isn't over, keep going"), action: keepGoing) }; Button(tr("delete this brew"), role: .destructive) { isDeleting = true } }.buttonStyle(ChipButton(rest: Theme.block))
                    }
                    .column().padding(.vertical, 12)
                }
            }
            .bringsPlayerInSight()
            .page().scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { Button(tr("save and close")) { Task { await save(); done() } }.buttonStyle(BigButton()).column().padding(.vertical, 10).background(.paper) }
        }
        .tint(.ink)
        .askToDelete(library.brew(brewID).map { [$0] } ?? [], title: tr("delete this brew?"), isAsking: $isDeleting) { brew = nil; done() }
        .sheet(isPresented: $timing) { if let b = brew { TimesCorrection(brew: b) { brew = $0 } } }
        .task { brew = library.brew(brewID) }
        .task(id: brew) { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { await save() } }
    }
    private func save() async {
        guard let brew, let stored = library.brew(brewID) else { return }
        var same = brew; same.updated = stored.updated
        if same != stored || !added.isEmpty { let pictures = added; added = [:]; await library.save(brew, pictures: pictures) }
    }
}
