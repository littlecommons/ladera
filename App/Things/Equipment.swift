import Exchange
import Model
import SwiftUI

/// Everything someone brews with, on one page.
enum EquipmentSection: String, CaseIterable, Identifiable {
    case machine = "espresso machines", brewer = "brewers", grinder = "grinders", accessory = "accessories", vessel = "servers and cups", water = "water"
    var id: Self { self }
    var kind: ItemKind { switch self { case .machine, .brewer: .brewer; case .grinder: .grinder; case .accessory: .accessory; case .vessel: .vessel; case .water: .water } }
    var one: String { switch self { case .machine: tr("espresso machine"); case .brewer: tr("brewer"); case .grinder: tr("grinder"); case .accessory: tr("accessory"); case .vessel: tr("server or cup"); case .water: tr("water") } }
    func holds(_ i: any Item) -> Bool { type(of: i).kind == kind && ((i as? Brewer).map { $0.isMachine == (self == .machine) } ?? true) }
    var blank: any Item {
        switch self {
        case .machine: Brewer(name: "", use: .espresso); case .brewer: Brewer(name: ""); case .grinder: Grinder(name: ""); case .accessory: Accessory(name: "", use: .slowFeeder)
        case .vessel: Vessel(name: "", grams: 0); case .water: Water(name: "")
        }
    }
    var presets: [Preset] { switch self { case .machine: Preset.machines; case .brewer: Preset.brewers; case .grinder: Preset.grinders; case .accessory: Preset.accessories; default: [] } }
}

struct EditedThing: Identifiable { let id = UUID(); let item: any Item }

struct EquipmentScreen: View {
    @Environment(Library.self) private var library
    @State private var showsArchived = false
    @State private var editing: EditedThing?
    @State private var isAdding = false

    var body: some View {
        let all: [any Item] = EquipmentSection.allCases.flatMap { s in library.parcel[s.kind].filter(s.holds) }, shown = all.filter { showsArchived || !$0.isArchived }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if shown.isEmpty { EmptyState(title: tr("nothing here yet"), text: tr("add what you have, so each brew remembers what it was made with. what your espresso machine can do decides what a brew asks for.")); Button(tr("add something")) { isAdding = true }.buttonStyle(BigButton()) }
                ForEach(EquipmentSection.allCases) { s in
                    let mine = shown.filter(s.holds)
                    if !mine.isEmpty {
                        Block(tr(choice: s.rawValue)) { VStack(spacing: 8) { ForEach(mine, id: \.id) { i in Button { editing = EditedThing(item: i) } label: { ThingRow(item: i) }.buttonStyle(.plain).itemMenu(i) } } }
                    }
                }
                ArchivedToggle(count: all.filter(\.isArchived).count, isShown: $showsArchived)
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("equipment"))
        .toolbar { ToolbarItem(placement: .primaryAction) { Menu(tr("add"), systemImage: "plus") { Button(tr("add something"), systemImage: "plus") { isAdding = true }; ImportButtons() } } }
        .sheet(item: $editing) { ThingEditor(item: $0.item) }
        .sheet(isPresented: $isAdding) { AddEquipment() }
    }
}

/// A picture beside some words, or above them when the words are very large.
struct BesidePicture<Words: View>: View {
    let item: any Item, size: CGFloat
    @ViewBuilder let words: () -> Words
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
        layout { ThingPicture(item: item, size: size); words() }
    }
}

struct ThingRow: View {
    let item: any Item
    var body: some View {
        HStack(spacing: 16) {
            BesidePicture(item: item, size: DrawingStyle.row) {
                VStack(alignment: .leading, spacing: 3) { Text(item.title).font(.serif(.headline)); let l = ThingWords.line(item); if !l.isEmpty { Text(l).font(.subheadline).foregroundStyle(.quiet) } }.multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
        }
        .padding(.horizontal, 18).padding(.vertical, 13).frame(minHeight: 68).block().contentShape(.rect(cornerRadius: 22)).opacity(item.isArchived ? 0.55 : 1)
    }
}

enum ThingWords {
    static func use(_ u: Accessory.Use) -> String {
        switch u { case .slowFeeder: tr("slow feeder"); case .basket: tr("basket"); case .paperFilter: tr("paper filter"); case .tdsMeter: tr("strength (TDS) meter"); case .colorMeter: tr("roast color meter"); case .puckScreen: tr("puck screen"); case .distributor: tr("distributor"); case .tamper: tr("tamper"); case .kettle: tr("kettle"); case .other: tr("something else") }
    }
    static func use(_ u: Vessel.Use) -> String { switch u { case .server: tr("server"); case .cup: tr("cup"); case .brewer: tr("brewer"); case .portafilter: tr("portafilter"); case .other: tr("something else") } }
    /// What a machine can do, in a few words.
    static func line(_ a: Abilities) -> String {
        let set = [a.setsTemperature && (a.takesKettle != true || a.levels?.isEmpty == false) ? tr("temperature") : nil, a.setsPressure ? tr("pressure") : nil, a.setsFlow ? tr("flow") : nil, a.setsPreinfusion ? tr("pre-infusion") : nil].compactMap { $0 }
        return [set.isEmpty ? tr("nothing to set") : tr("sets \(set.formatted(.list(type: .and).locale(Locale(identifier: Tongue.now.code))))"), a.takesSensor ? tr("a sensor fits") : nil].compactMap { $0 }.joined(separator: ", ")
    }
    /// The rest of what is known about a brewer, each with its name.
    static func facts(_ b: Brewer) -> [(String, String?)] {
        func span(_ s: Span?, _ unit: String) -> String? { s.map { tr("\(Say.number($0.low)) to \(Say.number($0.high)) \(unit)") } }
        let out: String? = switch b.drain { case .valve: tr("with a valve"); case .onCup: tr("when it stands on a cup"); case .plunger: tr("with a plunger"); case .open, nil: nil }
        guard let a = b.abilities else { return [(tr("lets the coffee out"), out)] }
        let also = [a.isLever ? tr("a lever") : nil, a.hasGauge ? tr("a gauge") : nil, a.takesKettle == true ? tr("water from a kettle") : nil].compactMap { $0 }
        return [(tr("lets the coffee out"), out), (tr("temperatures"), span(a.temperature, "°C")), (tr("steps of heat"), a.levels.flatMap { l in l.isEmpty ? nil : l.map { "\($0.name) \(Say.number($0.celsius)) °C" }.joined(separator: ", ") }), (tr("pressures"), span(a.pressure, "bar")), (tr("pre-infusion"), span(a.preinfusion, "s")), (tr("most in one shot"), a.most.map { "\(Say.number($0)) ml" }), (tr("it has"), also.isEmpty ? nil : also.joined(separator: ", "))]
    }
    static func line(_ i: any Item) -> String {
        if let g = i as? Grinder { return [g.burrs, g.burrDiameter.map { "\(Say.number($0)) mm" }, g.adjustableSpeed ? tr("speed can change") : nil].compactMap { $0 }.joined(separator: ", ") }
        if let b = i as? Brewer { return b.isMachine ? b.abilities.map { line($0) } ?? tr("not said yet what it can do") : [b.material, b.size, b.filter].compactMap { $0 }.joined(separator: ", ") }
        if let a = i as? Accessory { return [use(a.use), a.sizeWords, a.doses.map { "\(Say.number($0.low))–\(Say.number($0.high)) g" }, a.setting.map { a.use == .slowFeeder ? tr("speed \($0.shownSetting)") : $0.shownSetting }, a.scale, a.isUsual ? tr("always with \(a.goesWith.map(\.name).joined(separator: ", "))") : nil].compactMap { $0 }.joined(separator: ", ") }
        if let v = i as? Vessel { return tr("\(Say.weight(v.grams)) g empty") }
        if let w = i as? Water { return [w.hardness.map { tr("hardness \(Say.number($0))") }, w.alkalinity.map { tr("alkalinity \(Say.number($0))") }, w.basis].compactMap { $0 }.joined(separator: ", ") }
        return ""
    }
}

/// Something new: from the list of common things, or written by hand.
struct AddEquipment: View {
    /// Only one kind of thing, when it was missed somewhere.
    var only: EquipmentSection?
    var made: (UUID) -> Void = { _ in }
    /// Only what can go where it was missed, such as baskets.
    var fits: ((any Item) -> Bool)?
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var editing: EditedThing?
    @State private var isDone = false

    var body: some View {
        let sections = only.map { [$0] } ?? EquipmentSection.allCases
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if search.isEmpty { other(sections, tr("something of your own")) }
                    ForEach(sections) { s in
                        let found = s.presets.filter { (fits?($0.item) ?? true) && (search.isEmpty || $0.matches(search)) }
                        if !found.isEmpty { Block(tr(choice: s.rawValue)) { VStack(spacing: 8) { ForEach(found) { row($0) } } } }
                    }
                    if !search.isEmpty { other(sections, tr("not in the list?")) }
                    Text(tr("what a thing can do is filled in from its maker, and you can change all of it. what the maker doesn't say stays empty.")).font(.footnote).foregroundStyle(.quiet)
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(only.map { ($0 == .accessory || $0 == .machine ? tr("add an \($0.one)") : $0 == .water ? tr("add \($0.one)") : tr("add a \($0.one)")).replacing("  ", with: " ") } ?? tr("add equipment")).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("name or maker"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
            .sheet(item: $editing, onDismiss: { if isDone { dismiss() } }) { e in ThingEditor(item: e.item) { id in isDone = true; made(id) } }
        }
        .tint(.ink)
    }

    private func other(_ sections: [EquipmentSection], _ title: String) -> some View {
        Block(title) {
            FlowRow { ForEach(sections) { s in Button { var new = s.blank; name(&new); editing = EditedThing(item: new) } label: { Label(sections.count == 1 ? tr("write it yourself") : s.one, systemImage: "plus") }.buttonStyle(ChipButton(rest: Theme.block)) } }
        }
    }
    /// What was searched for is probably its name.
    private func name(_ i: inout any Item) {
        let words = search.trimmingCharacters(in: .whitespaces); guard !words.isEmpty else { return }
        if var b = i as? Brewer { b.name = words; i = b } else if var g = i as? Grinder { g.name = words; i = g } else if var a = i as? Accessory { a.name = words; i = a } else if var v = i as? Vessel { v.name = words; i = v } else if var w = i as? Water { w.name = words; i = w }
    }
    private func row(_ p: Preset) -> some View {
        let mine = p.mine(in: library.parcel[type(of: p.item).kind])
        return Button {
            if let mine { if only != nil, !mine.isArchived { made(mine.id); dismiss() } else { editing = EditedThing(item: mine) } } else { editing = EditedThing(item: p.item) }
        } label: {
            HStack(spacing: 16) {
                BesidePicture(item: mine ?? p.item, size: DrawingStyle.pick) {
                    VStack(alignment: .leading, spacing: 2) { Text(p.name).font(.serif(.headline)); let l = ThingWords.line(p.item); if !l.isEmpty { Text(l).font(.footnote).foregroundStyle(.quiet) } }.multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0); Image(systemName: mine == nil ? "plus" : "checkmark").font(.body.weight(.semibold)).foregroundStyle(mine == nil ? Theme.ink : Theme.water).accessibilityLabel(mine == nil ? tr("add") : tr("you have it"))
            }
            .padding(.horizontal, 18).padding(.vertical, 11).frame(minHeight: 60).block().contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}

/// The form for whatever it is.
struct ThingEditor: View {
    let item: any Item
    var made: (UUID) -> Void = { _ in }
    var body: some View {
        if let g = item as? Grinder { GrinderEditor(item: g, made: made) }
        else if let b = item as? Brewer { if b.isMachine { MachineEditor(item: b, made: made) } else { BrewerEditor(item: b, made: made) } }
        else if let a = item as? Accessory { AccessoryEditor(item: a, made: made) }
        else if let v = item as? Vessel { VesselEditor(item: v, made: made) }
        else if let w = item as? Water { WaterEditor(item: w, made: made) }
    }
}

/// The thing drawn large with its name beside it, and what is known about it below.
private struct EditSheet<Fields: View>: View {
    let title: String, item: any Item
    @Binding var name: String
    /// Where its own photo goes. Water has none.
    var pictures: Binding<[Picture]?>?
    var canSave = true
    let save: ([UUID: Data]) async -> Void
    @ViewBuilder let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss
    @State private var fresh: [UUID: Data] = [:]
    @State private var reframes = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 18) {
                            if pictures?.wrappedValue?.isEmpty == false { Button { reframes = true } label: { ThingPicture(item: item, size: DrawingStyle.page, fresh: fresh) }.buttonStyle(.plain).accessibilityLabel(tr("your photo")).accessibilityHint(tr("zoom and move")) }
                            else { ThingPicture(item: item, size: DrawingStyle.page) }
                            HeadlineField(tr("name"), text: $name, style: .title)
                        }
                        if let pictures { PhotoChoice(pictures: pictures, fresh: $fresh, reframes: $reframes) }
                    }
                    .padding(20).block()
                    fields()
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(title).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { Task { await save(fresh); dismiss() } }.disabled(name.isEmpty || !canSave) } }
        }
        .tint(.ink)
    }
}

private struct GrinderEditor: View {
    @State var item: Grinder
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(title: tr("grinder"), item: item, name: $item.name, pictures: $item.pictures) { if await library.save(item, pictures: $0) { made(item.id) } } fields: {
            Block(tr("burrs")) {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.text(tr("burrs"), $item.burrs), .number(tr("size"), "mm", $item.burrDiameter), .text(tr("shape"), $item.burrGeometry)])
                    Text(tr("the same grinder with other burrs is best kept as another one, because its settings mean something else.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
            Block(tr("how it's set")) {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.long(tr("what its numbers mean"), $item.settingReference)])
                    SwitchBlock(tr("speed can change"), isOn: $item.adjustableSpeed) { HStack { Text(tr("range")).font(.subheadline).foregroundStyle(.quiet); Spacer(); SpanField(name: tr("speed"), unit: "rpm", span: $item.speedRange).font(.serif(.headline)) }.frame(minHeight: 44) }
                }
            }
            Block(tr("more")) { FactFields(fields: [.text(tr("model"), $item.model), .long(tr("notes"), $item.notes)]) }
        }
    }
}

private struct BrewerEditor: View {
    @State var item: Brewer
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(title: tr("brewer"), item: item, name: $item.name, pictures: $item.pictures) { if await library.save(item, pictures: $0) { made(item.id) } } fields: {
            VStack(alignment: .leading, spacing: 8) {
                ChipChoice(tr("how it lets the coffee out"), selection: Binding(get: { item.drains }, set: { item.drain = $0 }), options: [(.open, tr("by itself")), (.valve, tr("with a valve")), (.onCup, tr("when it stands on a cup")), (.plunger, tr("with a plunger")), (nil, tr("not said"))])
                Text(tr("a recipe can open and close a valve, or press, only on a brewer that does.")).font(.footnote).foregroundStyle(.quiet)
            }
            Block(tr("about it")) { FactFields(fields: (item.drains == nil || item.drains == .open ? [] : [.number(tr("holds while closed"), "g", Binding(get: { item.room }, set: { item.holds = $0 }))]) + [.text(tr("filter"), $item.filter), .text(tr("size"), $item.size), .text(tr("material"), $item.material), .text(tr("model"), $item.model), .long(tr("notes"), $item.notes)]) }
        }
    }
}

/// What a machine can do decides what a brew asks for. Each switch says so in plain words.
private struct MachineEditor: View {
    @State var item: Brewer
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    private var can: Binding<Abilities> { Binding(get: { item.can }, set: { item.abilities = $0 }) }
    var body: some View {
        EditSheet(title: tr("espresso machine", "title"), item: item, name: $item.name, pictures: $item.pictures) { if await library.save(item, pictures: $0) { made(item.id) } } fields: {
            VStack(alignment: .leading, spacing: 10) {
                Block(tr("what you can set")) {
                    SwitchList {
                        ability(tr("temperature"), can.setsTemperature) { range(tr("temperature"), "°C", can.temperature); heat }
                        ability(tr("pressure"), can.setsPressure) { Toggle(tr("by hand, with a lever"), isOn: can.isLever).frame(minHeight: 44); range(tr("pressure"), "bar", can.pressure) }
                        ability(tr("flow"), can.setsFlow) { EmptyView() }
                        ability(tr("pre-infusion"), can.setsPreinfusion) { range(tr("pre-infusion"), "s", can.preinfusion) }
                    }
                }
                Text(tr("a brew with this machine only asks for what is on here. older brews keep everything they have.")).font(.footnote).foregroundStyle(.quiet)
            }
            Block(tr("what can be measured")) {
                SwitchList {
                    ability(tr("a pressure sensor fits"), can.takesSensor) { Text(tr("such as the BOOKOO Espresso Monitor")).font(.footnote).foregroundStyle(.quiet).padding(.bottom, 8) }
                    ability(tr("it has its own gauge"), can.hasGauge) { EmptyView() }
                }
            }
            Block(tr("about it")) { FactFields(fields: [.text(tr("basket"), $item.basket), .number(tr("most in the cup"), "ml", can.most), .text(tr("model"), $item.model), .long(tr("notes"), $item.notes)]) }
        }
    }
    /// Some machines only know a few steps of heat, and some only keep the water of a kettle warm.
    private var heat: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(tr("the water comes from a kettle"), isOn: Binding(get: { item.takesKettle }, set: { can.wrappedValue.takesKettle = $0 })).frame(minHeight: 44)
            Toggle(tr("it only has a few steps"), isOn: Binding(get: { !item.heatLevels.isEmpty }, set: { can.wrappedValue.levels = $0 ? [HeatLevel(tr("low"), 85), HeatLevel(tr("high"), 95)] : [] }).animation(.snappy)).frame(minHeight: 44)
            let levels = item.heatLevels
            ForEach(levels.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    TextField("", text: Binding(get: { levels[i].name }, set: { var l = levels; l[i].name = $0; can.wrappedValue.levels = l }), prompt: Text(tr("its name")).foregroundStyle(.quiet)).font(.serif(.headline)).accessibilityLabel(tr("name of step \(i + 1)"))
                    LevelHeat(celsius: levels[i].celsius) { c in var l = levels; l[i].celsius = c; can.wrappedValue.levels = l }
                    Button(tr("remove"), systemImage: "minus.circle") { withAnimation(.snappy) { var l = levels; l.remove(at: i); can.wrappedValue.levels = l } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(minWidth: 44, minHeight: 44)
                }
            }
            if !levels.isEmpty { Button(tr("another step"), systemImage: "plus") { withAnimation(.snappy) { can.wrappedValue.levels = levels + [HeatLevel("", min((levels.last?.celsius ?? 85) + 5, 150))] } }.buttonStyle(ChipButton()).padding(.bottom, 8) }
        }
    }
    @ViewBuilder private func ability<V: View>(_ name: String, _ on: Binding<Bool>, @ViewBuilder _ more: () -> V) -> some View {
        Toggle(name, isOn: on.animation(.snappy)).frame(minHeight: 48)
        if on.wrappedValue { more().padding(.leading, 14) }
    }
    private func range(_ name: String, _ unit: String, _ span: Binding<Span?>) -> some View {
        HStack { Text(tr("from")).font(.subheadline).foregroundStyle(.quiet); Spacer(); SpanField(name: name, unit: unit, span: span).font(.serif(.headline)) }.frame(minHeight: 40)
    }
}

/// Degrees of one step. Taken when the field is left, so the steps don't change places while someone types.
private struct LevelHeat: View {
    let celsius: Double, take: (Double) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool
    var body: some View {
        HStack(spacing: 3) {
            Text(tr("about")).font(.footnote).foregroundStyle(.quiet)
            TextField("", text: $text).keyboardType(.decimalPad).focused($isFocused).multilineTextAlignment(.trailing).font(.serif(.headline)).frame(width: 48).accessibilityLabel(tr("degrees"))
            Text("°C").font(.footnote).foregroundStyle(.quiet)
        }
        .onAppear { text = Say.number(celsius) }
        .onChange(of: isFocused) { if !isFocused { if let v = Typed.number(text), (0...150).contains(v) { take(v) } else { text = Say.number(celsius) } } }
        .onDisappear { if isFocused, let v = Typed.number(text), (0...150).contains(v) { take(v) } }
    }
}

private struct AccessoryEditor: View {
    @State var item: Accessory
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        let isMeter = !item.isForBrewing, isPuck = item.part != nil, things: [any Item] = (item.use == .slowFeeder ? [] : library.parcel.brewers.filter { !$0.isArchived && (!isPuck || $0.isMachine) }) + (isPuck ? [] : library.parcel.grinders.filter { !$0.isArchived })
        EditSheet(title: tr("accessory"), item: item, name: $item.name, pictures: $item.pictures) { photo in
            if isMeter { item.isUsual = false; item.goesWith = [] }
            if item.goesWith.isEmpty { item.isUsual = false }
            if await library.save(item, pictures: photo) { made(item.id) }
        } fields: {
            ChipChoice(tr("it is a"), selection: $item.use, options: Accessory.Use.allCases.map { ($0, ThingWords.use($0)) })
            if isPuck { puck }
            if item.use == .slowFeeder {
                VStack(alignment: .leading, spacing: 10) {
                    DialRow { l in
                        NumberDial(name: tr("usual speed"), unit: "", value: Binding(get: { item.setting.flatMap(Typed.number) }, set: { item.setting = $0.map { Say.number($0, 2).keptSetting } }), step: 1, usual: 4, tone: .soft, isWide: l)
                        NumberDial(name: tr("beans"), unit: "g/s", value: $item.rate, step: 0.1, usual: 0.3, tone: .soft, isWide: l)
                    }
                    if item.rate != nil { SwitchBlock(tr("i measured that rate"), isOn: $item.rateIsMeasured) }
                }
            }
            if isMeter {
                if item.use == .colorMeter { FactFields(fields: [.text(tr("what its numbers are"), $item.scale)]) }
                Text(item.use == .tdsMeter ? tr("you can say that a strength was measured with it, on the page of a brew.") : tr("you can say that a roast color was measured with it, on the page of a bag.")).font(.footnote).foregroundStyle(.quiet)
            } else if !things.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Block(tr("used with")) {
                        FlowRow {
                            ForEach(things, id: \.id) { t in
                                let isOn = item.goesWith.contains { $0.id == t.id }
                                Button(t.title) { withAnimation(.snappy) { if isOn { item.goesWith.removeAll { $0.id == t.id } } else { item.goesWith.append(Link(id: t.id, name: t.title)) } } }.buttonStyle(ChipButton(isOn: isOn, rest: Theme.block)).accessibilityAddTraits(isOn ? .isSelected : [])
                            }
                        }
                    }
                    if !item.goesWith.isEmpty { SwitchBlock(tr("use it for every brew with \(item.goesWith.count == 1 ? item.goesWith[0].name : tr("those"))"), isOn: $item.isUsual) }
                    Text(tr("each brew writes down what was used and how it was set. you can change it for one brew.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
            FactFields(fields: (item.use == .slowFeeder || isMeter || isPuck ? [] : [.text(tr("usual setting"), $item.setting)]) + [.text(tr("model"), $item.model), .long(tr("notes"), $item.notes)])
        }
    }
}

private extension AccessoryEditor {
    /// The size of what goes into a portafilter, and where it sits.
    var puck: some View {
        VStack(alignment: .leading, spacing: 10) {
            DialRow { l in
                NumberDial(name: item.innerDiameter == nil ? tr("size") : tr("size at the top"), unit: "mm", value: $item.diameter, step: 1, usual: item.innerDiameter.map { $0 + 9 } ?? 58, tone: .soft, isWide: l)
                if item.use == .basket, item.innerDiameter != nil { NumberDial(name: tr("size at the bottom"), unit: "mm", value: $item.innerDiameter, step: 1, usual: 49, tone: .soft, isWide: l) }
            }
            if item.use == .basket {
                SwitchBlock(tr("it steps down to a smaller size"), isOn: Binding(get: { item.innerDiameter != nil }, set: { item.innerDiameter = $0 ? 49 : nil }))
                FactFields(fields: [.span(tr("for how much coffee"), "g", $item.doses)])
            } else { ChipChoice(tr("where it goes"), selection: Binding(get: { item.part }, set: { item.place = $0 == .top ? .top : .under }), options: [(.under, tr("under the coffee")), (.top, tr("on top of the coffee"))]) }
        }
    }
}

/// Something with a known empty weight, typed or read from the scale.
struct VesselEditor: View {
    @State var item: Vessel
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(title: tr("empty weight"), item: item, name: $item.name, pictures: $item.pictures, canSave: item.grams > 0) { if await library.save(item, pictures: $0) { made(item.id) } } fields: {
            ChipChoice(tr("it is a"), selection: $item.use, options: Vessel.Use.allCases.map { ($0, ThingWords.use($0)) })
            VStack(alignment: .leading, spacing: 10) {
                NumberDial(name: tr("weight when empty"), unit: "g", value: Binding(get: { item.grams > 0 ? item.grams : nil }, set: { item.grams = $0 ?? 0; item.isWeighed = false }), step: 0.1, tone: .soft, isMain: true)
                ScaleNow(ask: tr("take that")) { item.grams = $0; item.isWeighed = true }
                Text(item.isWeighed ? tr("weighed with your scale") : tr("put it on the scale empty and dry, and take the weight. or type it.")).font(.footnote).foregroundStyle(.quiet)
            }
            FactFields(fields: [.long(tr("notes"), $item.notes)])
        }
    }
}

/// What the scale says right now, and a button that takes it once it stands still.
struct ScaleNow: View {
    let ask: String
    let take: (Double) -> Void
    @Environment(Radio.self) private var radio
    @Environment(Preferences.self) private var preferences
    @State private var last: [(t: Double, g: Double)] = []
    #if DEBUG
    private var pretend: Double? { Rehearsals.value("-on-scale").flatMap(Double.init) }
    #else
    private let pretend: Double? = nil
    #endif
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let scales = radio.connections.filter { $0.model.weighs && $0.isFresh() }, c = scales.first { $0.id == preferences.activeScale } ?? scales.first
            let grams = pretend ?? c?.grams, isStill = pretend != nil || last.count > 4 && (last.map(\.g).max() ?? 0) - (last.map(\.g).min() ?? 0) <= 0.25
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("on the scale now")).font(.footnote).foregroundStyle(.quiet)
                    Text(grams.map { "\(Say.weight($0)) g" } ?? tr("no scale connected")).font(.serif(grams == nil ? .headline : .title2)).monospacedDigit()
                    if grams != nil { Text(isStill ? tr("steady") : tr("still moving")).font(.footnote).foregroundStyle(.quiet) }
                }
                Spacer(minLength: 0)
                if let grams { Button(ask) { take((grams * 10).rounded() / 10) }.buttonStyle(ChipButton(rest: Theme.paper)).disabled(!isStill || grams < 1) }
            }
            .padding(18).block().accessibilityElement(children: .contain)
            .onChange(of: context.date) { if let g = c?.grams { let t = steadyNow(); last.append((t, g)); last.removeAll { t - $0.t > 1.5 } } else { last = [] } }
        }
    }
}

private struct WaterEditor: View {
    @State var item: Water
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(title: tr("water"), item: item, name: $item.name) { _ in if await library.save(item) { made(item.id) } } fields: {
            VStack(alignment: .leading, spacing: 10) {
                DialRow { isLarge in
                    NumberDial(name: tr("general hardness"), unit: "", value: $item.hardness, step: 1, tone: .water, isWide: isLarge); NumberDial(name: tr("alkalinity"), unit: "", value: $item.alkalinity, step: 1, tone: .water, isWide: isLarge)
                }
                FactFields(fields: [.text(tr("counted as"), $item.basis)])
            }
            Block(tr("minerals")) {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.number(tr("calcium"), tr("mg/L"), $item.calcium), .number(tr("magnesium"), tr("mg/L"), $item.magnesium), .number(tr("bicarbonate"), tr("mg/L"), $item.bicarbonate), .number(tr("sodium"), tr("mg/L"), $item.sodium),
                                        .number(tr("potassium"), tr("mg/L"), $item.potassium), .number(tr("chloride"), tr("mg/L"), $item.chloride), .number(tr("sulfate"), tr("mg/L"), $item.sulfate), .number(tr("dissolved solids"), tr("mg/L"), $item.dissolvedSolids)])
                    Text(tr("leave empty what you don't know. nothing is worked out from the name.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
            Block(tr("more")) { FactFields(fields: [.long(tr("how to make it"), $item.recipe), .long(tr("notes"), $item.notes)]) }
        }
    }
}
