import Brewing
import Devices
import Model
import SwiftUI

extension BrewWords {
    static func trouble(_ t: StrengthTrouble) -> String {
        switch t {
        case .noLiquid: tr("the meter found nothing to measure. put a few drops on it and try again")
        case .outOfRange: tr("that can't be a strength. clean the meter, set it to zero with water and measure again")
        case .failed: tr("the meter couldn't measure it. try again")
        }
    }
    /// Why a weight of the cup looks wrong, and what to do about it.
    static func doubt(_ d: CupWeight.Doubt, water: Double?, vessel: String) -> String {
        switch d {
        case .lighterThanEmpty: tr("that's less than \(vessel) weighs empty. take everything off, set the scale to zero, and put it back on.")
        case .nothing: tr("that's \(vessel) with nothing in it.")
        case .moreThanWater: tr("that's more coffee than water went in\(water.map { tr(", which was \(Say.weight($0)) g") } ?? ""). is the dripper still on top, or is it another server?")
        case .almostAllWater: tr("that's nearly all of the water, and the grounds always keep some. is the dripper still on top?")
        case .littleForWater: tr("that's little for \(water.map { tr("\(Say.weight($0)) g of") } ?? tr("the")) water. was the scale at zero before you put it on?")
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
                NumberDial(name: brew.method.weighsBeverage ? tr("corrected weight") : tr("coffee in the cup"), unit: "g", value: Binding(get: { brew.beverage }, set: { if $0 != brew.beverage { brew.beverage = $0; brew.cupWeight = nil } }), step: 0.1, usual: brew.finalWeight.map { brew.method.weighsBeverage ? $0 : max($0 - (brew.dose ?? 15) * 2, 0) }, tone: .soft, isWide: isLarge)
                NumberDial(name: tr("strength (TDS)"), unit: "%", value: Binding(get: { brew.tds }, set: { v in if v != brew.tds { brew.tds = v; if v == nil { brew.tdsMeter = nil } else if brew.tdsMeter == nil, meters.count == 1 { brew.tdsMeter = Link(id: meters[0].id, name: meters[0].name) } } }), step: 0.01, usual: brew.method.weighsBeverage ? 8 : 1.35, isWide: isLarge)
            }
            ForEach(live) { c in
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("measured with \(c.name). touch the one that belongs to this brew")).font(.footnote).foregroundStyle(.quiet)
                    FlowRow { ForEach(c.strengths.suffix(4).reversed()) { s in
                        Button(tr("\(Say.number(s.percent, 2)) % at \(s.at.formatted(date: .omitted, time: .shortened).lowercased())")) { brew.tds = s.percent; brew.tdsMeter = Link(id: library.parcel.devices.first { $0.peripheral == c.id }?.id, name: c.name) }
                            .buttonStyle(ChipButton(isOn: brew.tds == s.percent && brew.tdsMeter?.name == c.name))
                    } }
                }
            }
            if brew.tds != nil, !meters.isEmpty || brew.tdsMeter != nil {
                MenuField(tr("measured with"), value: brew.tdsMeter?.name) {
                    ForEach(meters) { m in Button(m.name) { brew.tdsMeter = Link(id: m.id, name: m.name) } }
                    Button(tr("not said")) { brew.tdsMeter = nil }
                }
            }
            if let e = brew.extraction { Text(tr("extraction yield \(Say.number(e)) %, calculated")).foregroundStyle(.quiet) }
            else if brew.tds != nil, brew.beverage == nil, !brew.method.weighsBeverage { Text(tr("with the weight of the coffee in the cup, the app can work out the extraction too.")).font(.footnote).foregroundStyle(.quiet) }
        }
    }
}

/// The way to the page where a full server becomes the coffee in it.
struct CupButton: View {
    @Binding var brew: Brew
    @State private var isOpen = false
    var body: some View {
        PageField(tr("coffee in the cup"), value: brew.beverage.map { "\(Say.weight($0)) g" } ?? tr("weigh it in the server or cup")) { isOpen = true }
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
        let water = brew.finalWeight.map { $0 + brew.besides }, doubt = cup?.doubt(water: water, dose: brew.dose), isWrong = doubt == .lighterThanEmpty || doubt == .nothing
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if isTyping {
                        NumberDial(name: tr("coffee in the cup"), unit: "g", value: $typed, step: 0.1, tone: .soft, isMain: true)
                        if let t = typed, let water, t > water + 0.5 { Text(BrewWords.doubt(.moreThanWater, water: water, vessel: tr("it", "vessel"))).foregroundStyle(.alert) }
                        Button(tr("weigh it instead")) { withAnimation { isTyping = false } }.buttonStyle(ChipButton())
                    } else {
                        // Once there is an answer it comes first, so nobody has to look for it.
                        if let cup { result(cup, doubt, isWrong, water) } else { Text(tr("take the dripper off. set the scale to zero with nothing on it, then put the full server or cup back.")).font(.serif(.title3)) }
                        VStack(alignment: .leading, spacing: 10) {
                            ScaleNow(ask: full == nil ? tr("take that") : tr("take it again")) { g in withAnimation(.snappy) { full = g } }
                            NumberDial(name: tr("all of it on the scale"), unit: "g", value: $full, step: 0.1, isWide: true)
                        }
                        Block(tr("what is it in?")) {
                            VStack(alignment: .leading, spacing: 10) {
                                FlowRow {
                                    ForEach(vessels) { v in Button("\(v.name), \(Say.weight(v.grams)) g") { vessel = v.id; isZeroed = false }.buttonStyle(ChipButton(isOn: !isZeroed && vessel == v.id)) }
                                    Button(tr("the scale was at zero with it on")) { isZeroed.toggle() }.buttonStyle(ChipButton(isOn: isZeroed))
                                    Button(tr("weigh another"), systemImage: "plus") { isAdding = true }.buttonStyle(ChipButton())
                                }
                                if vessels.isEmpty { Text(full == nil ? tr("first weigh it full. then pour the coffee out and weigh it empty with “weigh another”. ladera remembers it for next time.") : tr("the full weight is kept here. pour the coffee out and weigh it empty with “weigh another”.")).font(.footnote).foregroundStyle(.quiet) }
                            }
                        }
                        Button(tr("type it instead")) { withAnimation { isTyping = true } }.buttonStyle(ChipButton())
                    }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("coffee in the cup")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button(doubt == nil || isWrong || isTyping ? tr("save it with this brew") : tr("it's right, save it")) {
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
            Text(tr("coffee in the cup")).font(.subheadline)
            Text(isWrong ? "–" : "\(Say.weight(cup.beverage)) g").font(.number(64)).lineLimit(1).minimumScaleFactor(0.5)
            if let water { Text(tr("\(Say.weight(water)) g of water went in") + (isWrong || cup.beverage > water ? "" : tr(". the grounds kept \(Say.weight(water - cup.beverage)) g"))).font(.subheadline) }
            if let d = brew.dose, d > 0, !isWrong { Text(tr("1 g of coffee made \(Say.number(cup.beverage / d)) g in the cup")).font(.subheadline) }
            if let doubt { Label(BrewWords.doubt(doubt, water: water, vessel: cup.vessel.map { "“\($0.name)”" } ?? tr("it", "vessel")), systemImage: "exclamationmark.triangle").labelStyle(.titleAndIcon).padding(.top, 6) }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).block(.soft, corner: 24).accessibilityElement(children: .combine)
    }
}

// MARK: - Water for afterwards

/// A recipe that is thinned at the end isn't done when the brewer is empty. Gone once it's said what went in.
struct LaterWater: View {
    @Binding var brew: Brew
    @State private var isOpen = false
    var body: some View {
        if let wanted = brew.recipe?.addedWater, wanted > 0, brew.addedWater == nil, !brew.method.weighsBeverage {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) { Text(tr("now add \(Say.number(wanted)) g of water")).font(.serif(.title2)); Text(tr("to the coffee in the server, not to the brewer")).font(.subheadline) }
                FlowRow {
                    Button(tr("pour it on the scale")) { isOpen = true }.buttonStyle(ChipButton(isOn: true))
                    Button(tr("i didn't add any")) { withAnimation { brew.addedWater = Weighed(0, isMeasured: false) } }.buttonStyle(ChipButton(rest: Theme.paper))
                }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading).block(.soft)
            .sheet(isPresented: $isOpen) { LaterWaterSheet(wanted: wanted) { w in withAnimation { brew.addedWater = w } } }
        }
    }
}

/// The server on the scale, and water poured in up to a line.
struct LaterWaterSheet: View {
    let wanted: Double
    let save: (Weighed) -> Void
    @Environment(Radio.self) private var radio
    @Environment(Preferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    /// What the scale said when the counting began.
    @State private var from: Double?
    @State private var typed: Double?
    #if DEBUG
    private var pretend: Double? { Rehearsals.value("-on-scale").flatMap(Double.init) }
    #else
    private let pretend: Double? = nil
    #endif
    private var onScale: Double? { let all = radio.connections.filter { $0.model.weighs && $0.isFresh() }; return pretend ?? (all.first { $0.id == preferences.activeScale } ?? all.first)?.grams }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let now = onScale, added = from.flatMap { f in now.map { max($0 - f, 0) } }
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        glass(added, now)
                        if now == nil {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tr("no scale is connected. say how much you added.")).font(.footnote).foregroundStyle(.quiet)
                                NumberDial(name: tr("water added after"), unit: "g", value: Binding(get: { typed ?? wanted }, set: { typed = $0 ?? 0 }), step: 5, isWide: true)
                            }
                        } else if from != nil { Button(tr("count from here again")) { from = now }.buttonStyle(ChipButton()) }
                        Text(tr("strength is measured in the finished drink, so stir first and measure after this water is in.")).font(.footnote).foregroundStyle(.quiet)
                    }
                    .column().padding(.vertical, 12)
                }
                .safeAreaInset(edge: .bottom) {
                    Button(now == nil ? tr("\(Say.number(typed ?? wanted)) g went in") : from == nil ? tr("the server is on the scale") : tr("that's in")) {
                        if now == nil { save(Weighed(typed ?? wanted, isMeasured: false)); dismiss() }
                        else if from == nil { from = now }
                        else if let added { save(Weighed((added * 10).rounded() / 10, isMeasured: true)); dismiss() }
                    }
                    .buttonStyle(BigButton()).disabled(from != nil && now != nil && (added ?? 0) < 1).column().padding(.vertical, 10).background(.paper)
                }
            }
            .page().navigationTitle(tr("water added after")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
        }
        .tint(.ink)
        #if DEBUG
        .onAppear { from = Rehearsals.value("-from").flatMap(Double.init) }
        #endif
    }

    private func glass(_ added: Double?, _ now: Double?) -> some View {
        let part = min(max((added ?? 0) / max(wanted, 1), 0), 1.08), rest = wanted - (added ?? 0), isOver = rest < -5
        return VStack(alignment: .leading, spacing: 4) {
            Text(tr("to \(Say.number(wanted))")).font(.number(34))
            Spacer(minLength: 0)
            Text(added.map { "\(Say.weight($0)) g" } ?? tr("take the brewer off,\nput the server on the scale")).font(.number(added == nil ? 26 : 72)).lineLimit(2).minimumScaleFactor(0.5)
            if added != nil { Text(isOver ? tr("\(Say.weight(-rest)) g more than the recipe") : rest < 0.5 ? tr("that's it") : tr("\(Say.weight(rest)) to go")).font(.number(22)) }
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 300, alignment: .leading)
        .background(alignment: .bottom) { GeometryReader { g in VStack(spacing: 0) { Spacer(minLength: 0); Rectangle().fill(.soft).frame(height: g.size.height * 0.8 * part) }.overlay(alignment: .top) { Rectangle().fill(.ink).frame(height: 3).offset(y: g.size.height * 0.2) } } }
        .background(.field).clipShape(.rect(cornerRadius: 24)).animation(.linear(duration: 0.12), value: part)
        .accessibilityElement(children: .combine)
    }
}
