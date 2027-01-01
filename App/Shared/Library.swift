import Brewing
import Exchange
import Model
import OSLog
import Storage
import SwiftUI

/// Everything the person keeps, ready for the screens. Each change goes to the phone's storage first.
@Observable final class Library {
    private(set) var parcel = Parcel()
    /// The links this person made, with their secret keys, newest first. They are apart from everything that can be shared.
    private(set) var links: [MyLink] = []
    private(set) var isLoaded = false
    /// Why nothing can be saved, when it can't.
    private(set) var trouble: String?
    /// When something was last changed, also before the app was closed.
    private(set) var changed = UserDefaults.standard.object(forKey: "changed") as? Date { didSet { UserDefaults.standard.set(changed, forKey: "changed") } }
    /// Shown for a moment after something that can be undone.
    var notice: Notice?

    struct Notice: Identifiable { let id = UUID(); var text: String; var undo: [Change] }

    @ObservationIgnored private var store: Store?
    @ObservationIgnored private var telling: Task<Void, Never>?
    @ObservationIgnored private let thumbnails = NSCache<NSString, ShownPicture>()
    private let log = Logger(subsystem: "coffee", category: "library")

    nonisolated static var folder: URL { URL.applicationSupportDirectory.appending(path: "Coffee") }
    nonisolated static let journal = Journal(url: Rehearsals.libraryURL.deletingLastPathComponent().appending(path: "brew.journal"))

    func open(at url: URL = Library.folder.appending(path: "library.sqlite")) async {
        do {
            let store = try await Task.detached { try Store(url: url) }.value
            self.store = store
            if try await store.fact("seeded") == nil {
                var seeds: [Change] = []
                // Only recipes. Everything else in Seeds is for tests.
                for x in Seeds.recipes { seeds.append(try .save(x)) }
                try await store.apply(seeds)
                try await store.setFact("seeded", Data("1".utf8))
            }
            // After a change of language. One that somebody changed stays as they have it.
            let retold = Parcel.retold(try await store.all(Recipe.self).items)
            if !retold.isEmpty { try await store.apply(retold.map { try Change.save($0) }) }
            try await reload()
        } catch StorageError.madeByNewerVersion {
            trouble = tr("your coffees were saved by a newer version of this app. update it to see them. nothing was changed.")
        } catch {
            log.error("storage: \(error)")
            trouble = tr("your coffees couldn't be opened. nothing was deleted. restart the phone and try again.")
        }
        isLoaded = true
        tellWidgets()
    }
    /// Only the newest state is worth writing.
    private func tellWidgets() { telling?.cancel(); telling = Task { try? await Task.sleep(for: .milliseconds(200)); if !Task.isCancelled { await refreshWidgets() } } }

    private func reload() async throws {
        guard let store else { return }
        var p = Parcel(), bad = 0
        func read<T: Item>(_ type: T.Type) async throws -> [T] { let r = try await store.all(type); bad += r.unreadable; return r.items }
        p.coffees = try await read(Coffee.self).sorted { $0.created > $1.created }
        p.variations = try await read(Variation.self).sorted { ($0.number ?? .max, $0.created) < ($1.number ?? .max, $1.created) }
        p.accessories = try await read(Accessory.self).sorted { $0.name < $1.name }
        p.vessels = try await read(Vessel.self).sorted { $0.name < $1.name }
        p.recipes = try await read(Recipe.self).sorted { ($0.name.lowercased(), $0.version) < ($1.name.lowercased(), $1.version) }
        p.brews = try await read(Brew.self).sorted { $0.started > $1.started }
        p.grinders = try await read(Grinder.self).sorted { $0.name < $1.name }
        p.brewers = try await read(Brewer.self).sorted { $0.name < $1.name }
        p.waters = try await read(Water.self).sorted { $0.name < $1.name }
        p.collections = try await read(Collection.self).sorted { $0.created > $1.created }
        p.devices = try await read(Device.self).sorted { $0.created < $1.created }
        parcel = p
        links = try await store.facts(MyLink.place).values.compactMap { try? JSON.decoder().decode(MyLink.self, from: $0) }.sorted { $0.made > $1.made }
        if isLoaded { tellWidgets() }
        if bad > 0 { trouble = tr("\(bad) \(bad == 1 ? tr("item") : tr("items")) couldn't be read. they are still on your phone.") }
    }

    /// Applies changes, and offers to take them back when there is something to say about them.
    @discardableResult
    func apply(_ changes: [Change], saying text: String? = nil) async -> Bool {
        guard let store, !changes.isEmpty else { return store != nil }
        do {
            let undo = try await store.apply(changes)
            changed = .now
            try await reload()
            if let text { withAnimation { notice = Notice(text: text, undo: undo) } }
            return true
        } catch {
            log.error("saving: \(error)")
            withAnimation { notice = Notice(text: tr("that couldn't be saved. is the phone full?"), undo: []) }
            return false
        }
    }

    /// Saves what an import brings. Photos of another app can be hundreds, so they go in a few at a time, and only then
    /// the items that show them, all at once. Stopped or failed, nothing stays.
    func bring(_ plan: ImportPlan, saying text: String, progress: (Int, Int) -> Void) async -> [Change]? {
        guard let store else { return nil }
        let photos = plan.chosenPhotos
        var undo: [Change] = [], lost: Set<UUID> = [], at = 0
        do {
            while at < photos.count {
                progress(at, photos.count)
                try Task.checkCancellation()
                let some = photos[at..<min(at + 4, photos.count)]
                let ready = await withTaskGroup(of: (UUID, Data?).self) { g in
                    for id in some { g.addTask { (id, plan.photo(id)) } }
                    var out: [(UUID, Data?)] = []
                    for await one in g { out.append(one) }
                    return out
                }
                lost.formUnion(ready.filter { $0.1 == nil }.map(\.0))
                undo = try await store.apply(ready.compactMap { id, data in data.map { .putPicture(id, $0) } }) + undo
                at += some.count
            }
            let gone = lost
            let changes = try await Task.detached { try plan.changes(without: gone) }.value
            try Task.checkCancellation()
            undo = try await store.apply(changes) + undo
            changed = .now
            try await reload()
            withAnimation { notice = Notice(text: text + (lost.isEmpty ? "" : lost.count == 1 ? tr(". one picture couldn't be read") : tr(". \(lost.count) pictures couldn't be read")), undo: undo) }
            return changes
        } catch {
            if !undo.isEmpty { _ = try? await store.apply(undo); try? await reload() }
            if !(error is CancellationError) { log.error("importing: \(error)"); withAnimation { notice = Notice(text: tr("that couldn't be imported. nothing was changed"), undo: []) } }
            return nil
        }
    }

    /// Without an undo, because what is online doesn't come back with it.
    @discardableResult
    func keep(_ link: MyLink) async -> Bool { guard let data = try? JSON.encoder().encode(link) else { return false }; return await apply([.putFact(link.fact, data)]) }
    @discardableResult
    func forget(_ link: MyLink) async -> Bool { await apply([.deleteFact(link.fact)]) }
    /// The key for a link that is about to be made. It is written down before anything is sent, so a second try after a lost
    /// answer, even after a restart, uses the same one.
    func newLinkKey(for recipe: UUID) async -> String? {
        let place = tr("linking \(recipe)")
        if let old = try? await store?.fact(place), let key = String(data: old, encoding: .utf8), !links.contains(where: { $0.key == key }) { return key }
        let key = MyLink.newKey()
        return await apply([.putFact(place, Data(key.utf8))]) ? key : nil
    }

    func undo(_ notice: Notice) async { withAnimation { self.notice = nil }; await apply(notice.undo) }

    @discardableResult
    func save<T: Item>(_ item: T, pictures: [UUID: Data] = [:], saying text: String? = nil) async -> Bool {
        var item = item; item.updated = .now
        guard let change = try? Change.save(item) else { return false }
        let counted = (item as? Brew).map(recounted) ?? []
        // Pictures the item no longer shows go away with this change, and come back if it is undone.
        let before = (parcel[T.kind].first { $0.id == item.id }).map(Self.pictureIDs) ?? [], after = Self.pictureIDs(item)
        let shared = Set(parcel.pictureIDs.filter { !before.contains($0) })
        let gone = before.filter { !after.contains($0) && !shared.contains($0) }.map { Change.deletePicture($0) }
        return await apply([change] + counted + pictures.filter { after.contains($0.key) }.map { .putPicture($0, $1) } + gone, saying: text)
    }

    /// When the coffee, the bag or the dose of a brew was corrected, what is left of the coffee changes with it.
    private func recounted(_ b: Brew) -> [Change] {
        guard !b.simulated, let old = brew(b.id), old.coffee?.id != b.coffee?.id || old.coffee?.bag != b.coffee?.bag || old.coffee?.container != b.coffee?.container || old.dose != b.dose else { return [] }
        var out: [Change] = []
        if old.coffee?.id != b.coffee?.id, var c = coffee(old.coffee?.id) { c.recordBrew(b.id, grams: nil, bag: nil, container: nil); if let x = try? Change.save(c) { out.append(x) } }
        if var c = coffee(b.coffee?.id) { c.recordBrew(b.id, grams: b.dose, bag: b.coffee?.bag, container: b.coffee?.container, day: Day(b.started)); if let x = try? Change.save(c) { out.append(x) } }
        return out
    }

    private static func pictureIDs(_ item: any Item) -> [UUID] { item.shownPictures.map(\.id) }

    func archive(_ item: any Item, _ away: Bool = true) async {
        func put<T: Item>(_ item: T) async { var x = item; x.archived = away ? .now : nil; await save(x, saying: away ? tr("“\(item.title)” was archived") : tr("“\(item.title)” is back")) }
        await put(item)
    }

    func delete(_ items: [any Item], givingBack: Bool = false) async {
        let back = givingBack ? Removal.returnable(items, in: parcel) : 0
        let what = (items.count == 1 ? tr("“\(items[0].title)” was deleted") : tr("\(items.count) items were deleted")) + (back > 0 ? tr(", and \(Say.grams(back)) of coffee went back") : "")
        await apply(Removal.changes(deleting: items, givingBack: givingBack, in: parcel), saying: what)
    }

    // MARK: Looking things up

    func coffee(_ id: UUID?) -> Coffee? { id.flatMap { id in parcel.coffees.first { $0.id == id } } }
    func recipe(_ id: UUID?) -> Recipe? { id.flatMap { id in parcel.recipes.first { $0.id == id } } }
    func brew(_ id: UUID?) -> Brew? { id.flatMap { id in parcel.brews.first { $0.id == id } } }
    func grinder(_ id: UUID?) -> Grinder? { id.flatMap { id in parcel.grinders.first { $0.id == id } } }
    func brewer(_ id: UUID?) -> Brewer? { id.flatMap { id in parcel.brewers.first { $0.id == id } } }
    func variation(_ id: UUID?) -> Variation? { id.flatMap { id in parcel.variations.first { $0.id == id } } }
    func accessory(_ id: UUID?) -> Accessory? { id.flatMap { id in parcel.accessories.first { $0.id == id } } }
    func vessel(_ id: UUID?) -> Vessel? { id.flatMap { id in parcel.vessels.first { $0.id == id } } }
    func water(_ id: UUID?) -> Water? { id.flatMap { id in parcel.waters.first { $0.id == id } } }

    /// The brews that have readings.
    func measured() async -> Set<UUID> { (try? await store?.recordingIDs()) ?? [] }
    func recording(_ brew: UUID) async -> Recording? { try? await store?.recording(for: brew) }
    func pictureData(_ id: UUID, fresh: [UUID: Data] = [:]) async -> Data? { if let d = fresh[id] { return d }; return try? await store?.picture(id) }

    /// The part of a picture a place shows, no larger than it is shown there.
    func picture(_ p: Picture, side: CGFloat, shape: Double = 1, fresh: Data? = nil) async -> ShownPicture? {
        let key = "\(p.id)-\(Int(side))-\(shape)-\(p.frame.map { "\($0.x) \($0.y) \($0.side) \($0.turns)" } ?? "")" as NSString
        if let known = thumbnails.object(forKey: key) { return known }
        guard let data = await pictureData(p.id, fresh: fresh.map { [p.id: $0] } ?? [:]) else { return nil }
        let small = await Task.detached { Pictures.cut(data, to: p.frame, shape: shape, pixels: Int(side * 3)).map { ShownPicture(image: UIImage(cgImage: $0.image), light: $0.light) } }.value
        if let small { thumbnails.setObject(small, forKey: key) }
        return small
    }

    /// What some brews and recipes were made with: the coffee, the recipe and the equipment, as they are now.
    func related(to items: [any Item]) -> [any Item] {
        let brews = items.compactMap { $0 as? Brew }, known = Set(items.map(\.id))
        // A variation says nothing without its recipe.
        let varied = brews.compactMap { variation($0.variation?.id) } + items.compactMap { $0 as? Variation }
        let recipes = brews.compactMap { b in recipe(b.recipe?.id) ?? b.recipe } + varied.compactMap { recipe($0.base.id) }, all = items.compactMap { $0 as? Recipe } + recipes
        var out: [any Item] = recipes; out += varied as [any Item]
        out += varied.compactMap { coffee($0.coffee?.id) } as [any Item]
        out += (brews.flatMap { $0.setup.accessories.map(\.id) + [$0.tdsMeter?.id] } + all.flatMap { $0.setup.accessories.map(\.id) }).compactMap { accessory($0) } as [any Item]
        out += brews.compactMap { vessel($0.cupWeight?.vessel?.id) } as [any Item]
        out += (brews.map { $0.coffee?.id } + items.map { ($0 as? Recipe)?.coffee?.id }).compactMap { coffee($0) } as [any Item]
        out += (brews.map { $0.grinder?.id } + all.map { $0.setup.grinder?.id }).compactMap { grinder($0) } as [any Item]
        out += (brews.map { $0.brewer?.id } + all.map { $0.setup.brewer?.id }).compactMap { brewer($0) } as [any Item]
        out += (brews.map { $0.water?.id } + all.map { $0.setup.water?.id }).compactMap { water($0) } as [any Item]
        var seen = known
        return out.filter { seen.insert($0.id).inserted }
    }

    /// The brew it is most useful to compare with: the last one of the same coffee and recipe, or else of one of them.
    func before(_ b: Brew) -> Brew? {
        let all = parcel.brews.filter { $0.id != b.id && $0.started < b.started && $0.method == b.method && $0.simulated == b.simulated }.sorted { $0.started > $1.started }
        func sameCoffee(_ o: Brew) -> Bool { b.coffee?.id != nil && o.coffee?.id == b.coffee?.id }
        func sameRecipe(_ o: Brew) -> Bool { b.recipe != nil && (o.recipe?.id == b.recipe?.id || o.recipe?.id == b.recipe?.parent?.id) }
        return all.first { sameCoffee($0) && sameRecipe($0) } ?? all.first(where: sameCoffee) ?? all.first(where: sameRecipe)
    }
    /// Up to six earlier brews with the same coffee, or with any version of the same recipe.
    func earlier(than items: [any Item]) -> [Brew] {
        let brews = items.compactMap { $0 as? Brew }, known = Set(items.map(\.id))
        let coffees = Set(brews.compactMap { $0.coffee?.id } + items.compactMap { ($0 as? Coffee)?.id })
        let all = brews.compactMap(\.recipe) + items.compactMap { $0 as? Recipe }, family = Set(all.map(\.id) + all.compactMap { $0.parent?.id })
        let last = brews.map(\.started).max() ?? .distantFuture
        return Array(parcel.brews.filter { b in !known.contains(b.id) && !b.simulated && b.started < last && (b.coffee?.id.map(coffees.contains) ?? false || b.recipe.map { family.contains($0.id) || $0.parent?.id.map(family.contains) ?? false } ?? false) }.prefix(6))
    }

    /// Some items with everything that goes along: recordings and pictures.
    func parcel(of items: [any Item], pictures: Bool = true) async -> Parcel {
        var p = Parcel()
        for i in items { p.add(i) }
        for b in p.brews { if let r = await recording(b.id) { p.recordings[b.id] = r } }
        if pictures { for id in p.pictureIDs { if let d = await pictureData(id) { p.pictures[id] = d } } }
        return p
    }

    /// Everything as one file, for the copy that is made by itself.
    func write(_ parcel: Parcel, to url: URL) async throws {
        guard let store else { throw CocoaError(.fileReadUnknown) }
        let links = links
        let work = Task.detached { try await Backup.write(parcel, links: links, to: url, recording: { try await store.recordingData($0) }, picture: { try await store.picture($0) }) }
        try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    var everything: [any Item] { ItemKind.allCases.flatMap { parcel[$0] } }
}

/// Small choices that belong to the phone, not to a brew.
@Observable final class Preferences {
    enum Look: String, CaseIterable { case system, light, dark
        var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } } }

    var look: Look { didSet { keep(look.rawValue, "look") } }
    var sounds: Bool { didSet { keep(sounds, "sounds") } }
    var taps: Bool { didSet { keep(taps, "taps") } }
    var voice: Bool { didSet { keep(voice, "voice") } }
    /// The graph while brewing: off at first with a recipe, whose picture says it all, and on without one.
    var showsGraph: Bool { didSet { keep(showsGraph, "showsGraph") } }
    var showsGraphFreely: Bool { didSet { keep(showsGraphFreely, "showsGraphFreely") } }
    /// Whether a brew starts and ends by itself. The steps in between always go on. Both are off until someone wants it, for each of the two ways to brew.
    var autoPour: Automatic { didSet { keep(try? JSONEncoder().encode(autoPour), "autoPour") } }
    /// The server or cup a pour-over was weighed in last.
    var lastVessel: UUID? { didSet { keep(lastVessel?.uuidString, "lastVessel") } }
    var autoShot: Automatic { didSet { keep(try? JSONEncoder().encode(autoShot), "autoShot") } }
    /// Before these switches the app did it all by itself. Whoever was used to that is asked once.
    var hasChosenAutomatic: Bool { didSet { keep(hasChosenAutomatic, "hasChosenAutomatic") } }
    func automatic(for m: BrewMethod) -> Automatic { m.weighsBeverage ? autoShot : autoPour }
    var scaleTimer: Bool { didSet { keep(scaleTimer, "scaleTimer") } }
    /// The kinds of brew to choose from, in the person's own order.
    var kinds: [BrewKind] { didSet { keep(try? JSONEncoder().encode(kinds), "kinds") } }
    /// A running brew on the lock screen and in the Dynamic Island.
    var showsOnLockScreen: Bool { didSet { keep(showsOnLockScreen, "showsOnLockScreen") } }
    var activeScale: UUID? { didSet { keep(activeScale?.uuidString, "activeScale") } }

    init() {
        let d = UserDefaults.standard
        look = Look(rawValue: d.string(forKey: "look") ?? "") ?? .system
        sounds = d.object(forKey: "sounds") as? Bool ?? true; taps = d.object(forKey: "taps") as? Bool ?? true
        voice = d.bool(forKey: "voice"); showsGraph = d.bool(forKey: "showsGraph"); showsGraphFreely = d.object(forKey: "showsGraphFreely") as? Bool ?? true; scaleTimer = d.bool(forKey: "scaleTimer")
        kinds = d.data(forKey: "kinds").flatMap { try? JSONDecoder().decode([BrewKind].self, from: $0) }.flatMap { $0.isEmpty ? nil : $0 } ?? BrewKind.usual
        func automatic(_ key: String) -> Automatic { d.data(forKey: key).flatMap { try? JSONDecoder().decode(Automatic.self, from: $0) } ?? .none }
        lastVessel = d.string(forKey: "lastVessel").flatMap(UUID.init); autoPour = automatic("autoPour"); autoShot = automatic("autoShot"); hasChosenAutomatic = d.bool(forKey: "hasChosenAutomatic")
        showsOnLockScreen = d.object(forKey: "showsOnLockScreen") as? Bool ?? true
        activeScale = d.string(forKey: "activeScale").flatMap(UUID.init(uuidString:))
    }
    private func keep(_ value: Any?, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}
