import Exchange
import Brewing
import Model
import SwiftUI

/// Opens the app in a chosen state for pictures and checks, by launch arguments. It only runs in debug builds
/// and keeps its own storage, so nobody's coffees are touched.
///   -library name        separate storage; add -fresh to empty it first
///   -demo                adds made-up coffees and simulated brews
///   -import path         opens a file
///   -brew n              starts a simulated brew with recipe n; -at 42 skips to that second, -freeze stops there, -speed 4
///                        n past the last recipe brews without one, -method espresso says how; -touch 18 knocks the scale at that second
///                        -variation takes the first variation, -ratio 16 brews without a recipe towards that ratio
///                        -auto switches on everything the app can do by itself, -ask-auto shows the question about it
///                        -graph, -no-graph; -silent-at 70 loses the scale and the sensor then, -asleep-at 70 does what happens when the system puts the app to sleep
///                        -follow puts the latest brew of that sort behind the graph
///   -sheet name          an editor: coffee, new-coffee, bag, divide, recipe, step, brew, pours, collection, add, classics,
///                        machine, accessory, vessel, new-variation, cup, times, delete, ask; -n which one
///   -liked               with -fresh -demo: the pretend brews count as real ones, and the first coffee is a decaf blend
///   -classic n           adds classic recipe n of the ways to pour and uses it for -brew, -open recipe and -sheet recipe; -ice stays while the ice goes in
///   -brewer name         adds that brewer from the list and uses it in the classic recipe
///   -endings             adds a shot whose stages end in several ways and uses it for -brew; -open ending, -sheet ending -n which stage
///                        -weak, with -fresh: a pressure that never comes, and a cup that takes too long
///                        -flow, with -fresh: a shot that listens to the flow; -bed, with -fresh: a pour-over with waits that end by pouring
///   -soft                adds a made-up shot at 2 bar with much flow; -leftover, with -fresh: and what an older "replay" left of it
///   -replay, -keep       with -open brew: plays it on its graph (-at 12 stops there), opens "keep as a recipe"
///   -on-scale 614.2      what a pretend scale says on the pages that weigh something
///   -look dark           light or dark for this start only
///   -pretend-provider    questions to an assistant never leave the phone; the answer is made up and wants the workspace wrkspc_test
///   -link id             opens a shared recipe from the server on this Mac; -server http://… names another, -no-links turns the switch off
///   -tab name            coffees, recipes, brews, settings; -filter, -search "two words" with brews
nonisolated enum Rehearsals {
    private static let arguments = ProcessInfo.processInfo.arguments
    static func value(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil } }
    static func has(_ name: String) -> Bool { arguments.contains(name) }

    /// Never true outside debug builds.
    static func isPast(_ name: String, _ clock: Double) -> Bool {
        #if DEBUG
        if let at = value(name).flatMap(Double.init) { return clock >= at }
        #endif
        return false
    }

    static var libraryURL: URL {
        #if DEBUG
        if let name = value("-library") {
            let folder = Library.folder.appending(path: "rehearsal-\(name)")
            return folder.appending(path: "library.sqlite")
        }
        #endif
        return Library.folder.appending(path: "library.sqlite")
    }

    #if DEBUG
    /// What a provider would say to a key that works in several workspaces, with the words of its documentation.
    static func answer(to r: URLRequest) -> (Data, Int)? {
        guard has("-pretend-provider") else { return nil }
        func error(_ status: Int, _ type: String, _ words: String) -> (Data, Int) { (Data(#"{"type":"error","error":{"type":"\#(type)","message":"\#(words)"}}"#.utf8), status) }
        return switch r.value(forHTTPHeaderField: "anthropic-workspace-id") {
        case nil: error(400, "invalid_request_error", "This API key is not scoped to a workspace, so this request must include the anthropic-workspace-id header with the ID of the workspace to use.")
        case "wrkspc_test": (Data(#"{"content":[{"type":"text","text":"grind a little finer."}],"stop_reason":"end_turn","usage":{"input_tokens":10,"output_tokens":5}}"#.utf8), 200)
        case let w? where w.hasPrefix("wrkspc_"): error(404, "not_found_error", "Workspace `0f8fad5b-d9cb-469f-a165-70867728950e` not found.")
        default: error(400, "invalid_request_error", "anthropic-workspace-id header must be a valid workspace ID.")
        }
    }

    @MainActor private static func classic(_ library: Library) -> Recipe? { value("-classic").flatMap(Int.init).flatMap { Classic.ways.indices.contains($0) ? library.recipe(Classic.ways[$0].id) : nil } }
    /// The editors, straight away.
    @MainActor @ViewBuilder static func sheet(_ name: String, _ library: Library) -> some View {
        let p = library.parcel, n = value("-n").flatMap(Int.init) ?? 0
        switch name {
        case "coffee": if let c = p.coffees.first { CoffeeEditor(coffee: c, isNew: false) }
        case "new-coffee": CoffeeEditor(coffee: Coffee(name: ""), isNew: true)
        case "bag": if let b = p.coffees.first(where: { !$0.bags.isEmpty })?.bags.first { BagEditor(bag: b, isNew: false) { _ in } }
        case "divide": if let b = p.coffees.flatMap(\.bags).first(where: { ($0.loose ?? 0) > 60 }) { DivideSheet(bag: b) { _ in } }
        case "new-recipe": RecipeEditor(recipe: .starter(BrewMethod.allCases[min(n, BrewMethod.allCases.count - 1)]), isNew: true)
        case "recipe" where classic(library) != nil: RecipeEditor(recipe: classic(library)!, isNew: false)
        case "later-water": LaterWaterSheet(wanted: 60) { _ in }
        case "brewer": if let b = p.brewers.first(where: { !$0.isMachine }) { ThingEditor(item: b) }
        case "recipe": if p.recipes.indices.contains(n) { RecipeEditor(recipe: p.recipes[n], isNew: false) }
        case "ending": if let r = p.recipes.first(where: { $0.name == "slow fill, long fall" }), r.steps.indices.contains(n) { StepEditor(step: r.steps[n], method: r.method, isLast: n == r.steps.count - 1) { _ in } }
        case "step": if p.recipes.indices.contains(n), let s = p.recipes[n].steps.first { StepEditor(step: s, method: p.recipes[n].method) { _ in } }
        case "made-for": if let r = p.recipes.first(where: \.isParticular) { RecipeEditor(recipe: r, isNew: false) }
        case "fit": if let r = p.recipes.first(where: \.isParticular) { FitScreen(base: r, whole: r, machine: p.brewers.first { $0.isMachine && !$0.isSame(as: r.madeOn) }?.id) { _ in } }
        case "basket": if let a = p.accessories.first(where: { $0.use == .basket }) { ThingEditor(item: a) }
        case "brew": if let b = p.brews.first { BrewEditor(brew: b) }
        case "pours": if let b = p.brews.first(where: { !$0.method.weighsBeverage }) { PourCorrection(brew: b) }
        // The beginning and end of a brew, -n which one, and the question before a brew that used coffee is deleted.
        case "times": if p.brews.indices.contains(n) { TimesCorrection(brew: p.brews[n]) { _ in } }
        case "delete": if let b = p.brews.first { Theme.paper.askToDelete([b], canArchive: true, isAsking: .constant(true)) }
        case "add": AddEquipment()
        // Pictures to frame: tall, wide, a panorama, tiny, a tall panorama, and two cut-outs. "-n 9" is several at once.
        case "frame":
            let all = [CGSize(width: 900, height: 1400), .init(width: 4000, height: 3000), .init(width: 4096, height: 500), .init(width: 60, height: 90), .init(width: 500, height: 4096)].map { Framing.One(id: UUID(), data: Demo.photo($0)) } + [0.08, 0.96].map { Framing.One(id: UUID(), data: Demo.cutOut($0)) }
            FramingScreen(framing: Framing(pictures: n < all.count ? [all[n]] : all, isNew: true), showsPage: has("-page")) { _, f, plain in print("framed", f, plain) }
        case "drawings": DrawingSheet(part: n)
        case "classics": ClassicsScreen()
        case "machine": if let b = p.brewers.first(where: \.isMachine) { ThingEditor(item: b) }
        case "accessory": if p.accessories.indices.contains(n) { ThingEditor(item: p.accessories[n]) }
        case "vessel": if let v = p.vessels.first { ThingEditor(item: v) }
        case "new-variation": if let r = p.recipes.first { VariationEditor(variation: library.newVariation(of: r, for: p.coffees.first), base: r, isNew: true) }
        case "cup": if let b = p.brews.first(where: { !$0.method.weighsBeverage }) { CupSheet(brew: b, save: { _ in }, type: { _ in }) }
        case "make-link": if p.recipes.indices.contains(n) { NavigationStack { MakeLink(.recipe(p.recipes[n]), link: library.link(for: .recipe(p.recipes[n]))) } }
        case "make-brew-link": if p.brews.indices.contains(n) { NavigationStack { MakeLink(.brew(p.brews[n]), link: library.link(for: .brew(p.brews[n]))) } }
        case "ask": AskScreen(task: .revision, items: Array(p.brews.prefix(1)) + Array(p.recipes.prefix(1)))
        case "collection": if let c = p.collections.first { CollectionEditor(collection: c) }
        default: EmptyView()
        }
    }
    #endif

    static func prepare() {
        #if DEBUG
        if value("-library") != nil, has("-fresh") { try? FileManager.default.removeItem(at: libraryURL.deletingLastPathComponent()) }
        #endif
    }

    @MainActor static func run(library: Library, navigator: Navigator, preferences: Preferences) async {
        #if DEBUG
        if has("-demo"), library.parcel.brews.isEmpty { await Demo.fill(library) }
        if let n = value("-classic").flatMap(Int.init), Classic.ways.indices.contains(n) {
            var r = Classic.ways[n].recipe; r.created = .now
            if let b = value("-brewer").flatMap({ name in Preset.brewers.first { $0.name == name.replacing("_", with: " ") } }) { await library.save(b.item as! Brewer); r.setup.brewer = Link(id: b.id, name: b.name) }
            await library.save(r)
        }
        // The example the owner gave: a recipe made for one machine, with what goes into its basket.
        if has("-endings"), !library.parcel.recipes.contains(where: { $0.name == "slow fill, long fall" }) { await Demo.endings(library) }
        if has("-soft"), !library.parcel.recipes.contains(where: { $0.name == "soft test soup" }) { await Demo.soft(library) }
        if has("-made-for"), !library.parcel.recipes.contains(where: { $0.name == "deep and narrow" }) { await Demo.madeFor(library) }
        if has("-drawings") {
            for name in ["Hario V60 02", "Hario Switch 03", "Flair 58 Plus 2", "DF83V"] { if let i = (Preset.brewers + Preset.machines + Preset.grinders).first(where: { $0.name == name })?.item { if let b = i as? Brewer { await library.save(b) } else if let g = i as? Grinder { await library.save(g) } } }
            await library.save(Accessory(name: "kettle", use: .kettle)); await library.save(Device(name: "Timemore Dot", model: .timemoreDot))
        }
        if has("-cutouts") {
            // Dark, pale and in between, on whatever is there.
            for (i, b) in library.parcel.brewers.prefix(3).enumerated() { var b = b; let p = Picture(); b.pictures = [p]; if let d = Pictures.prepare(Demo.cutOut([0.05, 0.97, 0.5][i])) { await library.save(b, pictures: [p.id: d]) } }
            for (i, c) in library.parcel.coffees.prefix(3).enumerated() { var c = c; let p = Picture(); c.pictures = [p]; if let d = Pictures.prepare(Demo.cutOut([0.05, 0.97, 0.5][i])) { await library.save(c, pictures: [p.id: d]) } }
        }
        if has("-photo") {
            // A made-up photo on one brewer.
            for b in library.parcel.brewers.filter({ $0.name.contains("V60") }) { var b = b; let p = Picture(frame: .init(x: 0.05, y: 0.35, side: 0.9)); b.pictures = [p]; if let d = Pictures.prepare(Demo.photo(CGSize(width: 900, height: 1400))) { await library.save(b, pictures: [p.id: d]) } }
        }
        if let t = value("-tab").flatMap(Navigator.Tab.init(rawValue:)) { navigator.tab = t }
        if has("-brew") || has("-auto") { let auto: Automatic = has("-auto") ? .all : .none; preferences.autoPour = auto; preferences.autoShot = auto; preferences.hasChosenAutomatic = !has("-ask-auto") }
        if has("-brew") { preferences.showsGraph = has("-graph"); preferences.showsGraphFreely = !has("-no-graph") }
        if value("-sheet") == "delete", let b = library.parcel.brews.first, var c = library.parcel.coffees.first(where: { !$0.openBags.isEmpty }) { c.recordBrew(b.id, grams: 15, bag: c.openBags[0].id, container: nil); await library.save(c) }
        if let s = value("-sheet") { navigator.rehearsed = .init(id: s) }
        if let l = value("-link") { navigator.open(link: l) }
        if let p = value("-import"), let d = FileManager.default.contents(atPath: p) { navigator.importing = .init(data: d) }
        if let n = value("-brew").flatMap(Int.init) {
            var all = library.parcel.recipes; if let c = classic(library) { all[n < all.count ? n : 0] = c }
            var plan = BrewPlan(recipe: all.indices.contains(n) ? all[n] : nil, in: library); plan.source = has("-clock") ? .clock : .simulated
            if !all.indices.contains(n), let m = value("-method").flatMap(BrewMethod.init(rawValue:)) { plan.method = m }
            // One of the listed machines or brewers, with the first grinder.
            if let i = value("-with").flatMap({ name in (Preset.machines + Preset.brewers).first { $0.name == name.replacing("_", with: " ") } })?.item as? Brewer {
                if library.brewer(i.id) == nil { await library.save(i) }
                plan.brewer = i.id; plan.grinder = library.parcel.grinders.first?.id
            }
            if has("-endings"), let r = library.parcel.recipes.first(where: { $0.name == "slow fill, long fall" }) { let how = plan.source; plan = BrewPlan(recipe: r, in: library); plan.source = how }
            if has("-made-for"), let r = library.parcel.recipes.first(where: \.isParticular) {
                let how = plan.source, other = plan.brewer; plan = BrewPlan(recipe: r, in: library); plan.source = how
                if has("-with") { plan.brewer = other; plan.setup.brewer = library.brewer(other).map { Link(id: $0.id, name: $0.name) } }
            }
            if let r = value("-ratio").flatMap(Double.init) { plan.recipe = nil; plan.variation = nil; plan.ratio = r; plan.dose = plan.dose ?? 15 }
            if has("-variation"), let v = library.parcel.variations.first, let base = library.recipe(v.base.id) { let how = plan.source; plan = BrewPlan(recipe: base, variation: v, in: library); plan.source = how; plan.coffee = library.coffee(v.coffee?.id)?.id }
            if has("-follow") { plan.following = library.parcel.brews.first { $0.method.weighsBeverage == plan.method.weighsBeverage }?.id }
            navigator.brew(plan)
        }
        if let place = value("-open") {
            switch place {
            case "coffee": if let c = library.parcel.coffees.first { navigator.open(CoffeesScreen.Place.coffee(c.id)) }
            case "bag": if let c = library.parcel.coffees.first(where: { !$0.bags.isEmpty }) { navigator.open(BagPlace(coffee: c.id, bag: c.bags[0].id)) }
            case "kinds": navigator.open(SettingsScreen.Place.kinds)
            case "recipe" where classic(library) != nil: navigator.open(RecipesScreen.Place.recipe(classic(library)!.id))
            case "ending": if let r = library.parcel.recipes.first(where: { $0.name == "slow fill, long fall" }) { navigator.open(RecipesScreen.Place.recipe(r.id)) }
            case "made-for": if let r = library.parcel.recipes.first(where: \.isParticular) { navigator.open(RecipesScreen.Place.recipe(r.id)) }
            case "recipe": if let r = library.parcel.recipes.dropFirst(value("-n").flatMap(Int.init) ?? 0).first { navigator.open(RecipesScreen.Place.recipe(r.id)) }
            case "variation": if let v = library.parcel.variations.first { navigator.open(RecipesScreen.Place.variation(v.id)) }
            case "brew": if let b = library.parcel.brews.dropFirst(value("-n").flatMap(Int.init) ?? 0).first { navigator.open(BrewsScreen.Place.brew(b.id)) }
            case "share-brew": if let b = library.parcel.brews.dropFirst(value("-n").flatMap(Int.init) ?? 0).first { navigator.sharing = .init(items: [b]) }
            case "share-all": navigator.sharing = .init(items: library.everything, isAll: true)
            // Links: "-open share-recipe -n 1", "-open make-link -n 1", "-open links" and "-link id" for one somebody shared.
            case "share-recipe": if library.parcel.recipes.indices.contains(value("-n").flatMap(Int.init) ?? 0) { navigator.sharing = .init(items: [library.parcel.recipes[value("-n").flatMap(Int.init) ?? 0]]) }
            case "links": navigator.show(SettingsScreen.Place.links, in: .settings)
            case "compare": navigator.open(BrewsScreen.Place.compare(library.parcel.brews.filter { $0.method.weighsBeverage == has("-shots") && !$0.simulated }.prefix(2).map(\.id)))
            case "devices": navigator.open(SettingsScreen.Place.devices)
            case "device":
                let d = Device(name: "Timemore Dot", model: .timemoreDot)
                Task { await library.save(d); navigator.open(SettingsScreen.Place.device(d.id)) }
            case "meter":
                let d = Device(name: "DiFluid R2", model: .difluidR2)
                Task { await library.save(d); navigator.open(SettingsScreen.Place.device(d.id)) }
            case "equipment": navigator.open(SettingsScreen.Place.equipment)
            case "assistants": navigator.open(SettingsScreen.Place.assistants)
            case "files": navigator.open(SettingsScreen.Place.files)
            case "help": navigator.open(SettingsScreen.Place.help)
            case "privacy": navigator.open(SettingsScreen.Place.privacy)
            default: break
            }
        }
        // Tells the script that takes the picture that everything is on the screen.
        if let p = value("-ready") { try? await Task.sleep(for: .seconds(1.6)); try? Data().write(to: URL(filePath: p)) }
        #endif
    }
}
