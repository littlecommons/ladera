import Brewing
import Model
import Storage
import SwiftUI

/// A brew from choosing to tasting, over the whole screen.
struct BrewFlow: View {
    @State var plan: BrewPlan
    var choosesRecipe = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(Radio.self) private var radio
    @Environment(Preferences.self) private var preferences
    @State private var session: Session?
    @State private var finished: Brew?

    var body: some View {
        ZStack {
            if let finished { AfterBrew(brewID: finished.id, keepGoing: session?.phase == .finished ? { reopen() } : nil, again: { again($0, finished.simulated) }) { dismiss() } }
            else if let session { LiveScreen(session: session, leave: { leave() }).transition(.opacity) }
            else { PrepareScreen(plan: $plan, begin: begin, close: { dismiss() }, isChoosingRecipe: choosesRecipe) }
        }
        .onChange(of: session?.phase) { _, phase in if phase == .finished { Task { await keep() } } }
        .onDisappear { session?.close() }
        #if DEBUG
        .task { if Rehearsals.has("-begin") { begin() } }
        #endif
    }

    private func begin() {
        var plan = plan; plan.recipe = plan.used; plan.amount = nil
        Task { [plan] in
            var recording: Recording?
            if case .replay(let id) = plan.source { recording = await library.recording(id) }
            let s = Session(plan: plan, library: library, radio: radio, preferences: preferences, replaying: recording)
            s.open()
            #if DEBUG
            if let x = Rehearsals.value("-speed").flatMap(Double.init) { s.speed = x }
            if let x = Rehearsals.value("-at").flatMap(Double.init) { s.skip(to: x) }
            s.isFrozen = Rehearsals.has("-freeze")
            #endif
            withAnimation(.easeInOut(duration: 0.35)) { session = s }
        }
    }

    /// Saved at once, so nothing depends on a button pressed with wet hands. It can be deleted from the next screen.
    private func keep() async {
        guard let session, finished == nil else { return }
        let brew = session.brew
        await library.keep(brew, session.run.recording)
        session.close()
        try? await Task.sleep(for: .seconds(0.6))
        withAnimation(.easeInOut(duration: 0.4)) { finished = brew }
    }

    private func again(_ next: BrewPlan, _ wasSimulated: Bool) {
        var p = next; if wasSimulated { p.source = .simulated }
        withAnimation { plan = p; session = nil; finished = nil }
    }

    private func reopen() {
        guard let session else { return }
        session.keepGoing(); session.open()
        withAnimation { finished = nil }
    }

    private func leave() { session?.close(); Library.journal.discard(); session = nil; if plan.source != .devices { plan.source = .devices }; dismiss() }
}

extension Library {
    /// Stores a finished brew with its graph, and takes its dose from the bag. Simulated brews use no coffee.
    func keep(_ brew: Brew, _ recording: Recording) async {
        guard var changes = try? [Change.save(brew), .save(recording, for: brew.id)] else { return }
        if !brew.simulated, var coffee = coffee(brew.coffee?.id) {
            coffee.recordBrew(brew.id, grams: brew.dose, bag: brew.coffee?.bag, container: brew.coffee?.container)
            if let c = try? Change.save(coffee) { changes.append(c) }
        }
        if await apply(changes) { Library.journal.discard() }
    }
}

// MARK: - Prepare

/// Everything to have ready, on one screen. The recipe fills it in and any of it can be changed for this brew alone.
struct PrepareScreen: View {
    @Binding var plan: BrewPlan
    let begin: () -> Void, close: () -> Void
    @Environment(Library.self) private var library
    @Environment(Radio.self) private var radio
    @Environment(Preferences.self) private var preferences
    @State var isChoosingRecipe = false
    @State private var isChoosingCoffee = false

    private var scale: Connection? { let s = radio.connections.filter { !$0.model.measuresPressure }; return s.first { $0.id == preferences.activeScale && $0.isLive } ?? s.first(where: \.isLive) ?? s.first }
    private var sensor: Connection? { radio.connections.first { $0.model.measuresPressure } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    recipeBlock
                    coffeeBlock
                    amounts
                    EquipmentBlock(choices: SetupChoices(setup: $plan.setup, grinder: $plan.grinder, brewer: $plan.brewer, water: $plan.water, library: library))
                    source
                    if let problems = plan.used?.problems(), !problems.isEmpty {
                        VStack(alignment: .leading, spacing: 4) { ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.subheadline) } }.foregroundStyle(.alert)
                    }
                }
                .column().padding(.vertical, 12).padding(.bottom, 90)
            }
            .page()
            .safeAreaInset(edge: .bottom) {
                Button(startWords) { begin() }.buttonStyle(BigButton()).column().padding(.vertical, 10).background(.paper)
            }
            .navigationTitle("brew").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("close", systemImage: "xmark", action: close) } }
            .navigationDestination(isPresented: $isChoosingRecipe) { RecipePicker(selected: plan.recipe?.id) { r in var p = BrewPlan(recipe: r, in: library); p.source = plan.source; if r == nil { p.change(to: plan.kind, in: library) }; if let c = plan.coffee, r?.coffee == nil { p.coffee = c; p.chooseBag(in: library) }; plan = p; isChoosingRecipe = false } }
            .sheet(isPresented: $isChoosingCoffee) { CoffeePicker(selected: plan.coffee) { id in plan.coffee = id; plan.chooseBag(in: library) } }
        }
        .tint(.ink)
    }

    private var startWords: String {
        switch plan.source { case .simulated: "start a simulated brew"; case .clock: "start"; case .replay: "replay it"; case .devices: scale?.isLive == true || sensor?.isLive == true ? "ready" : "start without a scale" }
    }

    /// The recipe's hill. Without a recipe the water is flat and says what kind of brew it is.
    private var recipeBlock: some View {
        let r = plan.used
        return VStack(spacing: 0) {
            Button { isChoosingRecipe = true } label: {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r?.name ?? "no recipe").font(.serif(.title2)).multilineTextAlignment(.leading)
                        Text(r.map { $0.version > 1 ? "version \($0.version)" : $0.brewKind.words } ?? "the app only watches and writes down").foregroundStyle(.ink)
                    }
                    .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, r == nil ? 16 : 10).padding(.trailing, 20)
                    if let r { RecipeShape(recipe: r).fill(.water).frame(height: 64) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).padding(20).accessibilityHidden(true) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("chooses another recipe")
            if r == nil { KindBand(kind: plan.kind) { plan.change(to: $0, in: library) } }
        }
        .block()
    }

    private var coffeeBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isChoosingCoffee = true } label: {
                HStack(spacing: 14) {
                    let c = library.coffee(plan.coffee)
                    ZStack { if let p = c?.pictures.first { PictureView(id: p.id, side: 80) } else if let c { NoPicture(name: c.name, fill: Theme.block) } else { Theme.block; Image(systemName: "plus").font(.title3) } }
                        .frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c?.name ?? "which coffee?").font(.serif(.headline))
                        if let r = c?.roaster { Text(r).font(.subheadline).foregroundStyle(.quiet) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("chooses the coffee")
            if let c = library.coffee(plan.coffee), !c.openBags.isEmpty {
                FlowRow {
                    SourceMenu(coffee: c, bag: plan.bag, container: plan.container, isChip: true) { b, k in
                        if let b, let k { plan.take(k, of: b) } else { plan.bag = b?.id; plan.container = nil }
                    }
                    if let age = c[bag: plan.bag]?.age(of: plan.container) { Text(BagWords.age(age)).font(.subheadline).foregroundStyle(.quiet).frame(minHeight: 44).accessibilityLabel("since roast, \(BagWords.age(age))") }
                }
                .padding(.top, 10)
            }
        }
    }
    /// What was different the last time, one touch away.
    @ViewBuilder private var lastTime: some View {
        if let b = library.lastBrew(recipe: plan.recipe?.id, coffee: plan.coffee) ?? library.lastBrew(recipe: plan.recipe?.id), plan.recipe != nil, let words = plan.different(from: b) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) { Text("last time, \(Say.day(b.started))\(b.tasting?.enjoyment.map { ", you gave it \(Say.number($0))" } ?? "")").font(.footnote).foregroundStyle(.quiet); Text(words).font(.subheadline.weight(.medium)) }
                Spacer(minLength: 0)
                Button("use that") { withAnimation { plan.use(b, in: library) } }.buttonStyle(ChipButton(rest: Theme.block))
            }
            .padding(.bottom, 6)
        }
    }

    /// Grind first and largest, because it changes most. Then what goes in, in the colours of coffee and water.
    private var amounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            lastTime
            GrindDial(grind: $plan.setup.grind, usual: usualGrind, note: library.grinder(plan.grinder).map { "on \($0.name)" })
            DialRow { isLarge in
                NumberDial(name: "coffee", unit: "g", value: $plan.dose, step: 0.1, usual: library.usualDose(plan.coffee), tone: .soft, isWide: isLarge)
                if plan.recipe?.output != nil {
                    let ratio = plan.dose.flatMap { d in plan.output.flatMap { d > 0 && $0 > 0 ? "1:\(Say.number($0 / d))" : nil } }
                    NumberDial(name: plan.method.weighsBeverage ? "cup" : "water", unit: "g", value: $plan.output, step: plan.method.weighsBeverage ? 1 : 5, aside: ratio, tone: .water, isWide: isLarge)
                }
                NumberDial(name: "temperature", unit: "°C", value: $plan.temperature, step: 1, usual: usualHeat, isWide: isLarge)
            }
            FlowRow {
                if let g = scale?.grams, scale?.isFresh() == true, g > 4, g < 80, abs(g - (plan.dose ?? 0)) > 0.05 { Button("use \(Say.grams(g)) from the scale", systemImage: "scalemass") { plan.dose = (g * 10).rounded() / 10 } }
                if let d = plan.dose, d > 0, let out = plan.output, let r = plan.recipe, let whole = r.output {
                    let kept = (d * whole / r.dose).rounded()
                    if abs(kept - out) >= 1, abs(d - r.dose) > 0.05 { Button("\(Say.number(kept)) g keeps 1:\(Say.number(whole / r.dose))") { withAnimation { plan.output = kept } } }
                    else if plan.amount != nil { Button("back to \(Say.number(whole)) g") { withAnimation { plan.amount = nil } } }
                }
            }
            .buttonStyle(ChipButton(rest: Theme.block))
        }
    }
    /// Where the buttons of an unknown number start: what was used last, never filled in without a touch.
    private var usualGrind: String? { library.parcel.brews.first { !$0.simulated && $0.setup.grind != nil && $0.grinder?.id == plan.grinder && $0.method.weighsBeverage == plan.method.weighsBeverage }?.setup.grind }
    private var usualHeat: Double { library.parcel.brews.first { !$0.simulated && $0.temperature != nil && $0.method.weighsBeverage == plan.method.weighsBeverage }?.temperature ?? 93 }

    private var source: some View {
        Block("measured by") {
            VStack(alignment: .leading, spacing: 12) {
                if case .replay = plan.source { Text("a recording you already have").foregroundStyle(.quiet) } else {
                    if plan.source == .devices { DeviceLine(name: "scale", connection: scale) }
                    if plan.source == .devices, plan.method.weighsBeverage { DeviceLine(name: "pressure", connection: sensor) }
                    FlowRow {
                        Button("devices") { plan.source = .devices }.buttonStyle(ChipButton(isOn: plan.source == .devices, rest: Theme.block)).accessibilityAddTraits(plan.source == .devices ? .isSelected : [])
                        Button("just the clock") { plan.source = .clock }.buttonStyle(ChipButton(isOn: plan.source == .clock, rest: Theme.block)).accessibilityAddTraits(plan.source == .clock ? .isSelected : [])
                        Button("simulated") { plan.source = .simulated }.buttonStyle(ChipButton(isOn: plan.source == .simulated, rest: Theme.block)).accessibilityAddTraits(plan.source == .simulated ? .isSelected : [])
                    }
                    if plan.source == .simulated { Text("nobody pours. the app plays a pretend brew, so you can see how it goes. it uses no coffee and is marked as simulated.").font(.footnote).foregroundStyle(.quiet) }
                }
            }
        }
    }
}

struct DeviceLine: View {
    let name: String, connection: Connection?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            HStack(alignment: .firstTextBaseline) {
                Text(connection?.name ?? name)
                Spacer()
                if let c = connection, c.isFresh() { Text(c.model.measuresPressure ? "\(Say.flow(c.bar ?? 0)) bar" : c.grams.map(Say.grams) ?? "").font(.serif(.title3)) }
                else { Text(connection?.status ?? "none added").foregroundStyle(.quiet) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Live

private struct LiveScreen: View {
    let session: Session
    let leave: () -> Void
    @Environment(Preferences.self) private var preferences
    @State private var isAsking = false

    var body: some View {
        GeometryReader { g in
            let isWide = g.size.width > g.size.height * 1.1
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                LiveView(session: session)
                    .overlay(alignment: .top) { if session.isSimulated { SimulatedTag().dynamicTypeSize(...DynamicTypeSize.large).padding(.top, 2) } }
                    .overlay { if session.phase == .ready, session.hasScale { TareControl(session: session) } }
                    .overlay(alignment: .bottom) { controls }
                if showsGraph { LiveGraph(session: session).frame(width: isWide ? g.size.width * 0.46 : nil, height: isWide ? nil : g.size.height * (session.plan.method.weighsBeverage ? session.plan.recipe == nil ? 0.42 : 0.34 : 0.3)) }
            }
        }
        .background(.field)
        .overlay { if session.phase == .ready, !session.hasScale { Color.clear.contentShape(.rect).onTapGesture { session.start() }.padding(.bottom, 120).accessibilityHidden(true) } }
        .confirmationDialog("stop here?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("finish and save") { session.finish() }
            Button("throw this brew away", role: .destructive, action: leave)
            Button("keep brewing", role: .cancel) {}
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// Without a scale or a sensor there is nothing to draw.
    private var canGraph: Bool { session.hasScale || session.hasSensor }
    private var showsGraph: Bool { canGraph && (session.plan.recipe == nil ? preferences.showsGraphFreely : preferences.showsGraph) }

    /// For when you want them. The brew never waits for one.
    private var controls: some View {
        HStack(spacing: 10) {
            if session.phase == .ready {
                control("close", "xmark", action: leave)
                if !session.hasScale || session.plan.method.weighsBeverage && session.sensor == nil && !session.isSimulated { control("start", "play.fill") { session.start() } }
            } else {
                control("end", "stop.fill") { isAsking = true }
                if session.guide.moment == .drawdown { control("drained", "checkmark") { session.markDrained() } }
                else if session.guide.moment == .handsOn { control("let go", "hand.raised.slash") { session.guide.step?.kind == .handsOn && session.guide.left != nil ? session.next() : session.swirlDone() } }
                else if !session.plan.method.weighsBeverage { control("swirl", "arrow.trianglehead.2.clockwise") { session.swirl() } }
                if session.plan.recipe != nil, session.guide.moment != .drawdown, session.guide.moment != .handsOn { control("next", "forward.end.fill") { session.next() } }
            }
            if session.phase == .running { notes }
            if canGraph { control("graph", "chart.xyaxis.line", isOn: showsGraph) { withAnimation(.snappy) { if session.plan.recipe == nil { preferences.showsGraphFreely.toggle() } else { preferences.showsGraph.toggle() } } } }
        }
        .padding(.horizontal, 16).padding(.bottom, 6)
        .opacity(session.phase == .finished ? 0 : 1).allowsHitTesting(session.phase != .finished)
    }

    private func control(_ name: String, _ symbol: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(name, symbol, isOn: isOn) }.buttonStyle(.plain).accessibilityLabel(name)
    }
    private func face(_ name: String, _ symbol: String, isOn: Bool = false) -> some View {
        VStack(spacing: 3) { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22); Text(name).font(.system(size: 12, weight: .medium)) }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(isOn ? Theme.onWater : Theme.ink)
            .background(isOn ? Theme.ink : session.plan.method.weighsBeverage ? Theme.soft : Theme.field, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
    }

    /// A moment worth remembering, without typing. It can get other words afterwards.
    private var notes: some View {
        let isShot = session.plan.method.weighsBeverage
        return Menu {
            if !isShot { Button("first drip") { session.markFirstDrip() } }
            ForEach(isShot ? ["channeling", "spraying", "turned pale", "pressed unevenly"] : ["poured on the wall", "draining slowly", "clogged", "spilled some"], id: \.self) { w in Button(w) { session.note(w) } }
            Button("something else") { session.note("a moment to describe") }
        } label: { face("note", "flag") }
        .buttonStyle(.plain).accessibilityLabel("note")
    }
}

/// Sets the scale to zero before the brew. Beside the weight it changes, far from what starts or closes.
private struct TareControl: View {
    let session: Session
    var body: some View {
        GeometryReader { g in
            let place = Place(size: CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom), insets: g.safeAreaInsets)
            let isShot = session.plan.method.weighsBeverage, isWaiting = session.taringUntil != nil
            let x = place.tareLeft(shot: isShot) - g.safeAreaInsets.leading, wide = max(place.tareRight(shot: isShot) - place.tareLeft(shot: isShot), 100), y = place.tareMiddle(shot: isShot) - g.safeAreaInsets.top
            HStack(spacing: 14) {
                Button { session.tare() } label: {
                    Text(isWaiting ? "taring" : "tare").font(.number(22)).padding(.horizontal, 22).frame(minHeight: 50)
                        .foregroundStyle(.onWater).background(.ink, in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).disabled(isWaiting || session.guide.total == nil).opacity(session.guide.total == nil ? 0.4 : 1)
                .accessibilityHint("sets the weight to zero")
                if let note = session.tareNote { Text(note).font(.footnote).foregroundStyle(.ink).lineLimit(4).minimumScaleFactor(0.8) }
            }
            .frame(width: wide, alignment: .leading)
            .position(x: x + wide / 2, y: y)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The recipe behind and what is happening in front, for those who like to see the line grow.
private struct LiveGraph: View {
    let session: Session
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            // Made here and not further in: a closure that only holds the session looks unchanged to SwiftUI, and the graph would stand still.
            let t = trace
            GeometryReader { g in
                let hasWeight = session.hasScale || !t.weight.isEmpty, hasPressure = session.hasSensor || !t.pressure.isEmpty
                let lanes = (hasPressure ? 1 : 0) + (hasWeight ? 2.0 : 0), parts = (hasPressure ? 1 : 0) + (hasWeight ? t.beverage ? 1.2 : 1.45 : 0)
                // What is left after the names, the times and the gaps, so every lane is whole.
                BrewGraph(trace: t, height: max((g.size.height - 28 - lanes * 24) / max(parts, 1), 26), isLive: true, expects: (hasWeight, hasPressure))
                    .padding(.horizontal, 14).padding(.top, 8)
            }
        }
        // The big numbers above say it all in large letters. Here the lines need the room.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .clipped().background { Theme.paper.ignoresSafeArea() }
        .accessibilityHidden(true)
    }
    private var trace: Trace {
        var b = session.brew
        b.excluded = session.run.excludedSoFar; b.events = session.run.events; b.duration = max(session.run.clock, 0.5)
        var t = Trace(brew: b, recording: session.run.steadyRecording, points: 220)
        // Until it's clear whether a sudden rise was a touch, no flow that can't be real sets the height.
        if session.run.tracker.isSudden { t.flow.removeAll { $0.v > (t.beverage ? 10 : 16) } }
        // What the recipe wants next, so there is something to aim for.
        if b.method.weighsBeverage, session.phase == .running {
            let now = session.run.clock, n = t.plannedPressure.count
            t.plannedPressure += stride(from: 0.5, through: 12, by: 0.5).compactMap { a in session.run.pressureTarget(ahead: a).map { .init(id: n + Int(a * 2), t: now + a, v: $0, piece: 0) } }
        }
        return t
    }
}

extension BrewPlan {
    /// A single dose brings its own weight along.
    mutating func take(_ k: Model.Container, of b: Bag) {
        bag = b.id; container = k.id
        if k.style == .dose { dose = b.left(in: k) }
    }

    /// The settings of a brew that aren't the ones chosen now, in a few words. Nil when nothing differs.
    func different(from b: Brew) -> String? {
        var parts: [String] = []
        if let g = b.setup.grind, g != setup.grind { parts.append("grind \(g)") }
        if let t = b.temperature, t != temperature { parts.append("\(Say.number(t)) °C") }
        if let d = b.dose, let mine = dose, abs(d - mine) > 0.25 { parts.append(Say.grams(d)) }
        if let w = b.recipe?.output, w != output { parts.append("\(Say.grams(w)) \(method.weighsBeverage ? "in the cup" : "water")") }
        if let v = b.setup.speed, v != setup.speed { parts.append("\(Say.number(v, 0)) rpm") }
        if let g = b.grinder, g.id != grinder { parts.append(g.name) }
        if let w = b.water, w.id != water { parts.append(w.name) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// Every coffee with its picture and what is left, the ones brewed lately first.
struct CoffeePicker: View {
    let selected: UUID?
    let choose: (UUID?) -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var isAdding = false
    private var shown: [Coffee] {
        var lately: [UUID: Date] = [:]
        for b in library.parcel.brews where !b.simulated { if let id = b.coffee?.id, lately[id] == nil { lately[id] = b.started } }
        return library.parcel.coffees.filter { !$0.isArchived && (search.isEmpty || $0.words.localizedStandardContains(search)) }
            .sorted { a, b in let x = a.bags.isEmpty || !a.openBags.isEmpty, y = b.bags.isEmpty || !b.openBags.isEmpty; return x != y ? x : (lately[a.id] ?? a.created) > (lately[b.id] ?? b.created) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { c in
                        Button { choose(c.id); dismiss() } label: {
                            HStack(spacing: 14) {
                                Group { if let p = c.pictures.first { PictureView(id: p.id, side: 80) } else { NoPicture(name: c.name) } }.frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.serif(.headline))
                                    Text([c.roaster, c.remaining.map { "\(Say.number($0, 0)) g left" }, c.age.map(BagWords.short)].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if c.isFrozen { Image(systemName: "snowflake").foregroundStyle(.quiet).accessibilityLabel("frozen") }
                                if c.id == selected { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel("chosen") }
                            }
                            .padding(.vertical, 8).contentShape(.rect)
                            .overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                    FlowRow(spacing: 10) { Button("add a coffee") { isAdding = true }; Button("no coffee") { choose(nil); dismiss() } }.buttonStyle(ChipButton()).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16)
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle("choose a coffee").navigationBarTitleDisplayMode(.inline).searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "name, roaster, origin or note")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
            .sheet(isPresented: $isAdding) { CoffeeEditor(coffee: Coffee(name: ""), isNew: true) { c in choose(c.id); dismiss() } }
        }
        .tint(.ink)
    }
}
