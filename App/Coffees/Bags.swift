import Model
import SwiftUI

struct BagPlace: Hashable { let coffee, bag: UUID }

/// One bag: what is left as a level, its age, and what is in the freezer.
struct BagCard: View {
    let bag: Bag
    var body: some View {
        HStack(spacing: 0) {
            if let left = bag.remaining, let whole = bag.grams, whole > 0 {
                GeometryReader { g in VStack(spacing: 0) { Spacer(minLength: 0); Theme.ink.frame(height: 3); Theme.water.frame(height: max(g.size.height * min(max(left / whole, 0), 1), 2)) } }.frame(width: 46).background(.soft).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(bag.remaining.map { tr("\(Say.grams($0)) left") + (bag.grams.map { tr(" of \(Say.number($0))") } ?? "") } ?? tr("weight not known")).font(.serif(.title3))
                Text([bag.roasted.map { tr("roasted \(Say.day($0))") }, bag.age(of: nil).map(BagWords.age)].compactMap { $0 }.joined(separator: ", ").ifEmpty(tr("roast date not known"))).font(.subheadline).foregroundStyle(.quiet)
                if bag.isFrozen() { Label(tr("the bag is frozen"), systemImage: "snowflake").font(.subheadline) }
                let full = bag.containers.filter { $0.archived == nil && bag.left(in: $0) > 0.05 }, cold = full.filter { bag.isFrozen($0.id) }.count
                if !full.isEmpty { Label("\(full.count) \(full.count == 1 ? tr("container") : tr("containers"))\(cold > 0 ? tr(", \(cold) frozen") : "")", systemImage: cold > 0 ? "snowflake" : "cylinder").font(.subheadline) }
                if let f = bag.finished { Text(tr("finished \(Say.day(f))")).font(.subheadline) }
            }
            .padding(16)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 96).background(Theme.block).clipShape(.rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20)).opacity(bag.finished == nil ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }
}
extension String { func ifEmpty(_ other: String) -> String { isEmpty ? other : self } }

/// Everything about one bag: freezing it, dividing it, and putting its numbers right.
struct BagPage: View {
    let place: BagPlace
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var dividing = false
    @State private var correcting: Correction?
    @State private var removing: Model.Container?
    @State private var isDeleting = false

    struct Correction: Identifiable { let id = UUID(); var container: UUID?; var grams: Double? }

    var body: some View {
        if let coffee = library.coffee(place.coffee), let bag = coffee[bag: place.bag] {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 12) {
                        BagCard(bag: bag)
                        FlowRow(spacing: 10) {
                            Button(bag.isFrozen() ? tr("take the bag out") : tr("freeze the bag"), systemImage: bag.isFrozen() ? "sun.max" : "snowflake") { change { try $0.setFrozen(!bag.isFrozen(), container: nil) } saying: { bag.isFrozen() ? tr("the bag is out of the freezer") : tr("the bag is in the freezer") } }
                            Button(tr("divide it"), systemImage: "square.split.2x2") { dividing = true }
                            Button(tr("correct weight"), systemImage: "scalemass") { correcting = Correction(container: nil, grams: bag.loose) }
                        }
                        .buttonStyle(ChipButton(rest: Theme.block))
                    }
                    let containers = bag.containers.filter { $0.archived == nil }
                    if !containers.isEmpty {
                        Block(tr("containers")) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 12) {
                                ForEach(containers) { c in ContainerTile(bag: bag, container: c) { actions(bag, c) } }
                            }
                        }
                    }
                    Block(tr("dates and details")) {
                        VStack(alignment: .leading, spacing: 8) {
                            let rows: [(String, String?)] = [(tr("roasted"), bag.roasted.map { Say.day($0) }), (tr("bought"), bag.purchased.map { Say.day($0) }), (tr("opened"), bag.opened.map { Say.day($0) }), (tr("weight when new"), bag.grams.map(Say.grams)), (tr("loose in the bag"), bag.loose.map(Say.grams)), (tr("price"), bag.price.map { "\(Say.number($0, 2)) \(bag.currency ?? "")" }), (tr("kept"), bag.storage), (tr("roast color"), bag.color.map(BagWords.color)), (tr("notes"), bag.notes)]
                            FactSheet(rows + bag.frozen.map { (tr("in the freezer"), tr("\(Say.day($0.from)) to \($0.to.map { Say.day($0) } ?? tr("now"))")) })
                        }
                    }
                    if !bag.uses.isEmpty { Block(tr("where it went")) { VStack(spacing: 12) { ForEach(bag.uses.reversed()) { u in HStack(alignment: .firstTextBaseline) { Text(Self.words(u, library)); Spacer(minLength: 12); Text("\(u.grams < 0 ? "+" : "")\(Say.grams(abs(u.grams)))").font(.serif(.headline)) }.accessibilityElement(children: .combine) } }.padding(18).block() } }
                    Button(bag.finished == nil ? tr("mark as finished") : tr("it isn't finished")) { change { $0.finished = $0.finished == nil ? .today : nil } saying: { bag.finished == nil ? tr("the bag is finished") : tr("the bag is open again") } }.buttonStyle(BigButton(isQuiet: true))
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(coffee.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(tr("edit"), systemImage: "square.and.pencil") { editing = true } }
                ToolbarItem(placement: .topBarTrailing) { Menu(tr("more"), systemImage: "ellipsis") { Button(tr("delete this bag"), systemImage: "trash", role: .destructive) { isDeleting = true } } }
            }
            .confirmationDialog(tr("delete this bag? its containers and what's left go too. brews made from it stay as they are."), isPresented: $isDeleting, titleVisibility: .visible) { Button(tr("delete"), role: .destructive) { var x = coffee; x.bags.removeAll { $0.id == bag.id }; dismiss(); Task { await library.save(x, saying: tr("the bag was deleted")) } }; Button(tr("cancel"), role: .cancel) {} }
            .confirmationDialog(tr("remove this container? \(removing.map { tr("\(Say.grams(bag.left(in: $0))) are in it.") } ?? "") brews made from it stay as they are."), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { c in
                Button(tr("put the coffee back in the bag")) { change { try $0.remove(container: c.id, puttingBack: true) } saying: { tr("it's back in the bag") } }
                Button(tr("the coffee is gone"), role: .destructive) { change { try $0.remove(container: c.id, puttingBack: false) } saying: { tr("the container was removed") } }
                Button(tr("cancel"), role: .cancel) {}
            }
            .sheet(isPresented: $editing) { BagEditor(bag: bag, isNew: false) { new in change { $0 = new } saying: { nil } } }
            .sheet(isPresented: $dividing) { DivideSheet(bag: bag, usual: library.usualDose(coffee.id)) { library.divide(bag.id, of: coffee.id, $0) } }
            .sheet(item: $correcting) { c in CorrectSheet(grams: c.grams) { g in change { try $0.correct(container: c.container, to: g) } saying: { tr("corrected to \(Say.grams(g))") } } }
        } else { EmptyState(title: tr("this bag is gone"), text: "").column().page() }
    }

    @ViewBuilder private func actions(_ bag: Bag, _ c: Model.Container) -> some View {
        if bag.left(in: c) > 0.05, let coffee = library.coffee(place.coffee) { Button(tr("brew this"), systemImage: "drop.fill") { var p = BrewPlan(coffee: coffee, in: library); p.take(c, of: bag); navigator.brew(p) } }
        Button(bag.isFrozen(c.id) ? tr("take it out") : tr("freeze it"), systemImage: bag.isFrozen(c.id) ? "sun.max" : "snowflake") { change { try $0.setFrozen(!bag.isFrozen(c.id), container: c.id) } saying: { bag.isFrozen(c.id) ? tr("it's out of the freezer") : tr("it's in the freezer") } }
        Button(tr("correct weight"), systemImage: "scalemass") { correcting = Correction(container: c.id, grams: bag.left(in: c)) }
        Button(tr("archive"), systemImage: "archivebox") { change { b in if let i = b.containers.firstIndex(where: { $0.id == c.id }) { b.containers[i].archived = .now } } saying: { tr("the container was archived") } }
        Button(tr("remove"), systemImage: "trash", role: .destructive) { removing = c }
    }

    static func words(_ u: Use, _ library: Library) -> String {
        let what = switch u.reason { case .brew: library.brew(u.brew).flatMap { $0.recipe?.name }.map { tr("brewed, \($0)") } ?? tr("brewed"); case .correction: tr("corrected"); case .gift: tr("given away"); case .waste: tr("thrown away"); case .removed: tr("container removed") }
        return "\(Say.day(u.day)), \(what)"
    }

    private func change(_ edit: (inout Bag) throws -> Void, saying: () -> String?) { library.change(place.bag, of: place.coffee, saying: saying(), edit) }
}

/// How a bag is divided.
struct Division { var count: Int, size: Double, style: Model.Container.Style, freeze: Bool, day: Day, name: String? }

extension Library {
    /// Changes one bag. What doesn't fit together changes nothing and says why.
    func change(_ bag: UUID, of coffee: UUID, saying words: String?, _ edit: (inout Bag) throws -> Void) {
        guard var c = self.coffee(coffee) else { return }
        do { try c.edit(bag: bag, edit); let new = c; Task { await save(new, saying: words) } }
        catch InventoryProblem.notEnough(let left) { notice = .init(text: tr("there are only \(Say.grams(left)) loose in the bag"), undo: []) }
        catch { notice = .init(text: tr("those dates or weights don't fit together"), undo: []) }
    }
    func divide(_ bag: UUID, of coffee: UUID, _ d: Division) {
        change(bag, of: coffee, saying: "\(d.count) \(d.count == 1 ? tr("container") : tr("containers")) \(d.freeze ? tr("in the freezer") : tr("filled"))") { try $0.divide(into: d.count, of: d.size, style: d.style, on: d.day, freeze: d.freeze, name: d.name) }
    }
    /// The dose brewed last, with this coffee if there was one.
    func usualDose(_ coffee: UUID? = nil) -> Double { (coffee.flatMap { lastBrew(coffee: $0) } ?? lastBrew())?.dose ?? 15 }
}

private struct ContainerTile<Actions: View>: View {
    let bag: Bag, container: Model.Container
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        let left = bag.left(in: container), isCold = bag.isFrozen(container.id)
        Menu { actions() } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text(Say.grams(left)).font(.serif(.title2)); Spacer(); if isCold { Image(systemName: "snowflake").accessibilityLabel(tr("frozen")) } }
                Text(BagWords.name(container)).font(.subheadline)
                if let a = bag.age(of: container.id) { Text(BagWords.age(a)).font(.footnote).foregroundStyle(.quiet) }
            }
            .multilineTextAlignment(.leading).padding(14).padding(.leading, 12).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(Theme.block).overlay(alignment: .leading) { GeometryReader { g in VStack(spacing: 0) { Theme.soft; Theme.water.frame(height: g.size.height * min(max(container.grams > 0 ? left / container.grams : 0, 0), 1)) } }.frame(width: 12) }
            .clipShape(.rect(cornerRadius: 18)).opacity(left > 0.05 ? 1 : 0.5)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}

struct BagEditor: View {
    @State var bag: Bag
    let isNew: Bool
    let save: (Bag) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        DialRow { isLarge in
                            DayDial(name: tr("roasted"), day: $bag.roasted, isWide: isLarge)
                            NumberDial(name: tr("weight when new"), unit: "g", value: $bag.grams, step: 10, usual: 250, tone: .soft, isWide: isLarge)
                        }
                        FactFields(fields: [.day(tr("bought"), $bag.purchased), .day(tr("opened"), $bag.opened), .number(tr("price"), "", $bag.price), .text(tr("currency"), $bag.currency), .text(tr("where it's kept"), $bag.storage), .long(tr("notes"), $bag.notes)])
                    }
                    RoastColorFields(color: $bag.color)
                    Block(tr("in the freezer")) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(bag.frozen.indices, id: \.self) { i in
                                DialRow { isLarge in
                                    DayDial(name: tr("went in"), day: Binding(get: { bag.frozen.indices.contains(i) ? bag.frozen[i].from : nil }, set: { d in if bag.frozen.indices.contains(i) { if let d { bag.frozen[i].from = d } else { bag.frozen.remove(at: i) } } }), isWide: isLarge)
                                    DayDial(name: tr("came out"), day: Binding(get: { bag.frozen.indices.contains(i) ? bag.frozen[i].to : nil }, set: { if bag.frozen.indices.contains(i) { bag.frozen[i].to = $0 } }), isWide: isLarge)
                                }
                            }
                            FlowRow {
                                Button(bag.frozen.isEmpty ? tr("it was in the freezer") : tr("add another time")) { withAnimation(.snappy) { bag.frozen.append(Freeze(from: .today)) } }
                                if !bag.frozen.isEmpty { Button(tr("remove the last")) { withAnimation(.snappy) { _ = bag.frozen.popLast() } } }
                            }
                            .buttonStyle(ChipButton(rest: Theme.block))
                        }
                    }
                    ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert) }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(isNew ? tr("new bag") : tr("edit bag")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { save(bag); dismiss() }.disabled(!problems.isEmpty) } }
        }
        .tint(.ink)
    }
    private var problems: [String] {
        var out: [String] = []
        if let r = bag.roasted, r > .today { out.append(tr("the roast date is in the future")) }
        if bag.frozen.contains(where: { f in f.to.map { $0 < f.from } ?? false }) { out.append(tr("it left the freezer before it went in")) }
        if let g = bag.grams, g < 0 { out.append(tr("the weight can't be less than zero")) }
        return out
    }
}

struct DivideSheet: View {
    let bag: Bag
    var usual = 15.0
    let divide: (Division) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var count: Double? = 4
    @State private var size: Double? = 15
    @State private var style = Model.Container.Style.dose
    @State private var freezes = true
    @State private var day: Day? = .today
    @State private var name: String?
    private var total: Double { (count ?? 0) * (size ?? 0) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    picture
                    DialRow { isLarge in
                        NumberDial(name: tr("each"), unit: "g", value: $size, step: 0.5, tone: .soft, isWide: isLarge); NumberDial(name: tr("how many"), unit: "", value: $count, step: 1, tone: .soft, isWide: isLarge)
                    }
                    SwitchBlock(tr("into the freezer"), isOn: $freezes)
                    ChipChoice(tr("into"), selection: $style, options: [(.dose, tr("single doses")), (.tube, tr("tubes")), (.jar, tr("jars")), (.bag, tr("smaller bags"))]).padding(.top, 10)
                    FlowRow { DayChip(name: tr("done", "date"), day: $day) }
                    FactFields(fields: [.text(tr("name"), $name)])
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("divide the bag")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("done")) { divide(.init(count: Int(count ?? 0), size: size ?? 0, style: style, freeze: freezes, day: day ?? .today, name: name)); dismiss() }.disabled(total <= 0 || (count ?? 0) < 1 || (count ?? 0) > 100 || bag.loose.map { total > $0 + 0.05 } ?? false) } }
        }
        .tint(.ink)
        .onAppear { size = usual; fill() }
        .onChange(of: size) { fill() }
    }
    /// Every dose once, and what stays loose.
    private var picture: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(Int(count ?? 0)) × \(Say.number(size ?? 0)) g").font(.serif(.largeTitle))
            FlowRow(spacing: 5) { ForEach(0..<min(max(Int(count ?? 0), 0), 100), id: \.self) { _ in RoundedRectangle(cornerRadius: 4).fill(freezes ? Theme.water : Theme.ink).frame(width: 15, height: 20) } }.accessibilityHidden(true)
            if let loose = bag.loose { let isTooMuch = total > loose + 0.05; Text(isTooMuch ? tr("that's \(Say.grams(total)), and there are \(Say.grams(loose)) loose in the bag") : tr("\(Say.grams(loose - total)) stay loose in the bag")).foregroundStyle(isTooMuch ? Theme.alert : Theme.quiet) }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
    }
    /// As many as there is coffee for, until someone says otherwise.
    private func fill() { if let loose = bag.loose, let size, size > 0 { count = min(max(((loose + 0.05) / size).rounded(.down), 1), 100) } }
}

private struct CorrectSheet: View {
    @State var grams: Double?
    let save: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) { NumberDial(name: tr("what's really left"), unit: "g", value: $grams, step: 1, tone: .soft, isMain: true).fixedSize(horizontal: false, vertical: true); Text(tr("earlier brews stay as they are. the difference is written down as a correction.")).font(.footnote).foregroundStyle(.quiet); Spacer() }
                .column().padding(.vertical, 20).page().navigationTitle(tr("correct weight")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { if let grams { save(grams) }; dismiss() }.disabled((grams ?? -1) < 0) } }
        }
        .tint(.ink).presentationDetents([.medium])
    }
}

/// How dark a roast is, with the scale and the meter it came from. Without those the number means little.
private struct RoastColorFields: View {
    @Binding var color: RoastColor?
    @Environment(Library.self) private var library
    var body: some View {
        let meters = library.parcel.accessories.filter { $0.use == .colorMeter && !$0.isArchived }
        Block(tr("roast color")) {
            VStack(alignment: .leading, spacing: 10) {
                FactFields(fields: [.number(tr("roast color"), "", Binding(get: { color?.value }, set: { v in if let v { if color == nil { color = RoastColor(value: v); if meters.count == 1 { use(meters[0]) } } else { color?.value = v } } else { color = nil } }))]
                    + (color == nil ? [] : [.text(tr("scale, such as Agtron"), Binding(get: { color?.scale }, set: { color?.scale = $0 }))]))
                if let c = color {
                    ChipChoice(tr("measured on"), selection: Binding(get: { c.isGround }, set: { color?.isGround = $0 }), options: [(false, tr("whole beans")), (true, tr("ground coffee"))])
                    if !meters.isEmpty { ChipChoice(tr("with"), selection: Binding(get: { c.meter?.id }, set: { id in if let m = meters.first(where: { $0.id == id }) { use(m) } else { color?.meter = nil } }), options: [(nil, tr("not said"))] + meters.map { ($0.id, $0.name) }) }
                }
            }
        }
    }
    private func use(_ m: Accessory) { color?.meter = Link(id: m.id, name: m.name); if color?.scale == nil { color?.scale = m.scale } }
}
