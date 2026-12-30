import Brewing
import Devices
import Model
import SwiftUI

extension BrewWords {
    static func trouble(_ t: StrengthTrouble) -> String {
        switch t {
        case .noLiquid: "the meter found nothing to measure. put a few drops on it and try again"
        case .outOfRange: "that can't be a strength. clean the meter, set it to zero with water and measure again"
        case .failed: "the meter couldn't measure it. try again"
        }
    }
    /// Why a weight of the cup looks wrong, and what to do about it.
    static func doubt(_ d: CupWeight.Doubt, water: Double?, vessel: String) -> String {
        switch d {
        case .lighterThanEmpty: "that's less than \(vessel) weighs empty. take everything off, set the scale to zero, and put it back on."
        case .nothing: "that's \(vessel) with nothing in it."
        case .moreThanWater: "that's more coffee than water went in\(water.map { ", which was \(Say.weight($0)) g" } ?? ""). is the dripper still on top, or is it another server?"
        case .almostAllWater: "that's nearly all of the water, and the grounds always keep some. is the dripper still on top?"
        case .littleForWater: "that's little for \(water.map { "\(Say.weight($0)) g of" } ?? "the") water. was the scale at zero before you put it on?"
        }
    }
}

/// How much coffee there is and how strong it is. Both are optional, and only both together give an extraction.
struct CupFields: View {
    @Binding var brew: Brew
    @Environment(Library.self) private var library
    @Environment(Radio.self) private var radio
    var body: some View {
        let meters = library.parcel.accessories.filter { $0.use == .tdsMeter && !$0.isArchived }, live = radio.connections.filter { $0.model.measuresStrength && !$0.strengths.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            DialRow { isLarge in
                NumberDial(name: brew.method.weighsBeverage ? "in the cup, if the scale was wrong" : "coffee in the cup", unit: "g", value: Binding(get: { brew.beverage }, set: { if $0 != brew.beverage { brew.beverage = $0; brew.cupWeight = nil } }), step: 0.1, usual: brew.finalWeight.map { brew.method.weighsBeverage ? $0 : max($0 - (brew.dose ?? 15) * 2, 0) }, tone: .soft, isWide: isLarge)
                NumberDial(name: "strength (TDS)", unit: "%", value: Binding(get: { brew.tds }, set: { v in if v != brew.tds { brew.tds = v; if v == nil { brew.tdsMeter = nil } else if brew.tdsMeter == nil, meters.count == 1 { brew.tdsMeter = Link(id: meters[0].id, name: meters[0].name) } } }), step: 0.01, usual: brew.method.weighsBeverage ? 8 : 1.35, isWide: isLarge)
            }
            ForEach(live) { c in
                VStack(alignment: .leading, spacing: 8) {
                    Text("measured with \(c.name). touch the one that belongs to this brew").font(.footnote).foregroundStyle(.quiet)
                    FlowRow { ForEach(c.strengths.suffix(4).reversed()) { s in
                        Button("\(Say.number(s.percent, 2)) % at \(s.at.formatted(date: .omitted, time: .shortened).lowercased())") { brew.tds = s.percent; brew.tdsMeter = Link(id: library.parcel.devices.first { $0.peripheral == c.id }?.id, name: c.name) }
                            .buttonStyle(ChipButton(isOn: brew.tds == s.percent && brew.tdsMeter?.name == c.name))
                    } }
                }
            }
            if brew.tds != nil, !meters.isEmpty || brew.tdsMeter != nil {
                MenuField("measured with", value: brew.tdsMeter?.name) {
                    ForEach(meters) { m in Button(m.name) { brew.tdsMeter = Link(id: m.id, name: m.name) } }
                    Button("not said") { brew.tdsMeter = nil }
                }
            }
            if let e = brew.extraction { Text("extraction yield \(Say.number(e)) %, calculated").foregroundStyle(.quiet) }
            else if brew.tds != nil, brew.beverage == nil, !brew.method.weighsBeverage { Text("with the weight of the coffee in the cup, the app can work out the extraction too.").font(.footnote).foregroundStyle(.quiet) }
        }
    }
}

/// The way to the page where a full server becomes the coffee in it.
struct CupButton: View {
    @Binding var brew: Brew
    @State private var isOpen = false
    var body: some View {
        PageField("coffee in the cup", value: brew.beverage.map { "\(Say.weight($0)) g" } ?? "weigh it in the server or cup") { isOpen = true }
            .sheet(isPresented: $isOpen) { CupSheet(brew: brew) { cup in brew.cupWeight = cup; brew.beverage = (cup.beverage * 10).rounded() / 10 } type: { brew.cupWeight = nil; brew.beverage = $0 } }
    }
}

/// The full server less the empty one is the coffee. The scale can't see that during a pour-over.
struct CupSheet: View {
    let brew: Brew
    let save: (CupWeight) -> Void
    let type: (Double) -> Void
    @Environment(Library.self) private var library
    @Environment(Preferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @State private var full: Double?
    @State private var vessel: UUID?
    /// The scale was set to zero with the empty server on it, so what it shows is the coffee.
    @State private var isZeroed = false
    @State private var isAdding = false
    @State private var isTyping = false
    @State private var typed: Double?

    private var vessels: [Vessel] { library.parcel.vessels.filter { !$0.isArchived && $0.use != .portafilter && $0.use != .brewer } }
    private var cup: CupWeight? {
        guard let full else { return nil }
        if isZeroed { return CupWeight(full: full, empty: 0) }
        return library.vessel(vessel).map { CupWeight(vessel: Link(id: $0.id, name: $0.name), full: full, empty: $0.grams) }
    }

    var body: some View {
        let water = brew.finalWeight, doubt = cup?.doubt(water: water, dose: brew.dose), isWrong = doubt == .lighterThanEmpty || doubt == .nothing
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if isTyping {
                        NumberDial(name: "coffee in the cup", unit: "g", value: $typed, step: 0.1, tone: .soft, isMain: true)
                        if let t = typed, let water, t > water + 0.5 { Text(BrewWords.doubt(.moreThanWater, water: water, vessel: "it")).foregroundStyle(.alert) }
                        Button("weigh it instead") { withAnimation { isTyping = false } }.buttonStyle(ChipButton())
                    } else {
                        // Once there is an answer it comes first, so nobody has to look for it.
                        if let cup { result(cup, doubt, isWrong, water) } else { Text("take the dripper off. set the scale to zero with nothing on it, then put the full server or cup back.").font(.serif(.title3)) }
                        VStack(alignment: .leading, spacing: 10) {
                            ScaleNow(ask: full == nil ? "take that" : "take it again") { g in withAnimation(.snappy) { full = g } }
                            NumberDial(name: "all of it on the scale", unit: "g", value: $full, step: 0.1, isWide: true)
                        }
                        Block("what is it in?") {
                            VStack(alignment: .leading, spacing: 10) {
                                FlowRow {
                                    ForEach(vessels) { v in Button("\(v.name), \(Say.weight(v.grams)) g") { vessel = v.id; isZeroed = false }.buttonStyle(ChipButton(isOn: !isZeroed && vessel == v.id)) }
                                    Button("the scale was at zero with it on") { isZeroed.toggle() }.buttonStyle(ChipButton(isOn: isZeroed))
                                    Button("weigh another", systemImage: "plus") { isAdding = true }.buttonStyle(ChipButton())
                                }
                                if vessels.isEmpty { Text(full == nil ? "first weigh it full. then pour the coffee out and weigh it empty with “weigh another”. ladera remembers it for next time." : "the full weight is kept here. pour the coffee out and weigh it empty with “weigh another”.").font(.footnote).foregroundStyle(.quiet) }
                            }
                        }
                        Button("type it instead") { withAnimation { isTyping = true } }.buttonStyle(ChipButton())
                    }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle("coffee in the cup").navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button(doubt == nil || isWrong || isTyping ? "save it with this brew" : "it's right, save it") {
                    if isTyping { if let typed { type(typed) } } else if let cup { if let v = cup.vessel?.id { preferences.lastVessel = v }; save(cup) }
                    dismiss()
                }
                .buttonStyle(BigButton()).disabled(isTyping ? (typed ?? 0) < 1 : cup == nil || isWrong).column().padding(.vertical, 10).background(.paper)
            }
            .sheet(isPresented: $isAdding) { VesselEditor(item: Vessel(name: "", use: .server, grams: 0)) { vessel = $0; isZeroed = false } }
        }
        .tint(.ink)
        .onAppear {
            guard vessel == nil else { return }
            vessel = library.vessel(brew.cupWeight?.vessel?.id)?.id ?? vessels.first { $0.id == preferences.lastVessel }?.id ?? (vessels.count == 1 ? vessels[0].id : nil)
            full = brew.cupWeight?.full; if let c = brew.cupWeight, c.vessel == nil { isZeroed = true }
        }
    }

    private func result(_ cup: CupWeight, _ doubt: CupWeight.Doubt?, _ isWrong: Bool, _ water: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("coffee in the cup").font(.subheadline)
            Text(isWrong ? "–" : "\(Say.weight(cup.beverage)) g").font(.number(64)).lineLimit(1).minimumScaleFactor(0.5)
            if let water { Text("\(Say.weight(water)) g of water went in" + (isWrong || cup.beverage > water ? "" : ". the grounds kept \(Say.weight(water - cup.beverage)) g")).font(.subheadline) }
            if let d = brew.dose, d > 0, !isWrong { Text("1 g of coffee made \(Say.number(cup.beverage / d)) g in the cup").font(.subheadline) }
            if let doubt { Label(BrewWords.doubt(doubt, water: water, vessel: cup.vessel.map { "“\($0.name)”" } ?? "it"), systemImage: "exclamationmark.triangle").labelStyle(.titleAndIcon).padding(.top, 6) }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).block(.soft, corner: 24).accessibilityElement(children: .combine)
    }
}
