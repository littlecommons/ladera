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
    @Environment(Navigator.self) private var navigator
    @State private var session: Session?
    @State private var finished: Brew?

    var body: some View {
        ZStack {
            if let finished { AfterBrew(brewID: finished.id, keepGoing: session?.phase == .finished ? { reopen() } : nil, again: { again($0, finished.simulated) }) { dismiss() } }
            else if let session { LiveScreen(session: session, leave: { leave() }).transition(.opacity) }
            else { PrepareScreen(plan: $plan, begin: begin, close: { dismiss() }, isChoosingRecipe: choosesRecipe) }
        }
        .onChange(of: session?.phase) { _, phase in if phase == .finished { Task { await keep() } } }
        .onChange(of: session != nil || finished != nil) { _, underway in navigator.isUnderway = underway }
        .onDisappear { session?.close(); session?.seen(); navigator.isUnderway = false }
        #if DEBUG
        .task { if Rehearsals.has("-begin") { begin() } }
        #endif
    }

    private func begin() {
        preferences.hasChosenAutomatic = true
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
        // The next try follows the same one.
        p.following = p.following ?? plan.following
        session?.seen()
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

    private var scale: Connection? { let s = radio.connections.filter { $0.model.weighs }; return s.first { $0.id == preferences.activeScale && $0.isLive } ?? s.first(where: \.isLive) ?? s.first }
    private var sensor: Connection? { radio.connections.first { $0.model.measuresPressure } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    recipeBlock
                    following
                    coffeeBlock
                    amounts
                    EquipmentBlock(choices: SetupChoices(setup: $plan.setup, grinder: $plan.grinder, brewer: $plan.brewer, water: $plan.water, library: library, isForBrew: true, isShot: plan.method.weighsBeverage))
                    AlsoUsed(setup: $plan.setup)
                    GetReady(plan: $plan)
                    source
                    automatic
                    if let problems = plan.used.map({ r in r.problems() + (library.brewer(plan.brewer).map { $0.fitting(r) == nil && GetReady.differences(plan, in: library).isEmpty ? $0.misfits(r) : [] } ?? []) }), !problems.isEmpty {
                        VStack(alignment: .leading, spacing: 4) { ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.subheadline) } }.foregroundStyle(.alert)
                    }
                }
                .column().padding(.vertical, 12).padding(.bottom, 90)
            }
            .page()
            .safeAreaInset(edge: .bottom) {
                Button(startWords) { begin() }.buttonStyle(BigButton()).column().padding(.vertical, 10).background(.paper)
            }
            .navigationTitle(tr("brew", "verb")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("close"), systemImage: "xmark", action: close) } }
            .navigationDestination(isPresented: $isChoosingRecipe) { RecipePicker(selected: plan.recipe?.id, variation: plan.variation?.id) { r, v in
                var p = BrewPlan(recipe: r, variation: v, in: library); p.source = plan.source; p.following = plan.following
                if r == nil { p.change(to: plan.kind, in: library) }
                if let c = plan.coffee, p.whole?.coffee == nil { p.coffee = c; p.takeLast(in: library); p.chooseBag(in: library) }
                plan = p; isChoosingRecipe = false
            } }
            .sheet(isPresented: $isChoosingCoffee) { CoffeePicker(selected: plan.coffee) { id in plan.coffee = id; plan.takeLast(in: library); plan.chooseBag(in: library) } }
        }
        .tint(.ink)
    }

    /// The brew whose line is followed, and a way to leave it.
    @ViewBuilder private var following: some View {
        if let b = plan.model(in: library) {
            let isBlind = plan.source == .clock || plan.source == .devices && scale?.isLive != true && sensor?.isLive != true
            HStack(spacing: 12) {
                BrewCurve(brew: b).padding(.top, 6).frame(width: 52, height: 52).background(Theme.block, in: .rect(cornerRadius: 12)).clipShape(.rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("following your brew, \(Say.day(b.started))")).font(.subheadline.weight(.medium))
                    Text(isBlind ? tr("its line needs a scale or a sensor, because the graph does.") : plan.recipe == nil ? tr("its line stands behind the graph.") : tr("its line stands behind the graph. the steps come from the recipe.")).font(.footnote).foregroundStyle(.quiet)
                }
                Spacer(minLength: 0)
                Button(tr("don't follow it"), systemImage: "xmark") { withAnimation { plan.following = nil } }.labelStyle(.iconOnly).font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect).buttonStyle(.plain)
            }
            .padding(.leading, 12).padding(.vertical, 10).padding(.trailing, 4).block()
        }
    }

    private var startWords: String {
        switch plan.source { case .simulated: tr("start a simulated brew"); case .clock: tr("start"); case .replay: tr("replay it"); case .devices: scale?.isLive == true || sensor?.isLive == true ? tr("ready") : tr("start without a scale") }
    }

    /// The recipe's hill. Without a recipe the water is flat and says what kind of brew it is.
    private var recipeBlock: some View {
        let r = plan.used
        return VStack(spacing: 0) {
            Button { isChoosingRecipe = true } label: {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r?.name ?? tr("no recipe")).font(.serif(.title2)).multilineTextAlignment(.leading)
                        Text(plan.variation.map { tr("\($0.title), a variation") } ?? r.map { $0.version > 1 ? tr("version \($0.version)") : $0.brewKind.words } ?? tr("the app only watches and writes down")).foregroundStyle(.ink)
                        if let r, r.isParticular, let m = r.madeOn { Text(tr("made for the \(m.name)")).font(.subheadline).foregroundStyle(.quiet) }
                        if let v = plan.variation, let base = plan.recipe { let c = base.changes(to: base.with(v)); if !c.isEmpty { Text(c.map(\.short).joined(separator: ", ")).font(.subheadline).foregroundStyle(.quiet) } }
                    }
                    .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, r == nil ? 16 : 10).padding(.trailing, 20)
                    if let r { RecipeShape(recipe: r).fill(.water).frame(height: 64) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).padding(20).accessibilityHidden(true) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint(tr("chooses another recipe"))
            if r == nil { KindBand(kind: plan.kind) { plan.change(to: $0, in: library) } }
        }
        .block()
    }

    private var coffeeBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isChoosingCoffee = true } label: {
                HStack(spacing: 14) {
                    let c = library.coffee(plan.coffee)
                    ZStack { if let p = c?.pictures.first { PictureView(p, side: 80) } else if let c { NoPicture(name: c.name, fill: Theme.block) } else { Theme.block; Image(systemName: "plus").font(.title3) } }
                        .frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c?.name ?? tr("which coffee?")).font(.serif(.headline))
                        if let r = c?.roaster { Text(r).font(.subheadline).foregroundStyle(.quiet) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint(tr("chooses the coffee"))
            if let c = library.coffee(plan.coffee), !c.openBags.isEmpty {
                FlowRow {
                    SourceMenu(coffee: c, bag: plan.bag, container: plan.container, isChip: true) { b, k in
                        if let b, let k { plan.take(k, of: b) } else { plan.bag = b?.id; plan.container = nil }
                    }
                    if let age = c[bag: plan.bag]?.age(of: plan.container) { Text(BagWords.age(age)).font(.subheadline).foregroundStyle(.quiet).frame(minHeight: 44).accessibilityLabel(tr("since roast, \(BagWords.age(age))")) }
                }
                .padding(.top, 10)
            }
        }
    }
    /// What was different the last time, one touch away.
    @ViewBuilder private var lastTime: some View {
        if let b = library.lastBrew(recipe: plan.recipe?.id, variation: plan.variation?.id, coffee: plan.coffee) ?? library.lastBrew(recipe: plan.recipe?.id, variation: plan.variation?.id), plan.recipe != nil, let words = plan.different(from: b) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) { Text(tr("last time, \(Say.day(b.started))\(b.tasting?.enjoyment.map { tr(", you gave it \(Say.number($0))") } ?? "")")).font(.footnote).foregroundStyle(.quiet); Text(words).font(.subheadline.weight(.medium)) }
                Spacer(minLength: 0)
                Button(tr("use that")) { withAnimation { plan.use(b, in: library) } }.buttonStyle(ChipButton(rest: Theme.block))
            }
            .padding(.bottom, 6)
        }
    }

    /// Grind first and largest, because it changes most. Then what goes in, in the colours of coffee and water.
    private var amounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            lastTime
            if let day = plan.lastMade, plan.recipe == nil, let c = library.coffee(plan.coffee) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) { Text(tr("as you last made \(c.name)")).font(.subheadline.weight(.medium)); Text(Say.day(day)).font(.footnote).foregroundStyle(.quiet) }
                    Spacer(minLength: 0)
                    Button(tr("start empty")) { withAnimation { plan.startEmpty(in: library) } }.buttonStyle(ChipButton(rest: Theme.block))
                }
                .padding(.bottom, 6)
            }
            GrindDial(grind: $plan.setup.grind, usual: usualGrind, note: library.grinder(plan.grinder).map { tr("on \($0.name)") })
            DialRow { isLarge in
                NumberDial(name: tr("coffee"), unit: "g", value: $plan.dose, step: 0.1, usual: library.usualDose(plan.coffee), tone: .soft, isWide: isLarge)
                if plan.whole?.output != nil {
                    let ratio = plan.dose.flatMap { d in plan.output.flatMap { d > 0 && $0 > 0 ? "1:\(Say.number(($0 + plan.besides) / d))" : nil } }
                    NumberDial(name: plan.method.weighsBeverage ? tr("cup") : tr("water"), unit: "g", value: $plan.output, step: plan.method.weighsBeverage ? 1 : 5, aside: ratio, tone: .water, isWide: isLarge)
                }
                if plan.recipe == nil { NumberDial(name: tr("target ratio"), unit: "", value: $plan.ratio, step: plan.method.weighsBeverage ? 0.1 : 0.5, usual: plan.method.weighsBeverage ? 2 : 16, tone: .water, isWide: isLarge, lead: "1:") }
                if plan.recipe != nil, asks.temperature { heat(isLarge) }
            }
            if !plan.method.weighsBeverage, plan.iceNow != nil || plan.addedNow != nil {
                DialRow { isLarge in
                    if plan.iceNow != nil { NumberDial(name: tr("ice in the server"), unit: "g", value: $plan.iceNow, step: 5, isWide: isLarge || plan.addedNow == nil) }
                    if plan.addedNow != nil { NumberDial(name: tr("water added after"), unit: "g", value: $plan.addedNow, step: 5, isWide: isLarge || plan.iceNow == nil) }
                }
            }
            if let aim = plan.aim {
                HStack(spacing: 12) {
                    Text("\(Say.number(aim)) g \(plan.method.weighsBeverage ? tr("in the cup") : tr("of water"))").font(.serif(.title3))
                    Spacer(minLength: 0)
                    Button(tr("no target")) { withAnimation { plan.ratio = nil } }.buttonStyle(ChipButton(rest: Theme.block))
                }
                .padding(.leading, 6)
            } else if plan.recipe == nil, plan.ratio != nil { Text(tr("add the coffee to see the weight to aim for")).font(.footnote).foregroundStyle(.quiet).padding(.leading, 6) }
            if plan.recipe == nil && asks.temperature || asks.preinfusion || asks.pressure {
                DialRow { isLarge in
                    if plan.recipe == nil, asks.temperature { heat(isLarge) }
                    if asks.preinfusion { NumberDial(name: tr("pre-infusion"), unit: "s", value: $plan.setup.preinfusion, step: 1, usual: 8, isWide: isLarge) }
                    if asks.pressure { NumberDial(name: tr("pressure"), unit: "bar", value: $plan.setup.pressure, step: 0.5, usual: 9, isWide: isLarge) }
                }
            }
            // Hot water running over is worth a word right here.
            if let r = plan.used, let b = library.brewer(plan.brewer), b.fitting(r) != nil, let why = b.misfits(r).first { Label(why, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.alert).padding(.vertical, 4) }
            FlowRow {
                if let r = plan.used, let fit = library.brewer(plan.brewer)?.fitting(r) { Button(tr("make it \(Say.number(fit.output)) g, so it fits")) { withAnimation { plan.output = fit.output; plan.dose = fit.dose } } }
                if plan.recipe == nil, !plan.method.weighsBeverage { if plan.ice == nil { Button(tr("brew it on ice"), systemImage: "plus") { withAnimation { plan.ice = 100 } } } else { Button(tr("no ice"), systemImage: "minus") { withAnimation { plan.ice = nil } } } }
                if let g = scale?.grams, scale?.isFresh() == true, g > 4, g < 80, abs(g - (plan.dose ?? 0)) > 0.05 { Button(tr("use \(Say.grams(g)) from the scale"), systemImage: "scalemass") { plan.dose = (g * 10).rounded() / 10 } }
                if let d = plan.dose, d > 0, let out = plan.output, let r = plan.whole, let whole = r.output {
                    let kept = (d * whole / r.dose).rounded()
                    if abs(kept - out) >= 1, abs(d - r.dose) > 0.05 { Button(tr("\(Say.number(kept)) g keeps 1:\(Say.number(r.ratio ?? whole / r.dose))")) { withAnimation { plan.output = kept } } }
                    else if plan.amount != nil { Button(tr("back to \(Say.number(whole)) g")) { withAnimation { plan.amount = nil } } }
                }
            }
            .buttonStyle(ChipButton(rest: Theme.block))
        }
    }
    private func heat(_ isLarge: Bool) -> some View { NumberDial(name: tr("temperature"), unit: "°C", value: $plan.temperature, step: 1, usual: usualHeat, isWide: isLarge) }
    /// Only what the machine can do is asked for. A recipe with stages says its own pressure.
    private var asks: (temperature: Bool, preinfusion: Bool, pressure: Bool) {
        guard let can = plan.abilities(in: library) else { return (true, false, false) }
        let isFree = plan.used?.steps.contains { $0.pressure != nil } != true
        return (can.setsTemperature, can.setsPreinfusion && isFree, can.setsPressure && isFree)
    }

    /// What the app may do by itself. In sight before every brew, and off until someone wants it.
    @ViewBuilder private var automatic: some View {
        @Bindable var preferences = preferences
        let isShot = plan.method.weighsBeverage, auto = isShot ? $preferences.autoShot : $preferences.autoPour
        let measures = plan.source != .clock, hasSensor = plan.source == .simulated || sensor != nil, isReplay = if case .replay = plan.source { true } else { false }
        if !isReplay, measures {
            Block(tr("let the app do it")) {
                VStack(alignment: .leading, spacing: 10) {
                    if !preferences.hasChosenAutomatic, library.parcel.brews.contains(where: { !$0.simulated }) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("until now the app started and ended by itself. how do you want it?")).fixedSize(horizontal: false, vertical: true)
                            FlowRow {
                                Button(tr("by itself, as before")) { withAnimation { preferences.autoPour = .all; preferences.autoShot = .all; preferences.hasChosenAutomatic = true } }
                                Button(tr("i'll tap")) { withAnimation { preferences.autoPour = .none; preferences.autoShot = .none; preferences.hasChosenAutomatic = true } }
                            }
                            .buttonStyle(ChipButton(rest: Theme.paper))
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block(.soft)
                    }
                    SwitchList {
                        if measures, !isShot || hasSensor { choice(tr("start"), isShot ? tr("when the pressure rises") : tr("when the first water lands"), auto.starts) }
                        choice(tr("end"), isShot ? tr("when the cup is lifted, or the shot has run out") : tr("when the brewer is lifted off"), auto.ends)
                    }
                    Text(tr("off means you tap a large button. remembered for \(isShot ? tr("espresso") : tr("pour-over")).\(plan.recipe == nil ? "" : tr(" the steps in between always go on by themselves."))")).font(.footnote).foregroundStyle(.quiet)
                }
            }
        }
    }
    private func choice(_ name: String, _ words: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { VStack(alignment: .leading, spacing: 2) { Text(name); Text(words).font(.footnote).foregroundStyle(.quiet) } }.padding(.vertical, 6).frame(minHeight: 44)
    }

    /// Where the buttons of an unknown number start: what was used last, never filled in without a touch.
    private var usualGrind: String? { library.parcel.brews.first { !$0.simulated && $0.setup.grind != nil && $0.grinder?.id == plan.grinder && $0.method.weighsBeverage == plan.method.weighsBeverage }?.setup.grind }
    private var usualHeat: Double { library.parcel.brews.first { !$0.simulated && $0.temperature != nil && $0.method.weighsBeverage == plan.method.weighsBeverage }?.temperature ?? 93 }

    /// What a stage waits for that no device can see today, and what it does instead.
    private var unseen: [String] {
        guard plan.source != .simulated, let steps = plan.used?.steps else { return [] }
        return steps.dropLast().compactMap { s in
            guard let main = s.endings.first, let limit = s.limit, let name = s.name ?? s.pressure?.points.last.map({ "\(Say.number($0.value)) bar" }) ?? (s.kind == .wait ? tr("wait") : nil) else { return nil }
            let needsSensor = main.when.needsPressure && (plan.source == .clock || sensor == nil), needsScale = main.when.needsScale && (plan.source == .clock || scale == nil)
            guard needsSensor || needsScale else { return nil }
            return tr("“\(name)” goes on after \(Say.number(limit)) seconds. \(Self.seeing(main)) needs a \(needsSensor ? tr("pressure sensor") : tr("scale")).")
        }
    }
    private static func seeing(_ e: Ending) -> String {
        switch e.when {
        case .firstDrip: tr("seeing the first drops")
        case .pour: tr("noticing that you pour")
        case .flowOver, .flowUnder: tr("waiting for \(Say.flow(e.value ?? 0)) g/s")
        case .time, .weight, .pressureOver, .pressureUnder: tr("waiting for \(Say.number(e.value ?? 0)) \(e.when.needsPressure ? "bar" : "g")")
        }
    }
    private var source: some View {
        Block(tr("measured by")) {
            VStack(alignment: .leading, spacing: 12) {
                if case .replay = plan.source { Text(tr("a recording you already have")).foregroundStyle(.quiet) } else {
                    if plan.source == .devices { DeviceLine(name: tr("scale"), connection: scale) }
                    if plan.source == .devices, plan.method.weighsBeverage, plan.abilities(in: library)?.takesSensor != false { DeviceLine(name: tr("pressure"), connection: sensor) }
                    FlowRow {
                        Button(tr("devices")) { plan.source = .devices }.buttonStyle(ChipButton(isOn: plan.source == .devices, rest: Theme.block)).accessibilityAddTraits(plan.source == .devices ? .isSelected : [])
                        Button(tr("just the clock")) { plan.source = .clock }.buttonStyle(ChipButton(isOn: plan.source == .clock, rest: Theme.block)).accessibilityAddTraits(plan.source == .clock ? .isSelected : [])
                        Button(tr("simulated")) { plan.source = .simulated }.buttonStyle(ChipButton(isOn: plan.source == .simulated, rest: Theme.block)).accessibilityAddTraits(plan.source == .simulated ? .isSelected : [])
                    }
                    ForEach(unseen, id: \.self) { Text($0).font(.footnote).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
                    if plan.source == .simulated { Text(tr("nobody pours. the app plays a pretend brew, so you can see how it goes. it uses no coffee and is marked as simulated.")).font(.footnote).foregroundStyle(.quiet) }
                }
            }
        }
    }
}

struct DeviceLine: View {
    let name: String, connection: Connection?
    /// Said while there is no connection to speak of.
    var absent = tr("none added")
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            HStack(alignment: .firstTextBaseline) {
                Text(connection?.name ?? name)
                Spacer()
                if let c = connection, c.isFresh() { Text(c.model.measuresPressure ? "\(Say.flow(c.bar ?? 0)) bar" : c.grams.map(Say.grams) ?? "").font(.serif(.title3)) }
                else { Text(connection?.status ?? absent).foregroundStyle(.quiet) }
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
    @Environment(Library.self) private var library
    @State private var isAsking = false
    /// Someone who follows a line wants to see it, whatever the switch for other brews says.
    @State private var showsFollowed = true
    @State private var followed: (lines: Followed, name: String)?

    var body: some View {
        GeometryReader { g in
            let isWide = g.size.width > g.size.height * 1.1, lift: CGFloat = isWide || !needsBig ? 0 : 92
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                LiveView(session: session, lift: lift, saysNext: session.recipe == nil || session.phase != .running)
                    .overlay(alignment: .top) { if session.isSimulated { SimulatedTag().dynamicTypeSize(...DynamicTypeSize.large).padding(.top, 2) } }
                    .overlay { if session.phase == .ready, session.hasScale { TareControl(session: session, lift: lift) } }
                    .overlay(alignment: .bottom) { controls(isWide) }
                if showsGraph { LiveGraph(session: session, followed: followed).frame(width: isWide ? g.size.width * 0.46 : nil, height: isWide ? nil : g.size.height * (session.plan.method.weighsBeverage ? session.recipe == nil ? 0.42 : 0.34 : 0.3)) }
            }
        }
        .background(.field)
        .task { followed = await library.followed(session.brew.followed?.id) }
        .overlay { if session.phase == .ready, !session.hasScale { Color.clear.contentShape(.rect).onTapGesture { session.start() }.padding(.bottom, 120).accessibilityHidden(true) } }
        .confirmationDialog(tr("stop here?"), isPresented: $isAsking, titleVisibility: .visible) {
            Button(tr("finish and save")) { session.finish() }
            Button(tr("throw this brew away"), role: .destructive, action: leave)
            Button(tr("keep brewing"), role: .cancel) {}
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// Without a scale or a sensor there is nothing to draw.
    private var canGraph: Bool { session.hasScale || session.hasSensor }
    private var showsGraph: Bool { canGraph && (session.brew.followed != nil ? showsFollowed : session.hasTarget ? preferences.showsGraph : preferences.showsGraphFreely) }

    /// The next thing to do, large enough for wet hands. Only where the app doesn't do it by itself.
    private struct Big { var name: String, detail: String?, isNow: Bool, act: () -> Void }
    private var big: Big? {
        let g = session.guide, isShot = session.plan.method.weighsBeverage
        if session.phase == .ready, session.isTakingIce { return Big(name: tr("the ice is in"), detail: session.iceReading.map { tr("\(Say.weight($0)) g, weighed") } ?? session.iceWanted.map { tr("not weighed, so \(Say.number($0)) g are written down") }, isNow: session.iceReading != nil) { session.takeIce() } }
        if session.phase == .ready { return session.startsByHand ? Big(name: tr("start"), detail: g.isArriving ? isShot ? tr("counts from the first pressure") : tr("counts from the first water") : nil, isNow: true) { session.start() } : nil }
        guard session.phase == .running else { return nil }
        if let t = g.ended { return Big(name: tr("end at \(Say.clock(t))"), detail: g.total.map { _ in isShot ? tr("when it stopped") : tr("when it was lifted") }, isNow: true) { session.finish() } }
        if session.recipe != nil, let next = g.next, g.moment != .stop {
            // Every step goes on by itself. Only what nobody but the person can know is asked.
            return g.isDue ? Big(name: tr("next"), detail: LiveWords.short(next.step, on: g.drain) ?? tr("the next step"), isNow: true) { session.next() } : nil
        }
        return session.auto.ends && session.hasScale ? nil : Big(name: tr("end"), detail: nil, isNow: g.moment == .stop || g.hasReached) { session.finish() }
    }
    /// Its room stays the same through the brew, so the picture doesn't jump.
    private var needsBig: Bool {
        session.phase == .ready ? session.startsByHand || session.isTakingIce : session.recipe != nil || !session.auto.ends || !session.hasScale
    }
    private func bigButton(_ b: Big, isWide: Bool) -> some View {
        Button(action: b.act) {
            VStack(spacing: 1) {
                Text(b.name).font(.number(isWide ? 24 : 30))
                if let d = b.detail { Text(d).font(.system(size: isWide ? 12 : 15, weight: .medium)) }
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: isWide ? 58 : 82)
            .foregroundStyle(b.isNow ? Theme.onWater : Theme.ink).background(b.isNow ? Theme.ink : Theme.paper, in: .rect(cornerRadius: isWide ? 18 : 24)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel([b.name, b.detail].compactMap { $0 }.joined(separator: ", "))
    }

    /// For when you want them. The brew never waits for one.
    private func controls(_ isWide: Bool) -> some View {
        let b = big, layout = isWide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        return layout {
            if let b { bigButton(b, isWide: isWide).frame(maxWidth: isWide ? 260 : .infinity) }
            else if session.phase == .running, session.recipe != nil { NextPanel(session: session, isWide: isWide).frame(maxWidth: isWide ? 300 : .infinity) }
            small(b)
        }
        .padding(.horizontal, 16).padding(.bottom, 6)
        .opacity(session.phase == .finished ? 0 : 1).allowsHitTesting(session.phase != .finished)
    }

    private func small(_ big: Big?) -> some View {
        HStack(spacing: 10) {
            if session.phase == .ready {
                control(tr("close"), "xmark", action: leave)
            } else if session.guide.ended != nil {
                control(tr("not over"), "arrow.uturn.backward") { session.stillGoing() }
            } else {
                if big?.name != tr("end") { control(tr("end"), "stop.fill") { isAsking = true } }
                if session.guide.moment == .drawdown { control(tr("drained"), "checkmark") { session.markDrained() } }
                else if session.guide.moment == .handsOn { let isBrewer = session.guide.action?.movesValve == true || session.guide.action == .press; if !isBrewer || big == nil { control(isBrewer ? tr("did it") : tr("let go"), isBrewer ? "checkmark" : "hand.raised.slash") { session.guide.step?.kind == .handsOn && session.guide.left != nil ? session.next() : session.swirlDone() } } }
                else if !session.plan.method.weighsBeverage { control(tr("swirl"), "arrow.trianglehead.2.clockwise") { session.swirl() } }
            }
            if session.phase == .running { notes }
            if canGraph { control(tr("graph"), "chart.xyaxis.line", isOn: showsGraph) { withAnimation(.snappy) { if session.brew.followed != nil { showsFollowed.toggle() } else if session.hasTarget { preferences.showsGraph.toggle() } else { preferences.showsGraphFreely.toggle() } } } }
        }
    }

    private func control(_ name: String, _ symbol: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(name, symbol, isOn: isOn) }.buttonStyle(.plain).accessibilityLabel(name)
    }
    private func face(_ name: String, _ symbol: String, isOn: Bool = false) -> some View {
        VStack(spacing: 3) { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22); Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6) }
            .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(isOn ? Theme.onWater : Theme.ink)
            .background(isOn ? Theme.ink : session.plan.method.weighsBeverage ? Theme.soft : Theme.field, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
    }

    /// A moment worth remembering, without typing. It can get other words afterwards.
    private var notes: some View {
        let isShot = session.plan.method.weighsBeverage
        return Menu {
            if !isShot { Button(tr("first drip")) { session.markFirstDrip() } }
            ForEach(isShot ? [tr("channeling"), tr("spraying"), tr("turned pale"), tr("pressed unevenly")] : [tr("poured on the wall"), tr("draining slowly"), tr("clogged"), tr("spilled some")], id: \.self) { w in Button(w) { session.note(w) } }
            Button(tr("something else")) { session.note(tr("a moment to describe")) }
        } label: { face(tr("note"), "flag") }
        .buttonStyle(.plain).accessibilityLabel(tr("note"))
    }
}

/// What comes next and what it waits for. It happens by itself. The two arrows are for someone who wants it sooner, or once more.
private struct NextPanel: View {
    let session: Session, isWide: Bool
    var body: some View {
        let g = session.guide, height: CGFloat = isWide ? 58 : 82
        HStack(spacing: 0) {
            if g.canGoBack { arrow("backward.end.fill", tr("back to the step before")) { session.back() } }
            VStack(alignment: .leading, spacing: 1) {
                Text(g.next.map { tr("then \(LiveWords.short($0.step, on: g.drain) ?? tr("the next step"))") } ?? tr("the last step")).font(.number(isWide ? 20 : 26))
                if let when = LiveWords.when(g, measures: session.hasScale) { Text(when).font(.system(size: isWide ? 13 : 16, weight: .medium)).monospacedDigit().lineLimit(isWide ? 1 : 2) }
            }
            .lineLimit(1).minimumScaleFactor(isWide ? 0.5 : 0.6).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, g.canGoBack ? 2 : 18)
            if g.next != nil { arrow("forward.end.fill", tr("go on now")) { session.next() } }
        }
        .frame(height: height)
        .background {
            // Fills up as the time of this step goes by.
            GeometryReader { b in ZStack(alignment: .leading) { Theme.paper; if g.next != nil, g.moment != .pour, let p = g.progress { Theme.soft.frame(width: b.size.width * min(max(p, 0), 1)) } } }
        }
        .foregroundStyle(.ink).clipShape(.rect(cornerRadius: isWide ? 18 : 24))
    }
    private func arrow(_ symbol: String, _ words: String, act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: isWide ? 46 : 58).frame(maxHeight: .infinity).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(words)
    }
}

/// Sets the scale to zero before the brew. Beside the weight it changes, far from what starts or closes.
private struct TareControl: View {
    let session: Session, lift: CGFloat
    var body: some View {
        GeometryReader { g in
            let place = Place(size: CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom), insets: g.safeAreaInsets, lift: lift)
            let isShot = session.plan.method.weighsBeverage && !session.showsCup, isWaiting = session.taringUntil != nil
            let x = place.tareLeft(shot: isShot) - g.safeAreaInsets.leading, wide = max(place.tareRight(shot: isShot) - place.tareLeft(shot: isShot), 100), y = place.tareMiddle(shot: isShot) - g.safeAreaInsets.top
            HStack(spacing: 14) {
                Button { session.tare() } label: {
                    Text(isWaiting ? tr("taring") : tr("tare")).font(.number(22)).lineLimit(1).fixedSize().padding(.horizontal, 22).frame(minHeight: 50)
                        .foregroundStyle(.onWater).background(.ink, in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).disabled(isWaiting || session.guide.total == nil).opacity(session.guide.total == nil ? 0.4 : 1)
                .accessibilityHint(tr("sets the weight to zero"))
                // A shot has the weight it aims for beside the button, so there the note has its own line at the top.
                if !isShot, let note = session.tareNote { Text(note).font(.footnote).foregroundStyle(.ink).lineLimit(4).minimumScaleFactor(0.8) }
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
    let followed: (lines: Followed, name: String)?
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
        if let followed { t.follow(followed.lines, named: followed.name, now: session.phase == .running && session.hasSensor ? session.run.clock : nil) }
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
        if let g = b.setup.grind, g != setup.grind { parts.append(tr("grind \(g.shownSetting)")) }
        if let t = b.temperature, t != temperature { parts.append("\(Say.number(t)) °C") }
        if let d = b.dose, let mine = dose, abs(d - mine) > 0.25 { parts.append(Say.grams(d)) }
        if let w = b.recipe?.output, w != output { parts.append("\(Say.grams(w)) \(method.weighsBeverage ? tr("in the cup") : tr("water"))") }
        if !method.weighsBeverage, let i = b.ice?.grams, abs(i - (iceNow ?? 0)) > 3 { parts.append(tr("\(Say.number(i)) g of ice")) }
        if recipe == nil, let r = b.targetRatio, r != ratio { parts.append("1:\(Say.number(r))") }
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
                                Group { if let p = c.pictures.first { PictureView(p, side: 80) } else { NoPicture(name: c.name) } }.frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.serif(.headline))
                                    Text([c.roaster, c.remaining.map { tr("\(Say.number($0, 0)) g left") }, c.age.map(BagWords.short)].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if c.isFrozen { Image(systemName: "snowflake").foregroundStyle(.quiet).accessibilityLabel(tr("frozen")) }
                                if c.id == selected { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel(tr("chosen")) }
                            }
                            .padding(.vertical, 8).contentShape(.rect)
                            .overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                    FlowRow(spacing: 10) { Button(tr("add a coffee")) { isAdding = true }; Button(tr("no coffee")) { choose(nil); dismiss() } }.buttonStyle(ChipButton()).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16)
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(tr("choose a coffee")).navigationBarTitleDisplayMode(.inline).searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("name, roaster, origin or note"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
            .sheet(isPresented: $isAdding) { CoffeeEditor(coffee: Coffee(name: ""), isNew: true) { c in choose(c.id); dismiss() } }
        }
        .tint(.ink)
    }
}
