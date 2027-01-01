import Brewing
import Devices
import Model
import Simulation
import Storage
import SwiftUI

/// What a brew is made with: the choices on the prepare screen.
struct BrewPlan: Hashable {
    enum Source: Hashable { case devices, clock, simulated, replay(UUID) }
    var recipe: Recipe?
    /// Small changes to the recipe that are kept under it.
    var variation: Variation?
    var method: BrewMethod
    var methodName: String?
    var kind: BrewKind { get { BrewKind(method, name: methodName) } set { method = newValue.method; methodName = newValue.name } }
    var coffee: UUID?
    var bag: UUID?
    var container: UUID?
    var grinder: UUID?
    var brewer: UUID?
    var water: UUID?
    var setup = Setup()
    var dose: Double?
    var temperature: Double?
    /// Water to pour or beverage wanted, when it isn't what the recipe says.
    var amount: Double?
    /// Ice in the server and water for afterwards, when they aren't what the recipe says. Without a recipe only ice.
    var ice: Double?
    var addedWater: Double?
    /// Water or beverage for each gram of coffee, to aim for without a recipe.
    var ratio: Double?
    /// The brew these settings came from, when there is no recipe.
    var lastMade: Date?
    var source = Source.devices
    /// An earlier brew whose line stands behind the graph.
    var following: UUID?
    /// Water and a cup have nothing to follow in each other.
    func model(in library: Library) -> Brew? { library.brew(following).flatMap { $0.method.weighsBeverage == method.weighsBeverage ? $0 : nil } }

    init(recipe base: Recipe?, variation: Variation? = nil, in library: Library) {
        recipe = base; self.variation = base == nil ? nil : variation
        let recipe = base.map { r in variation.map { r.with($0) } ?? r }
        method = recipe?.method ?? .pourOver; methodName = recipe?.methodName
        coffee = library.coffee(recipe?.coffee?.id)?.id
        setup = recipe?.setup ?? Setup(); dose = recipe?.dose; temperature = recipe?.temperature
        grinder = library.grinder(setup.grinder?.id)?.id; brewer = library.mine(setup.brewer)?.id; water = library.water(setup.water?.id)?.id
        fillEquipment(in: library)
        chooseBag(in: library)
    }

    /// The recipe with the variation in it.
    var whole: Recipe? { recipe.map { r in variation.map { r.with($0) } ?? r } }
    /// Grams to aim for without a recipe.
    var aim: Double? { recipe == nil ? ratio.flatMap { r in dose.flatMap { r > 0 && $0 > 0 ? max(((r * $0 - (ice ?? 0)) * 10).rounded() / 10, 1) : nil } } : nil }
    /// What the machine lets you set. Nil when it isn't a machine, or nobody has said what it can do.
    func abilities(in library: Library) -> Abilities? { method.weighsBeverage ? library.brewer(brewer)?.abilities : nil }

    /// Without a recipe. Going from water to a cup or back also brings the equipment that was used last for it.
    mutating func change(to new: BrewKind, in library: Library) {
        let isOther = new.method.weighsBeverage != method.weighsBeverage; kind = new
        guard isOther else { return }
        let mine = (grinder, setup)
        grinder = nil; brewer = nil; setup = Setup(); setup.water = mine.1.water; amount = nil; dose = nil; temperature = nil; ratio = nil; lastMade = nil; ice = nil
        fillEquipment(in: library)
        if grinder == nil { grinder = mine.0; setup.grinder = mine.1.grinder; setup.burrs = mine.1.burrs }
        takeLast(in: library)
    }

    /// Without a recipe a coffee starts as it was made last, in the same way of brewing.
    mutating func takeLast(in library: Library) {
        guard recipe == nil, coffee != nil else { return }
        guard let b = library.parcel.brews.first(where: { !$0.simulated && !$0.isArchived && $0.coffee?.id == coffee && $0.method.weighsBeverage == method.weighsBeverage }) else { if lastMade != nil { startEmpty(in: library) }; return }
        setup = Setup(filling: b.setup, from: b.recipe?.setup ?? Setup()); dose = b.dose; temperature = b.temperature; ratio = b.targetRatio; amount = nil; ice = method.weighsBeverage ? nil : b.ice.map { $0.grams.rounded() }
        grinder = library.grinder(b.grinder?.id)?.id; brewer = library.brewer(b.brewer?.id)?.id; water = library.water(b.water?.id)?.id
        lastMade = b.started
    }
    mutating func startEmpty(in library: Library) {
        let mine = setup.water; setup = Setup(); setup.water = mine; dose = nil; temperature = nil; ratio = nil; amount = nil; ice = nil; lastMade = nil; grinder = nil; brewer = nil
        fillEquipment(in: library)
    }

    /// Accessories that are always used with this grinder and this brewer.
    mutating func addUsual(in library: Library) { setup.addUsual([grinder, brewer].compactMap { $0 }, from: library.parcel.accessories) }

    private mutating func fillEquipment(in library: Library) {
        // A recipe that doesn't name the equipment is most likely made with what was used last.
        if let last = library.parcel.brews.first(where: { !$0.simulated && $0.method == method }) {
            if setup.grinder == nil, let g = library.grinder(last.grinder?.id), !g.isArchived { grinder = g.id; setup.grinder = Link(id: g.id, name: g.name); setup.burrs = setup.burrs ?? g.burrs }
            if setup.brewer == nil, let b = library.brewer(last.brewer?.id), !b.isArchived { brewer = b.id; setup.brewer = Link(id: b.id, name: b.name); setup.filter = setup.filter ?? last.setup.filter }
            if setup.water == nil, let w = library.water(last.water?.id), !w.isArchived { water = w.id; setup.water = Link(id: w.id, name: w.name) }
        }
        addUsual(in: library)
    }

    /// A coffee as it was made last, or with its newest recipe, or with the recipe used last.
    init(coffee c: Coffee, in library: Library) {
        let mine = library.recipes(for: c)
        if let last = library.lastBrew(coffee: c.id) { self = library.next(after: last) }
        else if let v = library.parcel.variations.filter({ $0.coffee?.id == c.id && !$0.isArchived }).max(by: { $0.updated < $1.updated }), let base = library.recipe(v.base.id) { self.init(recipe: base, variation: v, in: library) }
        else { self.init(recipe: mine.first ?? library.usualRecipe, in: library) }
        coffee = c.id; takeLast(in: library); chooseBag(in: library)
    }

    /// The recipe with the amount chosen for this brew.
    var used: Recipe? {
        guard var r = scaled else { return nil }
        if let ice { r.ice = ice > 0 ? ice : nil }
        if let addedWater { r.addedWater = addedWater > 0 ? addedWater : nil }
        return r
    }
    /// The same, without what is written only for a machine that isn't here.
    func followed(in library: Library) -> Recipe? {
        used.map { r in guard !r.notesHold(on: library.brewer(brewer)) else { return r }; var r = r; for i in r.steps.indices { r.steps[i].machineNote = nil }; return r }
    }
    private var scaled: Recipe? { amount.flatMap { whole?.scaled(to: $0) } ?? whole }
    var iceNow: Double? { get { ice ?? scaled?.ice } set { ice = newValue == scaled?.ice ? nil : newValue ?? (recipe == nil ? nil : 0) } }
    var addedNow: Double? { get { addedWater ?? scaled?.addedWater } set { addedWater = newValue == scaled?.addedWater ? nil : newValue ?? 0 } }
    /// Grams that don't run through the coffee and count in the ratio all the same.
    var besides: Double { method.weighsBeverage ? 0 : used?.besides ?? ice ?? 0 }
    var output: Double? {
        get { amount ?? whole?.output }
        set { amount = newValue == whole?.output ? nil : newValue }
    }

    /// Takes the settings of an earlier brew. The recipe and the coffee stay.
    mutating func use(_ b: Brew, in library: Library) {
        dose = b.dose ?? dose; temperature = b.temperature ?? temperature; if recipe != nil { output = b.recipe?.output ?? output; if let r = b.recipe { iceNow = r.ice; addedNow = r.addedWater } } else { ratio = b.targetRatio ?? ratio }
        setup = Setup(filling: b.setup, from: setup)
        grinder = library.grinder(b.grinder?.id)?.id ?? grinder; brewer = library.brewer(b.brewer?.id)?.id ?? brewer; water = library.water(b.water?.id)?.id ?? water
    }

    /// The oldest open bag, and a single dose of the right size when there is one.
    mutating func chooseBag(in library: Library) {
        bag = nil; container = nil
        guard let open = library.coffee(coffee)?.openBags.first else { return }
        bag = open.id
        if let loose = open.loose, loose >= (dose ?? 1) { return }
        container = open.containers.first { $0.archived == nil && open.left(in: $0) >= (dose ?? 1) - 0.6 }?.id
    }

    /// The recipe with the dose, temperature and settings really used. The recipe itself doesn't change.
    func draft(in library: Library) -> Brew {
        var b = Brew()
        b.recipe = used; b.targetRatio = recipe == nil ? ratio : nil
        if let recipe, let used { b.changes = recipe.changes(to: used); b.variation = variation.map { Link(id: $0.id, name: $0.title) } }
        b.method = method; b.methodName = methodName; b.dose = dose; b.temperature = temperature; b.setup = setup
        b.grinder = library.grinder(grinder); b.brewer = library.brewer(brewer); b.water = library.water(water)
        // The settings name what was really chosen, so a brew never carries the burrs of another grinder.
        b.setup.grinder = b.grinder.map { Link(id: $0.id, name: $0.name) } ?? b.setup.grinder
        b.setup.brewer = b.brewer.map { Link(id: $0.id, name: $0.name) } ?? b.setup.brewer
        b.setup.water = b.water.map { Link(id: $0.id, name: $0.name) } ?? b.setup.water
        // Ice counts as what was planned until it is weighed. Water for afterwards counts once someone says it went in.
        if !method.weighsBeverage { b.ice = (used?.ice ?? (recipe == nil ? ice : nil)).flatMap { $0 > 0 ? Weighed($0, isMeasured: false) : nil } }
        // What the machine can't do wasn't set, whatever a recipe asked for.
        if let can = abilities(in: library) {
            if !can.setsTemperature { b.temperature = nil }
            if !can.setsPreinfusion { b.setup.preinfusion = nil }
            if !can.setsPressure { b.setup.pressure = nil }
        }
        if let c = library.coffee(coffee) { b.coffee = BrewCoffee(c, bag: c[bag: bag], container: container) }
        b.simulated = source == .simulated
        b.followed = model(in: library).map { Link(id: $0.id, name: $0.title) }
        return b
    }
}

extension Library {
    /// How a brewer lets go of its water. Also for one from the list that isn't among the person's things.
    func drain(for link: Model.Link?) -> Brewer.Drain? {
        guard let link else { return nil }
        if let mine = brewer(link.id) { return mine.drains }
        var known = Brewer(name: link.name); if let id = link.id { known.id = id }
        return known.drains
    }
    /// The newest real brew with a recipe or a coffee. Versions of one recipe count as different recipes.
    func lastBrew(recipe: UUID? = nil, variation: UUID? = nil, coffee: UUID? = nil) -> Brew? {
        parcel.brews.first { b in !b.simulated && !b.isArchived && (recipe == nil || b.recipe?.id == recipe) && (variation == nil || b.variation?.id == variation) && (coffee == nil || b.coffee?.id == coffee) }
    }
    /// Recipes written for a coffee, only the newest version of each, the ones brewed last first.
    func recipes(for c: Coffee) -> [Recipe] {
        let all = parcel.recipes.filter { $0.coffee?.id == c.id && !$0.isArchived }, parents = Set(all.compactMap { $0.parent?.id })
        func brewed(_ r: Recipe) -> Date { lastBrew(recipe: r.id)?.started ?? .distantPast }
        return all.filter { !parents.contains($0.id) }.sorted { (brewed($0), $0.created) > (brewed($1), $1.created) }
    }
    /// What was brewed last, or a favorite, or one that was approved.
    var usualRecipe: Recipe? {
        let all = parcel.recipes.filter { !$0.isArchived }
        return parcel.brews.lazy.filter { !$0.simulated }.compactMap { b in all.first { $0.id == b.recipe?.id } }.first ?? all.first(where: \.favorite) ?? all.first(where: \.validated) ?? all.first
    }
    func newer(than b: Brew) -> Recipe? { parcel.recipes.filter { $0.parent?.id != nil && $0.parent?.id == b.recipe?.id && !$0.isArchived && $0.created > b.started }.max { $0.created < $1.created } }
    /// The same again, or the version written since because of it.
    func next(after b: Brew) -> BrewPlan {
        guard let newer = newer(than: b) else { return BrewPlan(again: b, in: self) }
        var p = BrewPlan(recipe: newer, in: self); p.coffee = coffee(b.coffee?.id)?.id ?? p.coffee; p.chooseBag(in: self)
        return p
    }
    /// What the big card on the first page starts: the last brew once more, or a recipe.
    var usualPlan: BrewPlan? {
        if let b = parcel.brews.first(where: { !$0.simulated && !$0.isArchived }), let r = b.recipe, let mine = recipe(r.id), !mine.isArchived { return next(after: b) }
        return usualRecipe.map { BrewPlan(recipe: $0, in: self) }
    }
}

/// One brew while it is being made. It feeds readings and time to the brew engine, writes everything down as it
/// happens, and gives the screen one simple picture of the moment.
@Observable final class Session: Identifiable {
    let id = UUID()
    let plan: BrewPlan
    /// The recipe as it is followed: with the variation and the amount in it.
    let recipe: Recipe?
    let auto: Automatic
    /// Without a pressure sensor the cup is the picture, unless the pressure is made by hand and read from a gauge.
    let showsCup: Bool
    private(set) var brew: Brew
    private(set) var guide = BrewRun.Guide()
    private(set) var phase = BrewRun.Phase.preparing
    /// Grams on the scale before the brew, to see that it works.
    private(set) var idleGrams: Double?
    let isSimulated: Bool
    let scale: Connection?, sensor: Connection?

    @ObservationIgnored private(set) var run: BrewRun
    @ObservationIgnored private var cues: Cues?
    @ObservationIgnored private var lockScreen: BrewOnLockScreen?
    /// Only in a rehearsal.
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var away = Away()
    let sounds: Bool
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var writer: JournalWriter?
    @ObservationIgnored private var barista = Barista()
    @ObservationIgnored private var scaleBytes = BookooScaleAdapter(isUltra: true)
    @ObservationIgnored private var pressureBytes = BookooPressureAdapter()
    @ObservationIgnored private var simulatedTime = 0.0
    @ObservationIgnored private var began = steadyNow()
    @ObservationIgnored private var lastFlush = 0.0
    @ObservationIgnored private var replay: (Recording, weight: Int, pressure: Int)?
    @ObservationIgnored private weak var radio: Radio?
    /// Faster than real life, for practice and tests.
    @ObservationIgnored var speed = 1.0
    @ObservationIgnored var isFrozen = false
    private let startsTimer: Bool
    /// The person has confirmed the readings of this scale, so it may be told things.
    private let mayCommand: Bool
    /// Waiting for the scale to do it, until this time.
    private(set) var taringUntil: Double?
    /// What there is to say about the last time it was set to zero.
    private(set) var tareNote: String?
    @ObservationIgnored private var noteUntil = 0.0
    /// The ice goes in and is weighed before anything else.
    private(set) var isTakingIce = false
    let iceWanted: Double?
    @ObservationIgnored private var pretendIce = 0.0

    init(plan: BrewPlan, library: Library, radio: Radio, preferences: Preferences, replaying recording: Recording? = nil) {
        sounds = preferences.sounds
        self.plan = plan; self.radio = radio; recipe = plan.followed(in: library)
        var auto = preferences.automatic(for: plan.method)
        // A recording has its own hands.
        if recording != nil { auto = .all }
        self.auto = auto
        isSimulated = plan.source != .devices && plan.source != .clock
        let live = radio.connections.filter(\.isLive)
        let scales = live.filter { $0.model.weighs }
        scale = plan.source == .devices ? scales.first { $0.id == preferences.activeScale } ?? scales.first : nil
        let can = plan.abilities(in: library)
        sensor = plan.source == .devices && plan.method.weighsBeverage && can?.takesSensor != false ? live.first { $0.model.measuresPressure } : nil
        let measures = sensor != nil || isSimulated && plan.method.weighsBeverage && can?.takesSensor != false
        hasSensor = measures
        showsCup = plan.method.weighsBeverage && !measures && !(can.map { $0.setsPressure && $0.hasGauge } ?? false && recipe?.steps.contains { $0.pressure != nil } ?? false)
        var draft = plan.draft(in: library); draft.simulated = isSimulated
        draft.devices = isSimulated ? [BrewDevice(name: tr("simulated scale"), model: "simulated")] + (measures ? [BrewDevice(name: tr("simulated pressure sensor"), model: "simulated")] : [])
            : [scale, sensor].compactMap { $0 }.map { BrewDevice(name: $0.name, model: $0.model.name, firmware: $0.firmware) }
        brew = draft
        run = BrewRun(recipe: recipe, method: plan.method, usesScale: scale != nil || isSimulated, usesPressure: measures, auto: auto, aim: plan.aim)
        run.drain = library.drain(for: plan.setup.brewer)
        iceWanted = draft.ice?.grams
        if draft.ice != nil, recording == nil, scale != nil || isSimulated { isTakingIce = true; run.takesIce = true }
        if let recording { replay = (recording, 0, 0) }
        if plan.method.weighsBeverage { barista = Barista(vessel: 186.4) }
        let id = scale?.id
        mayCommand = library.parcel.devices.contains { $0.peripheral == id && $0.readingChecked != nil }
        startsTimer = preferences.scaleTimer && mayCommand
        cues = Cues(preferences, drain: run.drain)
        // A recording is only looked at again.
        lockScreen = BrewOnLockScreen(self, isWanted: preferences.showsOnLockScreen && recording == nil)
    }

    var hasScale: Bool { scale != nil || isSimulated }
    let hasSensor: Bool
    /// Nothing starts by itself: there's nothing to notice it with, or the person wants to.
    var startsByHand: Bool { !auto.starts || !hasScale || plan.method.weighsBeverage && !hasSensor }
    /// Something to aim for: a recipe, or a ratio.
    var hasTarget: Bool { recipe != nil || plan.aim != nil }
    private var now: Double { isSimulated ? 500_000 + simulatedTime : steadyNow() }

    /// Starts watching. The brew itself begins with the first water or pressure.
    func open() {
        guard loop == nil else { return }
        radio?.isBrewing = true
        radio?.onReading = { [weak self] c, reading, t in self?.receive(reading, from: c, at: t) }
        UIApplication.shared.isIdleTimerDisabled = true
        Hands.act = { [weak self] brew, step in self?.touched(brew, step) }
        away.watch { [weak self] in self?.settle() } asleep: { [weak self] done in if let self, let lockScreen { lockScreen.sleep(self, then: done) } else { done() } } closing: { [weak self] in self?.lockScreen?.clear() }
        began = steadyNow()
        run.getReady(at: now); settle()
        loop = Task { [weak self] in
            while !Task.isCancelled { self?.beat(); try? await Task.sleep(for: .milliseconds(40)) }
        }
    }

    func close() {
        loop?.cancel(); loop = nil
        if radio?.isBrewing == true { radio?.isBrewing = false; radio?.onReading = nil }
        UIApplication.shared.isIdleTimerDisabled = false
        if let writer { Task { await writer.close() } }
        cues?.silence()
        Hands.act = nil; away.stop()
        if phase != .finished { lockScreen?.clear() }
    }
    /// The person has seen the result in the app, or doesn't want it.
    func seen() { lockScreen?.clear() }

    /// The button on the lock screen. It means one step, so a touch that comes too late does nothing.
    private func touched(_ id: UUID, _ step: Int?) {
        guard id == brew.id, phase == .running else { return }
        if let step { if guide.index == step { next() } } else { finish() }
    }

    private func receive(_ reading: Reading, from c: Connection, at t: Double) {
        switch reading {
        case .weight(let g, let f, let d) where c === scale: idleGrams = g; run.weight(g, flow: f, deviceTime: d, at: t)
        case .pressure(let bar) where c === sensor: run.pressure(bar, at: t)
        default: return
        }
        // The screen may be off or another app in front: what happened still has to be written down.
        watchTare()
        settle()
    }

    private func beat() {
        guard !isFrozen else { return }
        if isSimulated { simulate(until: (steadyNow() - began) * speed) } else { run.tick(at: now) }
        watchTare()
        settle()
    }

    /// Runs the pretend brew ahead, for pictures and tests.
    func skip(to clock: Double) {
        guard isSimulated else { run.start(at: now - clock); for t in stride(from: 0, through: clock, by: 0.1) { run.tick(at: now - clock + t) }; _ = run.takeCues(); return settle() }
        // At nought it stands there with everything on the scale, before the first water.
        if clock == 0 { simulate(until: isTakingIce ? 8 : 0.8); if Rehearsals.has("-tare-note") { tare() }; if isTakingIce, !Rehearsals.has("-ice") { takeIce(); simulate(until: simulatedTime + 0.8) } }
        var due = 0.0
        while run.clock < clock, run.phase != .finished, simulatedTime < 900 {
            simulate(until: simulatedTime + 0.1); _ = run.takeCues()
            if isTakingIce, simulatedTime > 7 { takeIce() }
            // Does what a person would when the app leaves it to them: starts, and goes on a second after being asked.
            if run.phase == .ready || run.phase == .preparing, !auto.starts, !isTakingIce, simulatedTime > 1 { run.start(at: now) }
            if run.phase == .running { due = run.guide.isDue ? due + 0.1 : 0; if due > 1 { run.next(at: now); due = 0 } }
        }
        began = steadyNow() - simulatedTime / speed
        settle()
    }

    private func simulate(until end: Double) {
        while simulatedTime < end, run.phase != .finished {
            simulatedTime += 0.1
            let t = now
            if let (recording, _, _) = replay {
                // The recording starts one second after the screen opens.
                let clock = simulatedTime - 1
                if clock >= 0, run.phase == .ready { run.start(at: t - clock) }
                while let i = replay?.weight, i < recording.weight.count, recording.weight[i].t <= clock { let r = recording.weight[i]; run.weight(r.grams, flow: r.flow, deviceTime: r.deviceTime, at: t - clock + r.t); replay?.weight += 1 }
                while let i = replay?.pressure, i < recording.pressure.count, recording.pressure[i].t <= clock { let r = recording.pressure[i]; run.pressure(r.bar, at: t - clock + r.t); replay?.pressure += 1 }
                run.tick(at: t)
                if clock > max(recording.weight.last?.t ?? 0, recording.pressure.last?.t ?? 0) + 1 { run.finish(at: t) }
                continue
            }
            var world = barista.live(run.guide, method: plan.method, dt: 0.1, waitsForStart: startsByHand || isTakingIce)
            if isTakingIce, simulatedTime > 1, pretendIce == 0 { settle(); if (guide.total ?? 0) > 100 { tare() } }
            // Handfuls of ice, a little more than asked for, as it goes.
            if isTakingIce, let wanted = iceWanted, simulatedTime > 2 { pretendIce = min(pretendIce + 2.6, wanted + 1.4) }
            world.grams += pretendIce
            #if DEBUG
            if let at = Rehearsals.value("-touch").flatMap(Double.init), run.phase == .running, run.clock >= at, run.clock < at + 0.5 { world.grams += 185 }
            #endif
            // Through the same bytes and the same decoding a real scale uses.
            if !Rehearsals.isPast("-silent-at", run.clock) { for r in scaleBytes.receive(Packets.scale(grams: world.grams, seconds: simulatedTime), at: t) { if case .weight(let g, let f, let d) = r { idleGrams = g; run.weight(g, flow: f, deviceTime: d, at: t) } } }
            if hasSensor, !Rehearsals.isPast("-silent-at", run.clock) { for r in pressureBytes.receive(Packets.pressure(bar: world.bar), at: t) { if case .pressure(let bar) = r { run.pressure(bar, at: t) } } }
            run.tick(at: t)
        }
    }

    private func settle() {
        let was = phase
        guide = run.guide; phase = run.phase
        for cue in run.takeCues() { cues?.play(cue) }
        if was != .running, phase == .running { started() }
        let lines = run.takeLines()
        if let writer, !lines.isEmpty { Task { await writer.append(lines) } }
        if phase == .running, let writer, steadyNow() - lastFlush > 1 { lastFlush = steadyNow(); Task { await writer.flush() } }
        if Rehearsals.isPast("-asleep-at", guide.clock) { if !isAsleep { isAsleep = true; lockScreen?.sleep(self) {} } } else { lockScreen?.follow(self, at: steadyNow()) }
        if phase == .finished, was != .finished { brew = result(); lockScreen?.finish(self); if startsTimer, let scale { radio?.send(.pauseTimer, to: scale) } }
    }

    private func started() {
        brew.started = Date.now.addingTimeInterval(-run.clock)
        if replay == nil { writer = try? JournalWriter(Library.journal, brew: brew) }
        if startsTimer, let scale { radio?.send(.resetTimer, to: scale); radio?.send(.startTimer, to: scale) }
    }

    private func result() -> Brew {
        var b = run.result(into: brew)
        if replay != nil { b.simulated = true }
        return b
    }

    // MARK: Hands on the phone, all optional

    /// Sets the weight to zero before the brew. The scale does it when it can, and only its own readings say that it did.
    /// Otherwise the app counts from here and says so.
    func tare() {
        guard phase == .ready, taringUntil == nil else { return }
        tareNote = nil
        guard let scale, mayCommand, scale.takesTare else { return countFromHere(asked: false) }
        taringUntil = now + 1.8
        radio?.send(.tare, to: scale)
    }
    private func countFromHere(asked: Bool) {
        taringUntil = nil
        let there = idleGrams ?? 0
        run.tare(at: now)
        if !isSimulated || Rehearsals.has("-tare-note"), abs(there) >= 0.35 { tareNote = asked ? tr("the scale didn't go to zero. counted from \(Say.number(there, 1)) g") : tr("counted from \(Say.number(there, 1)) g in the app"); noteUntil = now + 6 }
        settle()
    }
    private func watchTare() {
        if tareNote != nil, now > noteUntil || phase != .ready { tareNote = nil }
        guard let until = taringUntil else { return }
        if phase != .ready { taringUntil = nil } else if let g = idleGrams, abs(g) < 0.35 { taringUntil = nil; run.tare(at: now) } else if now > until { countFromHere(asked: true) }
    }

    /// What the scale says about the ice, when it can be that. A server that was never set to zero can't.
    var iceReading: Double? { iceWanted.flatMap { w in guide.total.flatMap { guide.scaleIsFresh && $0 > w * 0.3 && $0 < w * 1.7 ? ($0 * 10).rounded() / 10 : nil } } }
    /// The ice is in: its weight is kept, and the brew counts from here.
    func takeIce() {
        guard isTakingIce, phase == .ready else { return }
        if let g = iceReading { brew.ice = Weighed(g, isMeasured: true) }
        isTakingIce = false; run.takesIce = false
        tare()
    }
    func start() { run.start(at: now); settle() }
    func next() { run.next(at: now); settle() }
    func back() { run.back(at: now); settle() }
    func swirl() { run.beginHandsOn(at: now); settle() }
    func swirlDone() { run.endHandsOn(at: now); settle() }
    func markDrained() { run.note(.drawdownEnd, at: now); run.finish(at: now); settle() }
    func note(_ text: String) { run.note(.note, text, at: now); settle() }
    func markFirstDrip() { run.note(.firstDrip, at: now); settle() }
    func finish() { run.finish(at: now); settle() }
    func stillGoing() { run.stillGoing(at: now); settle() }
    func keepGoing() { run.keepGoing(); settle() }

    /// Before the dripper is on the scale, the empty weight isn't known yet.
    func getReadyAgain() { run.getReady(at: now); settle() }
}
