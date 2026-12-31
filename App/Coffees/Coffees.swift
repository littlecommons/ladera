import Model
import SwiftUI

enum BagWords {
    static func name(_ c: Model.Container) -> String { c.name ?? kind(c) }
    static func kind(_ c: Model.Container) -> String { c.style == .dose ? "single dose" : c.style.rawValue }
    static func color(_ c: RoastColor) -> String { ["\(Say.number(c.value))\(c.scale.map { " \($0)" } ?? "")", c.isGround ? "ground" : "whole beans", c.meter.map { "with \($0.name)" }].compactMap { $0 }.joined(separator: ", ") }
    /// Counts days and says nothing about freshness.
    static func age(_ a: Age) -> String { "\(a.total) \(a.total == 1 ? "day" : "days")" + (a.frozen > 0 ? ", \(a.frozen) in the freezer" : "") }
    static func short(_ a: Age) -> String { a.frozen > 0 ? "\(a.outside) d + \(a.frozen) frozen" : "\(a.total) d" }
}

extension Coffee {
    /// What searching looks through.
    var words: String { [name, roaster, country, region, farm, producer, variety, process, decaf ? "decaf" : nil, roast.map { "\($0.words) roast" }, parts.map(\.words).joined(separator: " "), tags.joined(separator: " "), roasterNotes.joined(separator: " "), notes].compactMap { $0 }.joined(separator: " ") }
    /// How much is left of what there was, when both are known.
    var level: Double? {
        let whole = openBags.compactMap(\.grams).reduce(0, +)
        guard whole > 0, let remaining else { return nil }
        return min(max(remaining / whole, 0), 1)
    }
    var isFrozen: Bool { !openBags.isEmpty && openBags.allSatisfy { b in b.isFrozen() || (b.loose ?? 1) < 0.5 && b.containers.contains { b.isFrozen($0.id) } } }
    /// The bag that would be used next.
    var age: Age? { openBags.first.flatMap { b in b.age(of: (b.loose ?? 1) < 0.5 ? b.containers.first { b.left(in: $0) > 0.05 }?.id : nil) } }
}

/// A coffee with its picture. What is left stands beside it like water in a glass.
struct CoffeeTile: View {
    let coffee: Coffee
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                if let first = coffee.pictures.first { PictureView(first, covered: coffee.level == nil ? 0 : 14) } else { NoPicture(name: coffee.name) }
                if coffee.isFrozen { Image(systemName: "snowflake").font(.subheadline.weight(.bold)).padding(9).background(.paper, in: .circle).padding(10).padding(.trailing, coffee.level == nil ? 0 : 10).accessibilityLabel("frozen") }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .trailing) { if let level = coffee.level { Level(value: level) } }
            .clipShape(.rect(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) { Text(coffee.name).font(.serif(.headline)); if coffee.favorite { Image(systemName: "star.fill").font(.caption).accessibilityLabel("favorite") } }
                if let r = coffee.roaster { Text(r).font(.subheadline).foregroundStyle(.quiet) }
                let more = [coffee.remaining.map { "\(Say.number($0, 0)) g left" }, coffee.age.map(BagWords.short)].compactMap { $0 }
                if !more.isEmpty { Text(more.joined(separator: " · ")).font(.footnote.monospacedDigit()).foregroundStyle(.quiet) }
            }
            .multilineTextAlignment(.leading)
        }
        .opacity(coffee.isArchived ? 0.55 : 1)
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

private struct Level: View {
    let value: Double
    var body: some View {
        GeometryReader { g in VStack(spacing: 0) { Theme.paper.opacity(0.75).frame(height: g.size.height * (1 - value)); Theme.ink.frame(height: 2); Theme.water } }.frame(width: 14)
            .accessibilityLabel("\(Int((value * 100).rounded())) percent left")
    }
}

/// Without a picture, the coffee's first letter on its own field. The place asks for a picture without shouting.
struct NoPicture: View {
    let name: String
    var fill = Theme.field
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack { fill; Text(name.prefix(1)).font(.number(side * 0.62)).foregroundStyle(.water).offset(y: -side * 0.03) }.frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

struct CoffeesScreen: View {
    enum Place: Hashable { case coffee(UUID), collection(UUID) }
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @State private var search = ""
    @State private var showsArchived = false
    @State private var isAdding = false
    @State private var addingCollection = false
    @Environment(\.dynamicTypeSize) private var type

    private var shown: [Coffee] {
        library.parcel.coffees.filter { showsArchived || !$0.isArchived }
            .filter { c in search.isEmpty || c.words.localizedStandardContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if shown.isEmpty { EmptyState(title: search.isEmpty ? "no coffees yet" : "nothing found", text: search.isEmpty ? "add one with a picture of its bag. a name is enough to start." : "try another word.") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 280 : 155), spacing: 16, alignment: .top)], spacing: 24) {
                    ForEach(shown) { c in NavigationLink(value: Place.coffee(c.id)) { CoffeeTile(coffee: c) }.buttonStyle(.plain).itemMenu(c) }
                }
                if search.isEmpty {
                    let lists = library.parcel.collections.filter { showsArchived || !$0.isArchived }
                    Block("collections") {
                        VStack(spacing: 0) {
                            ForEach(lists) { l in NavigationLink(value: Place.collection(l.id)) { CollectionRow(collection: l) }.buttonStyle(.plain).itemMenu(l) }
                            if lists.isEmpty { Text("for advent calendars, tastings or anything you'd like to keep together.").foregroundStyle(.quiet).frame(maxWidth: .infinity, alignment: .leading) }
                        }
                    } trailing: { Button("add collection", systemImage: "plus") { addingCollection = true }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44) }
                }
                ArchivedToggle(count: library.parcel.coffees.filter(\.isArchived).count + library.parcel.collections.filter(\.isArchived).count, isShown: $showsArchived)
            }
            .column(1100).padding(.vertical, 8)
        }
        .page().navigationTitle("coffees").searchable(text: $search, prompt: "name, roaster, origin or note")
        .toolbar { ToolbarItem(placement: .primaryAction) { Menu("add", systemImage: "plus") { Button("add a coffee", systemImage: "square.and.pencil") { isAdding = true }; ImportButtons(); AssistantButton(task: .coffee) } } }
        .sheet(isPresented: $isAdding) { CoffeeEditor(coffee: Coffee(name: ""), isNew: true) { navigator.open(Place.coffee($0.id)) } }
        .sheet(isPresented: $addingCollection) { CollectionEditor(collection: Model.Collection(name: "")) }
    }
}

private struct CollectionRow: View {
    let collection: Model.Collection
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) { Text(collection.name).font(.serif(.headline)); Text("\(collection.entries.count) \(collection.entries.count == 1 ? "coffee" : "coffees")").font(.subheadline).foregroundStyle(.quiet) }
            Spacer(); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
        }
        .padding(.vertical, 12).contentShape(.rect).opacity(collection.isArchived ? 0.55 : 1)
        .overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
    }
}

struct CoffeePage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var bag: Bag?
    @State private var dividing: Bag?
    @State private var showsAll = false

    var body: some View {
        if let c = library.coffee(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header(c)
                    Button("brew it") { navigator.brew(BrewPlan(coffee: c, in: library)) }.buttonStyle(BigButton())
                    Block("bags") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(c.bags.sorted { ($0.finished == nil ? 0 : 1) < ($1.finished == nil ? 0 : 1) }) { b in
                                VStack(alignment: .leading, spacing: 8) {
                                    NavigationLink(value: BagPlace(coffee: c.id, bag: b.id)) { BagCard(bag: b) }.buttonStyle(.plain)
                                    if b.finished == nil {
                                        FlowRow {
                                            if let k = b.containers.first(where: { $0.archived == nil && b.left(in: $0) > 0.05 }) { Button("brew \(b.isFrozen(k.id) ? "a frozen" : "a") \(BagWords.kind(k)), \(Say.grams(b.left(in: k)))", systemImage: b.isFrozen(k.id) ? "snowflake" : "drop") { var p = BrewPlan(coffee: c, in: library); p.take(k, of: b); navigator.brew(p) } }
                                            if (b.loose ?? 1) > 1 { Button("freeze in doses", systemImage: "square.split.2x2") { dividing = b } }
                                        }
                                        .buttonStyle(ChipButton())
                                    }
                                }
                            }
                            if c.bags.isEmpty { Text("add a bag to follow its age, its freezing and what's left.").foregroundStyle(.quiet) }
                        }
                    } trailing: { Button("add bag", systemImage: "plus") { bag = Bag(roasted: nil, grams: nil) }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44) }
                    LikedMost(coffee: c)
                    facts(c)
                    if let n = c.notes { Block("your notes") { Text(n) } }
                    if c.pictures.count > 1 { Block("pictures") { PictureStrip(pictures: c.pictures) } }
                    collections(c)
                    HowYouBrewIt(coffee: c)
                    let brews = library.parcel.brews.filter { $0.coffee?.id == c.id }
                    if !brews.isEmpty { Block("brews") { VStack(spacing: 0) { ForEach(showsAll ? brews : Array(brews.prefix(8))) { b in NavigationLink(value: BrewsScreen.Place.brew(b.id)) { BrewRow(brew: b) }.buttonStyle(.plain) }; if brews.count > 8 { Button(showsAll ? "only the latest" : "show all \(brews.count)") { withAnimation { showsAll.toggle() } }.buttonStyle(ChipButton(rest: Theme.block)).padding(.top, 10) } } } }
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(c.name).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
            .itemMenu(c, isRow: false) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(c.favorite ? "not a favorite" : "favorite", systemImage: c.favorite ? "star.fill" : "star") { var x = c; x.favorite.toggle(); Task { await library.save(x) } } }
                ToolbarItem(placement: .topBarTrailing) { Button("edit", systemImage: "square.and.pencil") { editing = true } }
            }
            .sheet(isPresented: $editing) { CoffeeEditor(coffee: c, isNew: false) }
            .sheet(item: $bag) { b in BagEditor(bag: b, isNew: true) { new in var x = c; x.bags.append(new); Task { await library.save(x) } } }
            .sheet(item: $dividing) { b in DivideSheet(bag: b, usual: library.usualDose(c.id)) { d in library.divide(b.id, of: c.id, d) } }
        } else { EmptyState(title: "this coffee is gone", text: "brews made with it stay as they are.").column().page() }
    }

    /// Which collections it is in, and putting it in another.
    @ViewBuilder private func collections(_ c: Coffee) -> some View {
        let all = library.parcel.collections.filter { !$0.isArchived }
        if !all.isEmpty {
            FlowRow {
                ForEach(all.filter { $0.entries.contains { $0.coffee?.id == c.id } }) { l in NavigationLink(value: CoffeesScreen.Place.collection(l.id)) { Label(l.name, systemImage: "rectangle.stack") } }
                Menu("add to a collection", systemImage: "plus") {
                    ForEach(all.filter { !$0.entries.contains { $0.coffee?.id == c.id } }) { l in
                        Button(l.name) {
                            var x = l; x.entries.append(.init(number: l.numbered ? (l.entries.compactMap(\.number).max() ?? 0) + 1 : nil, coffee: Link(id: c.id, name: c.name)))
                            let y = x; Task { await library.save(y, saying: "it's in “\(y.name)” now") }
                        }
                    }
                }
            }
            .buttonStyle(ChipButton())
        }
    }

    private func header(_ c: Coffee) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let p = c.pictures.first { PictureView(p, side: 700, shape: PictureView.page).aspectRatio(PictureView.page, contentMode: .fit).clipShape(.rect(cornerRadius: 24)) }
            else { Button { editing = true } label: { NoPicture(name: c.name).frame(height: 150).overlay(alignment: .bottomTrailing) { Label("add a picture", systemImage: "camera").font(.subheadline.weight(.medium)).padding(14) }.clipShape(.rect(cornerRadius: 24)) }.buttonStyle(.plain).accessibilityLabel("add a picture") }
            VStack(alignment: .leading, spacing: 4) {
                Text(c.name).font(.serif(.largeTitle)).accessibilityAddTraits(.isHeader)
                if let r = c.roaster { Text(r).font(.serif(.title3)) }
                if c.decaf { Text("decaf").font(.serif(.title3)).foregroundStyle(.quiet) }
                if !c.roasterNotes.isEmpty { Text(c.roasterNotes.joined(separator: ", ")).foregroundStyle(.quiet) }
                if c.isArchived { Label("archived", systemImage: "archivebox").font(.subheadline) }
            }
        }
    }

    @ViewBuilder private func facts(_ c: Coffee) -> some View {
        let rows: [(String, String?)] = [("country", c.country), ("region", c.region), ("farm", c.farm), ("producer", c.producer), ("variety", c.variety), ("process", c.process), ("altitude", c.altitude.map { $0.low == $0.high ? "\(Say.number($0.low, 0)) m" : "\(Say.number($0.low, 0))–\(Say.number($0.high, 0)) m" }), ("harvest", c.harvest), ("link", c.link), ("tags", c.tags.isEmpty ? nil : c.tags.joined(separator: ", "))]
        let said: [(String, String?)] = [("roast, as the bag says", c.roast?.words), ("meant for", c.meant?.words), ("a blend of", c.parts.filter { !$0.isEmpty }.map(\.words).joined(separator: "\n"))]
        let known = (rows + said).filter { $0.1?.isEmpty == false }
        if !known.isEmpty { Block("about it") { FactSheet(known) } }
    }
}

struct PictureStrip: View {
    let pictures: [Picture]
    var body: some View {
        ScrollView(.horizontal) { HStack(spacing: 12) { ForEach(pictures) { p in VStack(alignment: .leading, spacing: 6) { PictureView(p, side: 300).frame(width: 220, height: 220).clipShape(.rect(cornerRadius: 18)); if let c = p.caption { Text(c).font(.footnote).foregroundStyle(.quiet).frame(maxWidth: 220, alignment: .leading) } }.accessibilityElement(children: .combine).accessibilityLabel(p.caption ?? "picture") } } }.scrollIndicators(.hidden)
    }
}

struct CoffeeEditor: View {
    @State var coffee: Coffee
    let isNew: Bool
    var made: (Coffee) -> Void = { _ in }
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var original: Coffee?
    @State private var added: [UUID: Data] = [:]
    @State private var firstBag = Bag()
    @State private var freezes = false
    @State private var doses: Double? = 1
    @State private var size: Double? = 15
    @State private var isLeaving = false
    /// Lines from pictures of the bag that have no place yet. Nil before a picture was read.
    @State private var unplaced: [String]?
    @State private var foundAny = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        PicturePicker(pictures: $coffee.pictures, added: $added, onAdd: { if isNew { await read($0) } }, showsPage: true, invitation: isNew ? "take a picture of the bag, and what it says is filled in. it's read on this device." : "no picture yet")
                        if unplaced != nil { ReadFromBag(coffee: $coffee, rest: Binding(get: { unplaced ?? [] }, set: { unplaced = $0 }), foundAny: foundAny) }
                    }
                    // Written the way the coffee's page shows it.
                    VStack(alignment: .leading, spacing: 4) {
                        HeadlineField("name", text: Binding(get: { coffee.name }, set: { coffee.name = $0 }), style: .largeTitle)
                        HeadlineField("roaster", text: Binding(get: { coffee.roaster ?? "" }, set: { coffee.roaster = $0.isEmpty ? nil : $0 }), style: .title3)
                        FactFields(fields: [.words("notes on the bag", $coffee.roasterNotes)]).padding(.top, 10)
                    }
                    if isNew { Block("this bag") { thisBag } }
                    Block("where it's from") {
                        FactFields(fields: [.text("country", $coffee.country), .text("region", $coffee.region), .text("farm", $coffee.farm), .text("producer", $coffee.producer),
                                            .text("variety", $coffee.variety), .text("process", $coffee.process), .span("altitude", "m", $coffee.altitude), .text("harvest", $coffee.harvest)])
                        if !coffee.parts.isEmpty { BlendEditor(parts: $coffee.parts).padding(.top, 10) }
                    }
                    Block("what the bag says") { onTheBag }
                    Block("yours") { FactFields(fields: [.long("your notes", $coffee.notes), .words("tags", $coffee.tags), .long("link", $coffee.link)]) } trailing: {
                        Button { coffee.favorite.toggle() } label: { Label("favorite", systemImage: coffee.favorite ? "star.fill" : "star") }.buttonStyle(ChipButton(isOn: coffee.favorite)).accessibilityAddTraits(coffee.favorite ? .isSelected : [])
                    }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle(isNew ? "new coffee" : "edit coffee").navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("cancel") { if coffee == original { dismiss() } else { isLeaving = true } } }
                ToolbarItem(placement: .confirmationAction) { Button("save") { save() }.disabled(coffee.name.trimmingCharacters(in: .whitespaces).isEmpty || isNew && freezes && tooMany) }
            }
            .confirmationDialog("leave without saving?", isPresented: $isLeaving, titleVisibility: .visible) { Button("don't save", role: .destructive) { dismiss() }; Button("keep editing", role: .cancel) {} }
        }
        .tint(.ink).interactiveDismissDisabled(coffee != original)
        .onAppear { if original == nil { original = coffee; size = library.usualDose() } }
        .onChange(of: freezes) { if freezes, let g = firstBag.grams, let s = size, s > 0 { doses = max((g / s).rounded(.down), 1) } }
        .onChange(of: size) { if freezes, let g = firstBag.grams, let s = size, s > 0 { doses = max((g / s).rounded(.down), 1) } }
        .onChange(of: firstBag.grams) { if freezes, let g = firstBag.grams, let s = size, s > 0 { doses = max((g / s).rounded(.down), 1) } }
    }
    /// Choices out of a few words. One that isn't made is a chip and no empty row.
    private var onTheBag: some View {
        FlowRow {
            PickChip("roast", options: Roast.allCases.map { ($0, $0.words) }, selection: $coffee.roast) { "\($0) roast" }
            PickChip("meant for", options: Meant.allCases.map { ($0, $0.words) }, selection: $coffee.meant) { "for \($0)" }
            Button { coffee.decaf.toggle() } label: { if coffee.decaf { Text("decaf") } else { Label("decaf", systemImage: "plus") } }
                .modifier(Chosen(isOn: coffee.decaf)).accessibilityAddTraits(coffee.decaf ? .isSelected : [])
            if coffee.parts.isEmpty { Button { withAnimation { coffee.parts = [BlendPart(), BlendPart()] } } label: { Label("it's a blend", systemImage: "plus") }.buttonStyle(WaitingChip()) }
        }
    }
    private var thisBag: some View {
        VStack(alignment: .leading, spacing: 8) {
            DialRow { isLarge in
                DayDial(name: "roasted", day: $firstBag.roasted, isWide: isLarge)
                NumberDial(name: "weight", unit: "g", value: $firstBag.grams, step: 10, usual: 250, tone: .soft, isWide: isLarge)
            }
            VStack(spacing: 0) {
                Toggle(isOn: $freezes.animation(.snappy)) { Label("freeze it in doses now", systemImage: "snowflake") }.tint(.water).padding(.horizontal, 18).frame(minHeight: 60)
                if freezes {
                    DialRow { isLarge in
                        NumberDial(name: "each", unit: "g", value: $size, step: 0.5, tone: .soft, isWide: isLarge); NumberDial(name: "how many", unit: "", value: $doses, step: 1, tone: .soft, isWide: isLarge)
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                    if let g = firstBag.grams { let rest = g - (doses ?? 0) * (size ?? 0); Text(rest < -0.05 ? "that's more than there is" : "\(Say.grams(rest)) stay loose in the bag").font(.subheadline).foregroundStyle(rest < -0.05 ? Theme.alert : Theme.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 16) }
                }
            }
            .block()
        }
    }

    private func read(_ picture: Data) async {
        let lines = await BagReader.lines(in: picture)
        let bag = BagText(lines, roasters: Array(Set(library.parcel.coffees.compactMap(\.roaster))))
        var c = coffee, b = firstBag
        bag.fill(&c, &b)
        withAnimation {
            coffee = c; firstBag = b; foundAny = foundAny || !lines.isEmpty
            // The back of a bag can bring a second name. It waits with the other lines.
            let other = bag.name.map { $0 == c.name ? [] : [$0] } ?? []
            unplaced = (unplaced ?? []) + (other + bag.rest).filter { !(unplaced ?? []).contains($0) }
        }
    }
    private var tooMany: Bool { let all = (doses ?? 0) * (size ?? 0); return all <= 0 || (doses ?? 0) > 100 || firstBag.grams.map { all > $0 + 0.05 } ?? false }
    private func save() {
        coffee.parts.removeAll(where: \.isEmpty)
        if isNew, freezes { try? firstBag.divide(into: Int(doses ?? 0), of: size ?? 0, style: .dose, freeze: true) }
        if isNew, firstBag.roasted != nil || firstBag.grams != nil || !firstBag.containers.isEmpty { coffee.bags = [firstBag] }
        Task { if await library.save(coffee, pictures: added) { dismiss(); if isNew { made(coffee) } } }
    }
}

/// A chip that opens a few choices, and shows the one that was made.
private struct PickChip<T: Hashable>: View {
    let name: String, options: [(T, String)], words: (String) -> String
    @Binding var selection: T?
    init(_ name: String, options: [(T, String)], selection: Binding<T?>, words: @escaping (String) -> String) { self.name = name; self.options = options; _selection = selection; self.words = words }
    var body: some View {
        let chosen = options.first { $0.0 == selection }?.1
        Menu {
            Picker(name, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag(Optional($0.0)) } }
            if selection != nil { Divider(); Button("not set") { selection = nil } }
        } label: { if let chosen { Text(words(chosen)) } else { Label(name, systemImage: "plus") } }
        .modifier(Chosen(isOn: chosen != nil)).accessibilityLabel(name).accessibilityValue(chosen ?? "not set")
    }
}
private struct Chosen: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View { if isOn { content.buttonStyle(ChipButton(isOn: true)) } else { content.buttonStyle(WaitingChip()) } }
}

private struct BlendEditor: View {
    @Binding var parts: [BlendPart]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array($parts.enumerated()), id: \.element.id) { i, $p in
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text("part \(i + 1) of the blend").font(.serif(.headline)); Spacer(); Button("remove part \(i + 1)", systemImage: "minus.circle") { let id = p.id; withAnimation { parts.removeAll { $0.id == id } } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44) }
                    FactFields(fields: [.number("share", "%", $p.share), .text("country", $p.country), .text("region", $p.region), .text("variety", $p.variety), .text("process", $p.process)])
                }
            }
            Button("add a part") { withAnimation { parts.append(BlendPart()) } }.buttonStyle(ChipButton(rest: Theme.block))
        }
    }
}

/// The brew they gave the highest number, with what is needed to make it again. It never says why it was good.
struct LikedMost: View {
    let coffee: Coffee
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    var body: some View {
        let all = [false, true].compactMap { library.parcel.brews.liked(with: coffee.id, isShot: $0) }
        if !all.isEmpty {
            Block("you liked this most") { VStack(spacing: 10) { ForEach(all) { card($0, isAlone: all.count == 1) } } }
        }
    }
    private func card(_ b: Brew, isAlone: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: BrewsScreen.Place.brew(b.id)) {
                HStack(alignment: .top, spacing: 14) {
                    Text(Say.number(b.tasting?.enjoyment ?? 0)).font(.number(54)).accessibilityLabel("you gave it \(Say.number(b.tasting?.enjoyment ?? 0)) of 10")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(b.recipe?.name ?? (b.method.weighsBeverage ? "a shot" : "a pour-over")).font(.serif(.headline))
                        Text(BrewWords.numbers(b)).font(.subheadline.monospacedDigit())
                        Text([b.temperature.map { "\(Say.number($0)) °C" }, b.setup.grind.map { "grind \($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                        Text([Say.day(b.started), b.tasting?.words.isEmpty == false ? b.tasting?.words.prefix(3).joined(separator: ", ") : nil].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet)
                    }
                    .multilineTextAlignment(.leading).padding(.top, 6)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).padding(.top, 12).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button("brew it again", systemImage: "drop.fill") { navigator.brew(BrewPlan(again: b, in: library)) }.buttonStyle(ChipButton(isOn: true))
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
    }
}

struct CollectionPage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    var body: some View {
        if let l = library.parcel.collections.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(l.name).font(.serif(.largeTitle)).accessibilityAddTraits(.isHeader)
                    if let n = l.notes { Text(n) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 16, alignment: .top)], spacing: 24) {
                        ForEach(l.entries) { e in
                            VStack(alignment: .leading, spacing: 6) {
                                if l.numbered, let n = e.number { Text("\(n)").font(.serif(.title2)) }
                                if let c = library.coffee(e.coffee?.id) { NavigationLink(value: CoffeesScreen.Place.coffee(c.id)) { CoffeeTile(coffee: c) }.buttonStyle(.plain) }
                                else { Text(e.coffee?.name ?? "not opened yet").font(.serif(.headline)).foregroundStyle(.quiet) }
                                if let d = e.opened { Text("opened \(Say.day(d))").font(.footnote).foregroundStyle(.quiet) }
                                if let n = e.note { Text(n).font(.footnote) }
                                if let v = library.parcel.variations.first(where: { $0.collection?.id == l.id && $0.coffee?.id != nil && $0.coffee?.id == e.coffee?.id && !$0.isArchived }) { NavigationLink(value: RecipesScreen.Place.variation(v.id)) { Text("\(v.base.name), changed").font(.footnote).underline() }.buttonStyle(.plain) }
                            }
                        }
                    }
                    if l.entries.isEmpty { Text("nothing in it yet. edit it to add coffees.").foregroundStyle(.quiet) }
                }
                .column(1100).padding(.vertical, 8)
            }
            .page().navigationBarTitleDisplayMode(.inline)
            .itemMenu(l, isRow: false) { dismiss() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("edit", systemImage: "square.and.pencil") { editing = true } } }
            .sheet(isPresented: $editing) { CollectionEditor(collection: l) }
        } else { EmptyState(title: "this collection is gone", text: "the coffees that were in it are still here.").column().page() }
    }
}

struct CollectionEditor: View {
    @State var collection: Model.Collection
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) { HeadlineField("name", text: $collection.name, style: .largeTitle); SwitchBlock("numbered, like a calendar", isOn: $collection.numbered); FactFields(fields: [.long("notes", $collection.notes)]) }
                    Block("coffees") {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach($collection.entries) { $e in
                                VStack(alignment: .leading, spacing: 4) {
                                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                                    layout {
                                        if collection.numbered { NumberField(name: "number", unit: "", value: Binding(get: { e.number.map(Double.init) }, set: { e.number = $0.map { Int($0) } })).font(.serif(.title)).frame(minWidth: 62, minHeight: 62).padding(.horizontal, 6).block(.soft) }
                                        MenuField("coffee", value: e.coffee?.name ?? "not opened yet") {
                                            ForEach(library.parcel.coffees.filter { !$0.isArchived || $0.id == e.coffee?.id }) { c in Button { e.coffee = Link(id: c.id, name: c.name) } label: { if c.id == e.coffee?.id { Label(c.name, systemImage: "checkmark") } else { Text(c.name) } } }
                                            if e.coffee != nil { Divider(); Button("not opened yet") { e.coffee = nil } }
                                        }
                                        Button("remove", systemImage: "minus.circle") { let id = e.id; withAnimation { collection.entries.removeAll { $0.id == id } } }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                    FactFields(fields: [.day("opened", $e.opened), .text("note", $e.note)])
                                }
                            }
                            Button("add one") { withAnimation { collection.entries.append(.init(number: collection.numbered ? (collection.entries.compactMap(\.number).max() ?? 0) + 1 : nil)) } }.buttonStyle(ChipButton(rest: Theme.block))
                        }
                    }
                }
                .column().padding(.vertical, 12)
            }
            .page().navigationTitle("collection").navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("save") { Task { await library.save(collection); dismiss() } }.disabled(collection.name.trimmingCharacters(in: .whitespaces).isEmpty) } }
        }
        .tint(.ink)
    }
}
