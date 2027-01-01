import Brewing
import Exchange
import Glance
import Model
import Storage
import SwiftUI
import UniformTypeIdentifiers

@main
struct CoffeeApp: App {
    @State private var library = Library()
    @State private var radio = Radio()
    @State private var preferences = Preferences()
    @State private var navigator = Navigator()
    @State private var assistant = AssistantSettings()
    @State private var copies = Copies()
    @Environment(\.scenePhase) private var phase

    init() { Rehearsals.prepare(); Titles.dress() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .littleCommonsIntro()
                .environment(library).environment(radio).environment(preferences).environment(navigator).environment(assistant).environment(copies)
                .preferredColorScheme(preferences.look.scheme)
                .task { await LockScreen.clear(); await library.open(at: Rehearsals.libraryURL); radio.use(library.parcel.devices); await Rehearsals.run(library: library, navigator: navigator, preferences: preferences); if UIApplication.shared.applicationState != .background { copies.makeIfDue(library) } }
                .onChange(of: library.parcel.devices) { radio.use(library.parcel.devices) }
                .onChange(of: phase) { _, now in if now != .inactive { radio.sceneChanged(inFront: now == .active) }; if now == .background, !navigator.isUnderway { copies.makeIfDue(library) } }
        }
    }
}

/// Where the person is, and what covers the screen.
@Observable final class Navigator {
    enum Tab: String { case today, coffees, recipes, brews, settings }
    var tab = Tab.today
    var paths: [Tab: NavigationPath] = [:]
    var brewing: Brewing?
    /// True from the start of a brew until its last page is closed. Before the start nothing is lost by going elsewhere.
    var isUnderway = false
    var importing: Incoming?
    var sharing: Outgoing?
    /// A shared recipe to look at, by its link.
    var opening: Opening?
    var asking: Question?
    /// The brew somebody wants to write down the taste of, straight from the lock screen or a widget.
    var tasting: UUID?
    /// A tap that came before the coffees were read.
    var pending: GlanceLink?
    struct Question: Identifiable { let id = UUID(); let task: AssistantGuide.Task; var items: [any Item] = [] }
    #if DEBUG
    var rehearsed: Rehearsed?
    struct Rehearsed: Identifiable { let id: String }
    #endif

    /// `isAll` is a complete copy of everything, for the person.
    struct Outgoing: Identifiable { let id = UUID(); let items: [any Item]; var isAll = false }
    struct Opening: Identifiable { let id = UUID(); let link: String; var shared: SharedRecipe? }

    /// Shows a shared recipe. A brew that is running comes first, and the recipe waits for its end.
    func open(link: String, _ shared: SharedRecipe? = nil) {
        guard !isUnderway else { waiting = link; return }
        let isCovered = brewing != nil || importing != nil || sharing != nil || asking != nil || opening != nil
        brewing = nil; importing = nil; sharing = nil; asking = nil; opening = nil
        Task { if isCovered { try? await Task.sleep(for: .seconds(0.6)) }; opening = Opening(link: link, shared: shared) }
    }
    var waiting: String?

    struct Brewing: Identifiable { let id = UUID(); var plan: BrewPlan; var choosesRecipe = false }
    struct Incoming: Identifiable { let id = UUID(); var data: Data? }

    func path(_ t: Tab) -> Binding<NavigationPath> { Binding(get: { self.paths[t] ?? NavigationPath() }, set: { self.paths[t] = $0 }) }
    /// Shows a page in the tab that is open.
    func open(_ place: some Hashable) { var p = paths[tab] ?? NavigationPath(); p.append(place); paths[tab] = p }
    func brew(_ plan: BrewPlan, choosing: Bool = false) { brewing = Brewing(plan: plan, choosesRecipe: choosing) }
    /// Shows something that was just made, in its own tab.
    func show(_ place: some Hashable, in t: Tab) { tab = t; var p = NavigationPath(); p.append(place); paths[t] = p }

    func open(file url: URL, _ library: Library) {
        let isOutside = url.startAccessingSecurityScopedResource()
        defer { if isOutside { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= Importer.sizeLimit, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { withAnimation { library.notice = .init(text: size > Importer.sizeLimit ? tr("that file is too big") : tr("that file couldn't be read"), undo: []) }; return }
        importing = Incoming(data: data)
    }
}

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        TabView(selection: $navigator.tab) {
            Tab(tr("today"), systemImage: "drop.fill", value: Navigator.Tab.today) { stack(.today) { TodayScreen() } }
            Tab(tr("coffees"), systemImage: "square.grid.2x2.fill", value: Navigator.Tab.coffees) { stack(.coffees) { CoffeesScreen() } }
            Tab(tr("recipes"), systemImage: "stairs", value: Navigator.Tab.recipes) { stack(.recipes) { RecipesScreen() } }
            Tab(tr("brews"), systemImage: "chart.xyaxis.line", value: Navigator.Tab.brews) { stack(.brews) { BrewsScreen() } }
            Tab(tr("settings"), systemImage: "gearshape.fill", value: Navigator.Tab.settings) { stack(.settings) { SettingsScreen() } }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.water)
        .overlay(alignment: .bottom) { NoticeBar().padding(.bottom, 58) }
        .fullScreenCover(item: $navigator.brewing) { b in BrewFlow(plan: b.plan, choosesRecipe: b.choosesRecipe) }
        .sheet(item: $navigator.sharing) { ShareSheet(items: $0.items, isAll: $0.isAll) }
        .sheet(item: $navigator.opening) { OpenLink(id: $0.link, shared: $0.shared) }
        .sheet(item: $navigator.asking) { AskScreen(task: $0.task, items: $0.items) }
        #if DEBUG
        .sheet(item: $navigator.rehearsed) { Rehearsals.sheet($0.id, library) }
        #endif
        .sheet(item: $navigator.importing) { ImportScreen(data: $0.data) }
        .onOpenURL { url in
            if let id = Links.id(url) { return navigator.open(link: id) }
            guard let link = GlanceLink(url) else { return navigator.open(file: url, library) }
            if library.isLoaded { navigator.follow(link, in: library) } else { navigator.pending = link }
        }
        .onChange(of: navigator.isUnderway) { if !navigator.isUnderway, let l = navigator.waiting { navigator.waiting = nil; Task { try? await Task.sleep(for: .seconds(0.8)); navigator.open(link: l) } } }
        .onChange(of: library.isLoaded) { if let l = navigator.pending { navigator.pending = nil; navigator.follow(l, in: library) } }
    }

    private func stack(_ tab: Navigator.Tab, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack(path: navigator.path(tab)) {
            root()
                .navigationDestination(for: CoffeesScreen.Place.self) { p in switch p { case .coffee(let id): CoffeePage(id: id); case .collection(let id): CollectionPage(id: id) } }
                .navigationDestination(for: BagPlace.self) { BagPage(place: $0) }
                .navigationDestination(for: RecipesScreen.Place.self) { p in switch p { case .recipe(let id): RecipePage(id: id); case .variation(let id): VariationPage(id: id) } }
                .navigationDestination(for: BrewsScreen.Place.self) { p in switch p { case .brew(let id): BrewPage(id: id); case .compare(let ids): CompareScreen(ids: ids) } }
                .navigationDestination(for: SettingsScreen.Place.self) { SettingsScreen.page($0) }
        }
        .tint(.ink)
    }
}

// MARK: - Today

/// The next brew, big, and what is around it.
struct TodayScreen: View {
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(Radio.self) private var radio
    @State private var left: Journal.Draft?
    @ScaledMetric private var landscape = 150.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let t = library.trouble { Label(t, systemImage: "exclamationmark.triangle").foregroundStyle(.alert) }
                if let left { interrupted(left) }
                if let p = library.usualPlan { start(p) } else if library.isLoaded { EmptyState(title: tr("what will you brew?"), text: tr("add a coffee or a recipe, or just measure a brew without one.")) }
                HStack(spacing: 10) {
                    if let p = library.usualPlan { Button(tr("another recipe")) { navigator.brew(p, choosing: true) } }
                    Button(tr("no recipe")) { navigator.brew(BrewPlan(recipe: nil, in: library)) }
                }
                .buttonStyle(ChipButton())
                coffees
                devices
                let brews = library.parcel.brews.filter { !$0.isArchived }.prefix(4)
                if !brews.isEmpty { Block(tr("lately")) { VStack(spacing: 0) { ForEach(brews) { b in NavigationLink(value: BrewsScreen.Place.brew(b.id)) { BrewRow(brew: b) }.buttonStyle(.plain).itemMenu(b) } } } }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("today"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { CornerMark() }.sharedBackgroundVisibility(.hidden) }
        .task(id: library.isLoaded) { if library.isLoaded, navigator.brewing == nil { left = await Task.detached { Library.journal.recover() }.value } }
    }

    /// The next brew with everything as it was last time.
    private func start(_ p: BrewPlan) -> some View {
        let r = p.used ?? .starter()
        return Button { navigator.brew(p) } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.name).font(.system(.largeTitle, design: .serif, weight: .medium)).multilineTextAlignment(.leading)
                    Text(Say.kept([p.dose.map(Say.grams), p.output.map(Say.grams), p.temperature.map { "\(Say.number($0)) °C" }, p.setup.grind.map { tr("grind \($0.shownSetting)") }].compactMap { $0 }.joined(separator: " · ")))
                    if let c = library.coffee(p.coffee)?.name { Text(c).foregroundStyle(.quiet) }
                }
                .multilineTextAlignment(.leading).padding(20)
                RecipeShape(recipe: r).fill(.water).frame(height: landscape)
                    .overlay(alignment: .bottomTrailing) { Text(tr("brew", "verb")).font(.system(.largeTitle, design: .serif, weight: .medium)).foregroundStyle(.onWater).padding(.horizontal, 20).padding(.bottom, 14) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).background(.field).clipShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
    }

    private func interrupted(_ d: Journal.Draft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("a brew was interrupted")).font(.serif(.title2))
            Text(tr("\(d.brew.title), \(Say.day(d.brew.started)). everything up to \(Say.clock(d.brew.duration)) was kept."))
            FlowRow {
                Button(tr("save it")) { let b = d.finished; left = nil; Task { await library.keep(b, d.recording); navigator.open(BrewsScreen.Place.brew(b.id)) } }.buttonStyle(ChipButton(isOn: true))
                Button(tr("throw it away")) { withAnimation { left = nil }; Library.journal.discard() }.buttonStyle(ChipButton())
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.soft, in: .rect(cornerRadius: 22))
    }

    @ViewBuilder private var coffees: some View {
        let open = library.parcel.coffees.filter { !$0.isArchived && ($0.bags.isEmpty || !$0.openBags.isEmpty) }.prefix(12)
        if !open.isEmpty {
            Block(tr("your coffees")) {
                ScrollView(.horizontal) { HStack(alignment: .top, spacing: 14) { ForEach(open) { c in NavigationLink(value: CoffeesScreen.Place.coffee(c.id)) { CoffeeTile(coffee: c).frame(width: 150) }.buttonStyle(.plain).itemMenu(c) } } }.scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
    }

    private var devices: some View {
        Block(tr("devices")) {
            VStack(alignment: .leading, spacing: 12) {
                if let t = radio.trouble { Text(t).foregroundStyle(.alert) }
                ForEach(radio.connections) { DeviceLine(name: tr("scale"), connection: $0) }
                NavigationLink(radio.connections.isEmpty ? tr("add a scale or sensor") : tr("manage them"), value: SettingsScreen.Place.devices).buttonStyle(ChipButton())
            }
        }
    }
}

/// Who made it, small in the corner of the first screen. It opens the website.
private struct CornerMark: View {
    @ScaledMetric(relativeTo: .footnote) private var bird = 13.0
    var body: some View {
        Link(destination: Brand.site) {
            HStack(spacing: 7) {
                LittleCommonsBird().stroke(style: StrokeStyle(lineWidth: bird * LittleCommonsBird.line, lineCap: .round, lineJoin: .round)).frame(width: bird * LittleCommonsBird.aspect, height: bird).environment(\.layoutDirection, .leftToRight)
                Text(tr("by little commons")).font(.footnote).fixedSize()
            }
            .foregroundStyle(.quiet).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        // It always shows, so at the largest text sizes it must not push the title away.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("by little commons")).accessibilityHint(tr("opens the browser")).accessibilityAddTraits(.isLink)
    }
}

extension Journal.Draft {
    /// The interrupted brew as far as it got, and marked as recovered.
    var finished: Brew {
        var b = brew
        b.events.append(BrewEvent(.recovered, at: b.duration))
        b.finalWeight = b.finalWeight ?? Analysis.curve(recording, excluded: b.excluded, shot: b.method.weighsBeverage).last { $0.grams != nil }?.grams
        b.marks = b.marks(in: recording)
        return b
    }
}

/// Buttons for bringing something in, the same in every list.
struct ImportButtons: View {
    @Environment(Navigator.self) private var navigator
    var body: some View {
        Button(tr("import"), systemImage: "square.and.arrow.down") { navigator.importing = .init(data: nil) }
    }
}

/// Copies what an assistant needs to know, or asks one here when that is set up.
struct AssistantButton: View {
    let task: AssistantGuide.Task
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(AssistantSettings.self) private var settings
    private var words: String { task == .coffee ? tr("read a bag with an assistant") : tr("ask an assistant for one") }
    var body: some View {
        if settings.isReady { Button(words, systemImage: "sparkles") { navigator.asking = .init(task: task) } }
        else {
            Button(words, systemImage: "sparkles") {
                UIPasteboard.general.string = AssistantGuide.text(for: task, with: library.parcel)
                withAnimation { library.notice = .init(text: task == .coffee ? tr("instructions copied. paste them to your assistant with a picture of the bag, copy its answer and import it here") : tr("instructions copied. paste them to your assistant, copy its answer and import it here"), undo: []) }
            }
        }
    }
}
