import Model
import SwiftUI

/// Grinders, brewers or waters: a list, and a form for each.
struct EquipmentScreen: View {
    let kind: ItemKind
    @Environment(Library.self) private var library
    @State private var showsArchived = false
    @State private var editing: Edited?
    struct Edited: Identifiable { let id = UUID(); let item: any Item }

    var body: some View {
        let all = library.parcel[kind], shown = all.filter { showsArchived || !$0.isArchived }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if shown.isEmpty { EmptyState(title: "none yet", text: "add what you have, so each brew remembers what it was made with.") }
                ForEach(shown, id: \.id) { i in
                    Button { editing = Edited(item: i) } label: {
                        HStack(spacing: 16) {
                            EquipmentShape(kind: kind).fill(.water, style: FillStyle(eoFill: true)).frame(width: 38, height: 38).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) { Text(i.title).font(.serif(.title3)); let l = Self.line(i); if !l.isEmpty { Text(l).font(.subheadline).foregroundStyle(.quiet) } }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
                        }
                        .padding(18).frame(minHeight: 82).block().contentShape(.rect(cornerRadius: 22)).opacity(i.isArchived ? 0.55 : 1)
                    }
                    .buttonStyle(.plain).itemMenu(i)
                }
                ArchivedToggle(count: all.filter(\.isArchived).count, isShown: $showsArchived)
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(Self.name(kind))
        .toolbar { ToolbarItem(placement: .primaryAction) { Menu("add", systemImage: "plus") { Button("add one", systemImage: "square.and.pencil") { editing = Edited(item: Self.blank(kind)) }; ImportButtons() } } }
        .sheet(item: $editing) { e in
            if let g = e.item as? Grinder { GrinderEditor(item: g) } else if let b = e.item as? Brewer { BrewerEditor(item: b) } else if let w = e.item as? Water { WaterEditor(item: w) }
        }
    }
    static func name(_ k: ItemKind) -> String { switch k { case .grinder: "grinders"; case .brewer: "brewers"; default: "water" } }
    private static func blank(_ k: ItemKind) -> any Item { switch k { case .grinder: Grinder(name: ""); case .brewer: Brewer(name: ""); default: Water(name: "") } }
    private static func line(_ i: any Item) -> String {
        if let g = i as? Grinder { return [g.burrs, g.burrDiameter.map { "\(Say.number($0)) mm" }, g.slowFeeder].compactMap { $0 }.joined(separator: ", ") }
        if let b = i as? Brewer { return [b.use == .other ? nil : b.use.rawValue, b.material, b.size, b.filter, b.basket].compactMap { $0 }.joined(separator: ", ") }
        if let w = i as? Water { return [w.hardness.map { "hardness \(Say.number($0))" }, w.alkalinity.map { "alkalinity \(Say.number($0))" }, w.basis].compactMap { $0 }.joined(separator: ", ") }
        return ""
    }
}

/// A new grinder, brewer or water, from wherever it was missed.
struct EquipmentEditor: View {
    let kind: ItemKind
    let made: (UUID) -> Void
    var body: some View {
        switch kind { case .grinder: GrinderEditor(item: Grinder(name: ""), made: made); case .brewer: BrewerEditor(item: Brewer(name: ""), made: made); default: WaterEditor(item: Water(name: ""), made: made) }
    }
}

/// The thing drawn large with its name beside it, and what is known about it below.
private struct EditSheet<Fields: View>: View {
    let kind: ItemKind
    @Binding var name: String
    let save: () async -> Void
    @ViewBuilder let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 18) {
                        EquipmentShape(kind: kind).fill(.water, style: FillStyle(eoFill: true)).frame(width: 64, height: 64).accessibilityHidden(true)
                        HeadlineField("name", text: $name, style: .title)
                    }
                    .padding(20).block()
                    fields()
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(kind.rawValue).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("save") { Task { await save(); dismiss() } }.disabled(name.isEmpty) } }
        }
        .tint(.ink)
    }
}

private struct GrinderEditor: View {
    @State var item: Grinder
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(kind: .grinder, name: $item.name) { if await library.save(item) { made(item.id) } } fields: {
            Block("burrs") {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.text("burrs", $item.burrs), .number("size", "mm", $item.burrDiameter), .text("shape", $item.burrGeometry)])
                    Text("the same grinder with other burrs is best kept as another one, because its settings mean something else.").font(.footnote).foregroundStyle(.quiet)
                }
            }
            Block("how it's set") {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.long("what its numbers mean", $item.settingReference), .text("slow feeder", $item.slowFeeder)])
                    SwitchBlock("speed can change", isOn: $item.adjustableSpeed) { HStack { Text("range").font(.subheadline).foregroundStyle(.quiet); Spacer(); SpanField(name: "speed", unit: "rpm", span: $item.speedRange).font(.serif(.headline)) }.frame(minHeight: 44) }
                }
            }
            Block("more") { FactFields(fields: [.text("model", $item.model), .long("notes", $item.notes)]) }
        }
    }
}

private struct BrewerEditor: View {
    @State var item: Brewer
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(kind: .brewer, name: $item.name) { if await library.save(item) { made(item.id) } } fields: {
            ChipChoice("for", selection: $item.use, options: [(.filter, "filter"), (.espresso, "espresso"), (.other, "other")])
            Block("about it") {
                FactFields(fields: [.text("filter", $item.filter)] + (item.use == .espresso ? [.text("basket", $item.basket)] : []) + [.text("material", $item.material), .text("size", $item.size), .text("model", $item.model), .words("accessories", $item.accessories), .long("notes", $item.notes)])
            }
        }
    }
}

private struct WaterEditor: View {
    @State var item: Water
    var made: (UUID) -> Void = { _ in }
    @Environment(Library.self) private var library
    var body: some View {
        EditSheet(kind: .water, name: $item.name) { if await library.save(item) { made(item.id) } } fields: {
            VStack(alignment: .leading, spacing: 10) {
                DialRow { isLarge in
                    NumberDial(name: "general hardness", unit: "", value: $item.hardness, step: 1, tone: .water, isWide: isLarge); NumberDial(name: "alkalinity", unit: "", value: $item.alkalinity, step: 1, tone: .water, isWide: isLarge)
                }
                FactFields(fields: [.text("counted as", $item.basis)])
            }
            Block("minerals") {
                VStack(alignment: .leading, spacing: 10) {
                    FactFields(fields: [.number("calcium", "mg/L", $item.calcium), .number("magnesium", "mg/L", $item.magnesium), .number("bicarbonate", "mg/L", $item.bicarbonate), .number("sodium", "mg/L", $item.sodium),
                                        .number("potassium", "mg/L", $item.potassium), .number("chloride", "mg/L", $item.chloride), .number("sulfate", "mg/L", $item.sulfate), .number("dissolved solids", "mg/L", $item.dissolvedSolids)])
                    Text("leave empty what you don't know. nothing is worked out from the name.").font(.footnote).foregroundStyle(.quiet)
                }
            }
            Block("more") { FactFields(fields: [.long("how to make it", $item.recipe), .long("notes", $item.notes)]) }
        }
    }
}
