import Brewing
import Model
import SwiftUI

enum BrewWords {
    static func numbers(_ b: Brew) -> String {
        [b.dose.map(Say.grams), (b.method.weighsBeverage ? b.beverage ?? b.finalWeight : b.finalWeight).map { "\(Say.weight($0)) g" }, b.duration > 0 ? Say.clock(b.shotTime ?? b.duration) : nil].compactMap { $0 }.joined(separator: " · ")
    }
    static func quality(_ q: Tasting.Quality) -> String { q == .fruit ? tr("fruitiness") : q == .floral ? tr("florals") : tr(choice: q.rawValue) }
    static func nature(_ n: Metric.Nature) -> String { switch n { case .measured: tr("measured"); case .calculated: tr("calculated"); case .interpreted: tr("interpreted") } }
    static func metric(_ m: Metric, _ value: Double) -> String {
        switch m.unit { case "s": value >= 60 ? Say.clock(value) : "\(Say.number(value, 0)) s"; case "g/s", "bar": "\(Say.flow(value)) \(m.unit)"; case "": m.id == "ratio" ? "1:\(Say.number(value))" : Say.number(value); default: "\(Say.number(value)) \(m.unit)" }
    }
}

/// The brew's own curve, small. A brew without readings has a flat line.
struct BrewCurve: View {
    let brew: Brew
    @Environment(Library.self) private var library
    @State private var points: [CGPoint] = []
    var body: some View {
        CurveShape(points: points).fill(brew.simulated ? Theme.soft : Theme.water)
            .overlay { if brew.recordedIn != nil, points.isEmpty { Image(systemName: brew.method.weighsBeverage ? "cup.and.saucer" : "drop").font(.title3).foregroundStyle(.quiet) } }
            .task(id: brew.updated) { points = await library.outline(of: brew) }
            .accessibilityHidden(true)
    }
}

struct CurveShape: Shape {
    let points: [CGPoint]
    nonisolated func path(in r: CGRect) -> Path {
        guard points.count > 1 else { return Path(CGRect(x: r.minX, y: r.maxY - 2, width: r.width, height: 2)) }
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            for q in points { p.addLine(to: CGPoint(x: r.minX + q.x * r.width, y: r.maxY - q.y * r.height)) }
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
        }
    }
}

extension Library {
    /// The lines of a brew to follow, and what to call it. Nil when it's gone or nothing was measured.
    func followed(_ id: UUID?) async -> (lines: Followed, name: String)? {
        guard let b = brew(id), let r = await recording(b.id), let f = await Task.detached(operation: { Followed(b, r) }).value else { return nil }
        return (f, tr("your \(b.simulated ? tr("simulated ") : "")brew, \(Say.day(b.started))"))
    }
    /// Forty-eight points between 0 and 1, enough to recognise a brew by its shape.
    func outline(of brew: Brew) async -> [CGPoint] {
        guard let r = await recording(brew.id) else { return [] }
        return await Task.detached {
            let from = brew.from, end = max(brew.to, from + 1), shot = brew.method.weighsBeverage && !r.pressure.isEmpty
            let all: [(Double, Double)] = shot ? r.steadyPressure.filter { $0.t >= from }.map { ($0.t, $0.bar) } : Analysis.curve(r, excluded: brew.excluded, shot: false, from: from, until: end).compactMap { p in p.grams.map { (p.t, $0) } }
            guard let top = all.map(\.1).max(), top > 0 else { return [] }
            var i = 0, out: [CGPoint] = []
            for n in 0...47 {
                let t = from + Double(n) / 47 * (end - from)
                while i + 1 < all.count, all[i + 1].0 <= t { i += 1 }
                out.append(CGPoint(x: Double(n) / 47, y: all[i].0 <= t ? max(all[i].1, 0) / top : 0))
            }
            return out
        }.value
    }
}

struct BrewRow: View {
    let brew: Brew
    var isChosen: Bool?
    var body: some View {
        HStack(spacing: 14) {
            if let isChosen { Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isChosen ? Theme.water : Theme.quiet) }
            ZStack { Theme.field; if let p = brew.pictures.first { PictureView(p, side: 80) } else { BrewCurve(brew: brew).padding(.top, 10) } }
                .frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 3) {
                Text(brew.title).font(.serif(.headline)).lineLimit(2)
                Text(BrewWords.numbers(brew)).font(.subheadline.monospacedDigit())
                if let r = brew.recipe { let c = brew.differences; Text(c.isEmpty ? r.name : tr("\(r.name), changed: \(c.prefix(3).map(\.short).joined(separator: ", "))\(c.count > 3 ? tr(" and more") : "")")).font(.footnote).lineLimit(2) }
                HStack(spacing: 6) {
                    Text(Say.day(brew.started))
                    if brew.simulated { Label(tr("simulated"), systemImage: "theatermasks") }
                    if brew.favorite { Image(systemName: "star.fill").accessibilityLabel(tr("favorite")) }
                }
                .font(.footnote).foregroundStyle(.quiet)
            }
            Spacer(minLength: 0)
            if let e = brew.tasting?.enjoyment { Text(Say.number(e)).font(.serif(.title2)).accessibilityLabel(tr("enjoyed \(Say.number(e)) of 10")) }
        }
        .padding(.vertical, 9).contentShape(.rect).opacity(brew.isArchived ? 0.55 : 1)
        .overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen == true ? .isSelected : [])
    }
}

struct BrewsScreen: View {
    enum Place: Hashable { case brew(UUID), compare([UUID]) }
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @State private var search = Rehearsals.value("-search") ?? ""
    @State private var filter = BrewFilter()
    @State private var isFiltering = Rehearsals.has("-filter")
    @State private var showsArchived = false
    @State private var chosen: [UUID]?
    @State private var isDeleting = false
    @State private var isSharing = false

    private var shown: [Brew] {
        let coffees = search.isEmpty ? [:] : Dictionary(library.parcel.coffees.map { ($0.id, $0) }) { a, _ in a }
        return library.parcel.brews.filter { (showsArchived || !$0.isArchived) && filter.fits($0) && $0.matches(search, coffee: $0.coffee?.id.flatMap { coffees[$0] }) }
    }
    private var isLooking: Bool { !search.isEmpty || !filter.isEmpty }
    private var picked: [Brew] { (chosen ?? []).compactMap { library.brew($0) } }

    var body: some View {
        let shown = shown
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if chosen == nil, !isLooking { LeftoverBlock() }
                if isFiltering || !filter.isEmpty { FilterChips(filter: $filter, brews: library.parcel.brews, found: shown.count).padding(.top, 6) }
                if shown.isEmpty { EmptyState(title: isLooking ? tr("nothing found") : tr("no brews yet"), text: !filter.isEmpty ? tr("no brew fits all of this.") : isLooking ? tr("try another word.") : tr("each brew is kept here with its graph. you can try a simulated one without any coffee.")) }
                ForEach(months(shown), id: \.0) { month, brews in
                    Text(month).font(.serif(.title3)).padding(.top, 22).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    ForEach(brews) { b in
                        if let ids = chosen { Button { toggle(b.id, ids) } label: { BrewRow(brew: b, isChosen: ids.contains(b.id)) }.buttonStyle(.plain) }
                        else { NavigationLink(value: Place.brew(b.id)) { BrewRow(brew: b) }.buttonStyle(.plain).itemMenu(b) }
                    }
                }
                ArchivedToggle(count: library.parcel.brews.filter(\.isArchived).count, isShown: $showsArchived)
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("brews")).searchable(text: $search, prompt: tr("coffee, brewer, recipe or taste"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !library.parcel.brews.isEmpty {
                    Button(tr("filter", "verb"), systemImage: filter.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") { withAnimation { if isFiltering { filter = BrewFilter() }; isFiltering.toggle() } }
                        .accessibilityValue(filter.isEmpty ? tr("shows all") : tr("on"))
                }
            }
            ToolbarItem(placement: .primaryAction) { if !library.parcel.brews.isEmpty { Button(chosen == nil ? tr("select") : tr("done")) { withAnimation { chosen = chosen == nil ? [] : nil } } } }
        }
        .safeAreaInset(edge: .bottom) {
            if let ids = chosen, !ids.isEmpty {
                HStack(spacing: 10) {
                    Button(tr("compare")) { navigator.open(Place.compare(ids)); chosen = nil }.buttonStyle(ChipButton(isOn: true)).disabled(!(2...4).contains(ids.count)).opacity((2...4).contains(ids.count) ? 1 : 0.4)
                    Button(tr("share")) { isSharing = true }.buttonStyle(ChipButton())
                    Button(tr("archive")) { let items = picked; Task { for i in items { await library.archive(i) } }; chosen = nil }.buttonStyle(ChipButton())
                    Button(tr("delete"), role: .destructive) { isDeleting = true }.buttonStyle(ChipButton())
                }
                .padding(12).frame(maxWidth: .infinity).background(.paper)
            }
        }
        .askToDelete(picked, title: picked.count > 1 ? tr("delete \(picked.count) brews?") : nil, isAsking: $isDeleting) { chosen = nil }
        .sheet(isPresented: $isSharing) { ShareSheet(items: picked) }
    }
    private func toggle(_ id: UUID, _ ids: [UUID]) { chosen = ids.contains(id) ? ids.filter { $0 != id } : ids + [id] }
    private func months(_ all: [Brew]) -> [(String, [Brew])] {
        var out: [(String, [Brew])] = [], last: DateComponents?
        for b in all {
            let m = Calendar.current.dateComponents([.year, .month], from: b.started)
            if m == last { out[out.count - 1].1.append(b) } else { out.append((b.started.formatted(.dateTime.month(.wide).year()).lowercased(), [b])); last = m }
        }
        return out
    }
}

/// A few questions that narrow the list down. They stay in sight as long as one of them is on.
private struct FilterChips: View {
    @Binding var filter: BrewFilter
    let brews: [Brew]
    let found: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowRow(spacing: 8) {
                PickChip(tr("kind"), options: [(false, tr("pour-overs")), (true, tr("shots"))], selection: $filter.isShot, icon: "chevron.down", none: tr("all kinds"))
                let coffees = BrewFilter.coffees(in: brews), grinders = BrewFilter.grinders(in: brews)
                if !coffees.isEmpty { PickChip(tr("coffee"), options: coffees.map { ($0, $0.name) }, selection: $filter.coffee, icon: "chevron.down", none: tr("all coffees")) }
                if grinders.count > 1 || filter.grinder != nil { PickChip(tr("grinder"), options: grinders.map { ($0, $0.name) }, selection: $filter.grinder, icon: "chevron.down", none: tr("all grinders")) }
                Button(tr("7 or more")) { filter.liked = filter.liked == nil ? 7 : nil }.modifier(Chosen(isOn: filter.liked != nil)).accessibilityAddTraits(filter.liked != nil ? .isSelected : []).accessibilityLabel(tr("enjoyed 7 or more"))
                Button(tr("favorites")) { filter.isFavorite.toggle() }.modifier(Chosen(isOn: filter.isFavorite)).accessibilityAddTraits(filter.isFavorite ? .isSelected : [])
            }
            if !filter.isEmpty {
                HStack { Text(found == 1 ? tr("one brew") : tr("\(found) brews")).foregroundStyle(.quiet); Spacer(); Button(tr("show all")) { withAnimation { filter = BrewFilter() } }.frame(minHeight: 44) }.font(.subheadline)
            }
        }
    }
}

// MARK: - One brew

struct BrewPage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var correcting = false
    @State private var timing = false
    @State private var isSharing = false

    var body: some View {
        if let b = library.brew(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 6) {
                        if b.simulated { SimulatedTag() }
                        Text(b.title).font(.serif(.largeTitle)).accessibilityAddTraits(.isHeader)
                        Text([b.recipe.map { "\($0.name)\($0.version > 1 ? tr(", version \($0.version)") : "")" }, Say.day(b.started)].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.quiet)
                        if let v = b.variation { if library.variation(v.id) != nil, let id = v.id { NavigationLink(value: RecipesScreen.Place.variation(id)) { Say.underlined(v.name, in: tr("with the variation \(v.name)")) }.buttonStyle(.plain) } else { Text(tr("with the variation \(v.name)")) } }
                        if !b.differences.isEmpty { Text(tr("changed from the recipe")).font(.footnote).foregroundStyle(.quiet).padding(.top, 4); ChangeChips(changes: b.differences, most: 8) }
                        else if b.recipe == nil { Text([tr("no recipe"), b.targetRatio.map { tr("aimed for 1:\(Say.number($0))") }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.quiet) }
                        if let app = b.recordedIn { Text(tr("brought over from \(app)")).font(.subheadline).foregroundStyle(.quiet) }
                        if b.isArchived { Label(tr("archived"), systemImage: "archivebox").font(.subheadline) }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if b.simulated { LeftoverNote(brew: b) { dismiss() } }
                        WeightRepair(brew: b) { new in Task { await library.save(new, saying: tr("the weight was corrected")) } }
                        BrewResults(brew: b, correct: { correcting = true }, time: { timing = true }) {
                            // One thing at a time: how it tasted, and when that is written down, brewing it again.
                            let isTasted = b.tasting?.isEmpty == false || b.recordedIn != nil
                            VStack(alignment: .leading, spacing: 20) {
                                tasting(b)
                                NextSteps(brew: b, isMain: isTasted, compare: { navigator.open(BrewsScreen.Place.compare([$0, b.id])) }) { navigator.brew($0) }
                            }
                        }
                    }
                    LaterWater(brew: Binding(get: { b }, set: { new in Task { await library.save(new) } }))
                    if !b.method.weighsBeverage, b.beverage == nil, b.recordedIn == nil { CupButton(brew: Binding(get: { b }, set: { new in Task { await library.save(new) } })) }
                    if !b.pictures.isEmpty { PictureStrip(pictures: b.pictures) }
                    if let n = b.notes { Block(tr("notes")) { Text(n) } }
                    WhatHappened(brew: b) { id, words in var x = b; x.rename(id, words); let y = x; Task { await library.save(y) } }
                    setup(b)
                }
                .column().padding(.vertical, 8)
            }
            .bringsPlayerInSight()
            .page().navigationBarTitleDisplayMode(.inline)
            .itemMenu(b, isRow: false) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(b.favorite ? tr("not a favorite") : tr("favorite"), systemImage: b.favorite ? "star.fill" : "star") { var x = b; x.favorite.toggle(); Task { await library.save(x) } } }
                ToolbarItem(placement: .topBarTrailing) { Button(tr("edit"), systemImage: "square.and.pencil") { editing = true } }
                ToolbarItem(placement: .topBarTrailing) { Button(tr("share or ask an assistant"), systemImage: "square.and.arrow.up") { isSharing = true } }
            }
            .sheet(isPresented: $isSharing) { ShareSheet(items: [b]) }
            .sheet(isPresented: $editing) { BrewEditor(brew: b) }
            .task(id: navigator.tasting) { if navigator.tasting == id { navigator.tasting = nil; editing = true } }
            .sheet(isPresented: $correcting) { PourCorrection(brew: b) }
            .sheet(isPresented: $timing) { TimesCorrection(brew: b) { new in Task { await library.save(new, saying: tr("the beginning and end were changed")) } } }
        } else { EmptyState(title: tr("this brew is gone"), text: "").column().page() }
    }

    @ViewBuilder private func tasting(_ b: Brew) -> some View {
        if let t = b.tasting, !t.isEmpty { Block(tr("how it tasted")) { TastingSummary(tasting: t) } }
        else if b.recordedIn != nil { Button(tr("write down how it tasted")) { editing = true }.buttonStyle(ChipButton()) }
        else { Button(tr("write down how it tasted")) { editing = true }.buttonStyle(BigButton()) }
    }

    private func setup(_ b: Brew) -> some View {
        Block(tr("made with")) {
            FactGroups(groups: MadeWith.groups(b).map { ($0.name, $0.facts) })
        }
    }
}

extension BrewPlan {
    init(again b: Brew, in library: Library) {
        let mine = library.recipe(b.recipe?.id)
        self.init(recipe: mine ?? b.recipe, variation: mine == nil ? nil : library.variation(b.variation?.id).flatMap { $0.base.id == mine?.id ? $0 : nil }, in: library)
        method = b.method; methodName = b.methodName; coffee = library.coffee(b.coffee?.id)?.id
        use(b, in: library)
        chooseBag(in: library)
    }
}

/// A small thing to do with the graph above it, quieter than what comes next.
struct GraphControl: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.foregroundStyle(.water).frame(minHeight: 44).contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1) }
}

struct BrewReading: Sendable { var trace: Trace; var analysis: Analysis; var hasReadings: Bool; var playback: Playback? }

/// The graph and what can be read from it. Each number says whether it was measured, calculated or interpreted.
struct BrewResults<Middle: View>: View {
    let brew: Brew
    var correct: (() -> Void)?
    /// Opens the page where the beginning and the end can be moved.
    var time: (() -> Void)?
    /// What comes between the graph and the numbers.
    @ViewBuilder var middle: Middle
    @Environment(Library.self) private var library
    @State private var result: Result?
    @State private var isReady = false
    @State private var explained: String?
    @State private var player: Player?
    @Environment(\.dynamicTypeSize) private var type

    private typealias Result = BrewReading

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let result, result.hasReadings {
                VStack(alignment: .leading, spacing: 14) {
                    BrewGraph(trace: result.trace, height: result.trace.beverage ? 110 : 210, player: player)
                    if let player { PlayerBar(player: player, brew: brew) { withAnimation { self.player = nil } } }
                    else {
                        FlowRow(spacing: 20) {
                            if let p = result.playback { Button(tr("replay"), systemImage: "play.fill") { let new = Player(p); withAnimation { player = new }; new.play() }.accessibilityHint(tr("plays the graph once more. nothing is brewed or saved")) }
                            if let time { Button(tr("beginning and end"), systemImage: "arrow.left.and.right", action: time).accessibilityHint(tr("moves where it began or was over")) }
                        }
                        .font(.subheadline.weight(.medium)).buttonStyle(GraphControl())
                    }
                }
            }
            else if isReady { Text(brew.recordedIn.map { tr("there's no graph, because the file from \($0) didn't hold one. its whole folder may, and bringing that in adds it here.") } ?? tr("there's no graph, because no scale or sensor was measuring.")).foregroundStyle(.quiet) }
            else { Color.clear.frame(height: 210) }
            middle
            if let a = result?.analysis {
                Block(tr("numbers")) { numbers(a.metrics) }
                if !a.stages.isEmpty { Block(tr("stages")) { VStack(spacing: 8) { ForEach(a.stages) { stage($0) } } } }
                if !a.pours.isEmpty {
                    Block(tr("pours")) { VStack(spacing: 8) { ForEach(Array(a.pours.enumerated()), id: \.element.id) { pour($0 + 1, $1, of: a.pours.last?.total ?? 1) } } } trailing: { if let correct { Button(tr("fix"), action: correct).frame(minHeight: 44) } }
                }
            }
        }
        .task(id: brew.updated) {
            let r = await library.recording(brew.id), b = brew, old = await library.followed(b.followed?.id)
            result = await Task.detached { let rec = r ?? Recording(); var trace = Trace(brew: b, recording: rec); if let old { trace.follow(old.lines, named: old.name) }; return Result(trace: trace, analysis: Analysis(brew: b, recording: rec), hasReadings: !rec.weight.isEmpty || !rec.pressure.isEmpty, playback: Playback(b, rec)) }.value
            player?.pause(); player = nil
            #if DEBUG
            if Rehearsals.has("-replay"), let p = result?.playback { let new = Player(p); player = new; if let t = Rehearsals.value("-at").flatMap(Double.init) { new.drag(to: t) } else { new.play() } }
            #endif
            isReady = true
        }
    }

    /// Two beside each other on one block. Touching one says below it how it's known.
    private func numbers(_ all: [Metric]) -> some View {
        let wide = type.isAccessibilitySize ? 1 : 2
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(stride(from: 0, to: all.count, by: wide)), id: \.self) { i in
                let row = Array(all[i..<min(i + wide, all.count)])
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 16) { ForEach(row) { metric($0) }; if row.count < wide { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) } }
                    if let m = row.first(where: { $0.id == explained }) { Text("\(m.name), \(BrewWords.nature(m.nature)): \(m.how)").font(.footnote).foregroundStyle(.quiet).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.paper, in: .rect(cornerRadius: 12)).transition(.opacity) }
                }
            }
        }
        .padding(18).block()
    }
    private func metric(_ m: Metric) -> some View {
        Button { withAnimation(.snappy) { explained = explained == m.id ? nil : m.id } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.footnote).foregroundStyle(.quiet)
                Text(BrewWords.metric(m, m.value)).font(.serif(.title3))
                if let p = planned(m) { Text(tr("planned \(p)")).font(.footnote).foregroundStyle(.quiet) }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityHint(tr("says how it's known"))
    }
    private func planned(_ m: Metric) -> String? {
        if m.id == "shotTime" || m.id == "time" && m.planned != nil, let t = brew.recipe?.time { if t.high < 60 { return t.low == t.high ? "\(Say.number(t.low, 0)) s" : tr("\(Say.number(t.low, 0)) to \(Say.number(t.high, 0)) s") }; return t.low == t.high ? Say.clock(t.low) : tr("\(Say.clock(t.low)) to \(Say.clock(t.high))") }
        return m.planned.map { BrewWords.metric(m, $0) }
    }
    private func pour(_ n: Int, _ p: PourMeasure, of all: Double) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // What was there before, and this pour on top of it.
            ZStack(alignment: .bottom) { Theme.paper; Theme.water.frame(height: 56 * min(max(p.total / max(all, 1), 0), 1)); Theme.soft.frame(height: 56 * min(max((p.total - p.added) / max(all, 1), 0), 1)) }.frame(width: 40, height: 56).clipShape(.rect(cornerRadii: .init(topLeading: 4, bottomLeading: 12, bottomTrailing: 12, topTrailing: 4))).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) { Text(tr("\(n). \(Say.clock(p.from - brew.from)) to \(Say.clock(p.to - brew.from))")).font(.headline.monospacedDigit()); Spacer(); Text(tr("to \(Say.weight(p.total)) g")).font(.serif(.title3)) }
            Text(tr("\(Say.weight(p.added)) g in \(Say.number(p.duration, 0)) s at \(Say.flow(p.averageFlow)) g/s, highest \(Say.flow(p.peakFlow))") + (p.flowVariation.map { tr(", varied by \(Say.flow($0))") } ?? "")).font(.subheadline).foregroundStyle(.quiet)
            if let s = p.pause { Text(tr("\(Say.number(s, 0)) s after the pour before it ended")).font(.subheadline).foregroundStyle(.quiet) }
            if let t = p.plannedTotal { Text(tr("the recipe asked for \(Say.number(t)) g") + (p.plannedStart.map { tr(" from \(Say.clock($0))") } ?? "") + (p.plannedFlow.map { tr(" at \(Say.flow($0)) g/s") } ?? "") + ": " + off(p.total - t, "g", tr("more", "amount"), tr("less", "amount")) + (p.plannedStart.map { ", " + off(p.from - brew.from - $0, "s", tr("late"), tr("early")) } ?? "")).font(.subheadline).foregroundStyle(.quiet) }
        }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).block()
        .accessibilityElement(children: .combine)
    }
}

private extension BrewResults {
    /// How far from the plan, in words.
    func off(_ d: Double, _ unit: String, _ over: String, _ under: String) -> String { abs(d) < 0.5 ? (unit == "g" ? tr("right on it") : tr("on time")) : "\(Say.number(abs(d), 0)) \(unit) \(d > 0 ? over : under)" }

    func stage(_ s: StageMeasure) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) { Text("\(s.id + 1). \(s.name ?? tr("stage"))").font(.headline); Spacer(); Text("\(Say.number(s.duration, 0)) s").font(.serif(.title3)) }
            Text([tr("\(Say.clock(s.from - brew.from)) to \(Say.clock(s.to - brew.from))"), s.averagePressure.map { tr("\(Say.flow($0)) bar on average") }, s.highestPressure.map { tr("highest \(Say.flow($0))") }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.quiet)
            if let g = s.gained, let f = s.averageFlow { Text(tr("\(Say.number(g)) g into the cup at \(Say.flow(f)) g/s") + (s.total.map { tr(", \(Say.number($0)) g in all") } ?? "")).font(.subheadline).foregroundStyle(.quiet) }
            if let why = s.why { Text(why).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
            let off = [s.pressureError.map { "\(Say.flow($0)) bar" }, s.flowError.map { "\(Say.flow($0)) g/s" }].compactMap { $0 }
            if !off.isEmpty { Text(tr("on average \(off.joined(separator: tr(" and "))) from the target")).font(.subheadline).foregroundStyle(.quiet) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).block()
        .accessibilityElement(children: .combine)
    }
}

/// When the app read the pours wrong. The readings themselves are never changed.
struct PourCorrection: View {
    let brew: Brew
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var pours: [Pour] = []
    @State private var recording: Recording?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let recording { var b = brew; let _ = b.pours = pours; BrewGraph(trace: Trace(brew: b, recording: recording), height: 170) }
                    ForEach($pours) { $p in
                        Block(tr("pour \((pours.firstIndex { $0.id == p.id } ?? 0) + 1)")) { DialRow { isLarge in NumberDial(name: tr("from"), unit: "s", value: known($p.from), step: 0.5, tone: .water, isWide: isLarge); NumberDial(name: tr("to"), unit: "s", value: known($p.to), step: 0.5, tone: .water, isWide: isLarge) } } trailing: { Button(tr("remove")) { let id = p.id; withAnimation { pours.removeAll { $0.id == id } } }.frame(minHeight: 44) }
                    }
                    FlowRow { Button(tr("add a pour")) { let last = pours.map(\.to).max() ?? 0; pours.append(Pour(from: last + 5, to: last + 10)) }; Button(tr("find them again")) { find() } }.buttonStyle(ChipButton())
                    Text(tr("this changes how the brew is read. the readings stay as they were.")).font(.footnote).foregroundStyle(.quiet)
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(tr("correct pours")).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { var b = brew; b.pours = pours.sorted { $0.from < $1.from }; Task { await library.save(b, saying: tr("the pours were corrected")); dismiss() } }.disabled(pours.contains { $0.to <= $0.from }) } }
            .task { recording = await library.recording(brew.id); if let p = brew.pours { pours = p } else { find() } }
        }
        .tint(.ink)
    }
    /// An emptied box keeps the time it had.
    private func known(_ b: Binding<Double>) -> Binding<Double?> { Binding(get: { (b.wrappedValue * 10).rounded() / 10 }, set: { if let v = $0 { b.wrappedValue = v } }) }
    private func find() { if let recording { pours = Analysis.detectPours(in: Analysis.curve(recording, excluded: brew.excluded, shot: false, from: brew.from, until: brew.to)) } }
}
