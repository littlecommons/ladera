import Brewing
import Exchange
import Model
import SwiftUI

/// Everything that can leave the app, one item or all of them. What is inside is said before it goes.
struct ShareSheet: View {
    let items: [any Item]
    /// Everything there is, for the person themself.
    var isAll = false
    enum Form: String, CaseIterable { case complete, text, plain, table, picture }
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(AssistantSettings.self) private var settings
    @State private var asking: Along?
    struct Along: Identifiable { let id = UUID(); let items: [any Item]; var task: AssistantGuide.Task? }
    @State private var form = Form.complete
    @State private var readings = Exporter.Readings.all
    @State private var withPictures = true
    @State private var file: URL?
    @State private var size = ""
    @State private var copied: String?
    @State private var parcel: Parcel?

    /// The coffee, recipe and equipment go along unless someone says no. Earlier brews go when they are asked for.
    @State private var withRelated = true
    @State private var withEarlier = false
    /// The keys to the links they made. Only a complete copy can hold them.
    @State private var withLinks = true

    private var brews: [Brew] { items.compactMap { $0 as? Brew } }
    private var earlier: [Brew] { library.earlier(than: items) }
    private var chosen: [any Item] {
        let all: [any Item] = items + (withEarlier ? earlier : [])
        return all + (withRelated ? library.related(to: all) : [])
    }
    private var recipes: [Recipe] { items.compactMap { $0 as? Recipe } }
    private var forms: [Form] {
        var f: [Form] = [.complete, .text]
        if items.count == 1, !brews.isEmpty || !recipes.isEmpty { f.append(.plain) }
        if !brews.isEmpty { f.append(.table) }
        if brews.count == 1 { f.append(.picture) }
        return f
    }
    private func words(_ f: Form) -> (String, String) {
        switch f {
        case .complete: (tr("complete copy"), tr("a .zip with everything, pictures too. this app can import it again."))
        case .text: ("json", tr("one text file that this app and assistants can read. pictures can't be in it."))
        case .plain: (tr("to read"), tr("plain text for a person who doesn't have the app."))
        case .table: (tr("table"), brews.count == 1 ? tr("every reading as a .csv for a spreadsheet.") : tr("one row for each brew, as a .csv for a spreadsheet."))
        case .picture: (tr("graph"), tr("a picture of the graph."))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let shared = Shared(items) {
                        LinkBlock(shared: shared)
                        // Without a heading it would look as if this were about the link.
                        if !library.related(to: items).isEmpty || !earlier.isEmpty { Block(tr("other ways")) { along } }
                    } else if form == .complete || form == .text || asks { along }
                    if asks { assistant }
                    Block(asks ? tr("or send it as a file") : tr("send it as a file")) {
                        VStack(alignment: .leading, spacing: 10) {
                            FlowRow { ForEach(forms, id: \.self) { f in Button(words(f).0) { form = f }.buttonStyle(ChipButton(isOn: form == f, rest: Theme.block)).accessibilityAddTraits(form == f ? .isSelected : []) } }
                            Text(words(form).1).foregroundStyle(.quiet)
                            if form == .complete || form == .text {
                                VStack(alignment: .leading, spacing: 10) {
                                    if !brews.isEmpty { ChipChoice(tr("graph readings"), selection: $readings, options: [(.all, tr("all of them")), (.summary, tr("one a second")), (.none, tr("none", "readings"))]) }
                                    if form == .complete, parcel?.pictureIDs.isEmpty == false { SwitchBlock(tr("pictures"), isOn: $withPictures); if withPictures { Text(tr("pictures go along whole, also what is outside the frame you chose.")).font(.footnote).foregroundStyle(.quiet) } }
                                    if isAll, form == .complete, !library.links.isEmpty {
                                        SwitchBlock(tr("the keys to what you shared"), isOn: $withLinks)
                                        Text(withLinks ? tr("whoever has this file can change and delete them. it's a copy for you, not for others.") : tr("without them, only this device can change or delete what you shared with \(library.links.count == 1 ? tr("a link") : tr("\(library.links.count) links")).")).font(.footnote).foregroundStyle(.quiet)
                                    }
                                }
                            }
                            if let file {
                                ShareLink(item: file) { Text(tr("share")) }.buttonStyle(BigButton())
                                Text("\(file.lastPathComponent), \(size)").font(.footnote).foregroundStyle(.quiet)
                                if form == .text || form == .plain { Button(copied == "file" ? tr("copied") : tr("copy as text")) { UIPasteboard.general.string = try? String(contentsOf: file, encoding: .utf8); copied = "file" }.buttonStyle(ChipButton(rest: Theme.block)) }
                            } else { ProgressView().frame(maxWidth: .infinity) }
                        }
                    }
                    let personal = tr("notes, tasting and dates are in it. nothing about you or your phone is.")
                    Text(personal).font(.footnote).foregroundStyle(.quiet)
                }
                .column().padding(.vertical, 16)
            }
            .page().navigationTitle(items.count == 1 ? tr("share “\(items[0].title)”") : tr("share \(items.count) items")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("done")) { dismiss() } } }
        }
        .tint(.ink)
        .sheet(item: $asking) { a in AskScreen(task: a.task ?? (a.items.contains { $0 is Recipe } ? .revision : .anything), items: a.items) }
        .task(id: "\(form)\(readings)\(withPictures)\(withRelated)\(withEarlier)\(withLinks)") { await make() }
    }

    private var asks: Bool { !recipes.isEmpty || !brews.isEmpty || items.contains { $0 is Coffee } }

    @ViewBuilder private var along: some View {
        let related = library.related(to: items), before = earlier
        if !related.isEmpty || !before.isEmpty {
            SwitchList {
                if !related.isEmpty {
                    Toggle(isOn: $withRelated) { VStack(alignment: .leading, spacing: 2) { Text(tr("what it was made with")); Text(related.map(\.title).joined(separator: ", ")).font(.footnote).foregroundStyle(.quiet).lineLimit(2) } }.frame(minHeight: 58)
                }
                if !before.isEmpty {
                    Toggle(isOn: $withEarlier) { VStack(alignment: .leading, spacing: 2) { Text(tr("earlier brews to learn from")); Text(tr("\(before.count) with the same coffee or recipe")).font(.footnote).foregroundStyle(.quiet) } }.frame(minHeight: 58).tint(.water)
                }
            }
        }
    }

    private var assistant: some View {
        Block(tr("ask an assistant")) {
            VStack(alignment: .leading, spacing: 10) {
                Button(copied == "guide" ? tr("copied. paste it to your assistant") : recipes.isEmpty && brews.isEmpty ? tr("copy for an assistant") : tr("copy and ask for a better recipe")) { Task { await copyForAssistant() } }.buttonStyle(BigButton(isQuiet: Shared(items) != nil))
                Text(tr("copies this with instructions for any assistant, the graph as one reading a second. then copy its answer and import it here.")).font(.footnote).foregroundStyle(.quiet)
                FlowRow {
                    if recipes.count == 1, brews.isEmpty { Button(copied == "variation" ? tr("copied") : tr("copy and ask for a variation")) { Task { await copyForAssistant(.variation) } } }
                    if settings.isReady { Button(tr("ask here")) { asking = .init(items: chosen) }; if recipes.count == 1, brews.isEmpty { Button(tr("ask here for a variation")) { asking = .init(items: chosen, task: .variation) } } }
                }
                .buttonStyle(ChipButton(rest: Theme.block))
            }
        }
    }

    private func copyForAssistant(_ task: AssistantGuide.Task? = nil) async {
        let full = await library.parcel(of: chosen, pictures: false)
        let mine = library.parcel
        UIPasteboard.general.string = await Task.detached { AssistantGuide.text(for: task ?? (full.recipes.isEmpty ? .anything : .revision), about: try? Exporter.json(full, readings: .summary), with: mine) }.value
        copied = "guide"
    }

    private func make() async {
        file = nil; copied = nil
        parcel = await library.parcel(of: form == .complete || form == .text ? chosen : items)
        guard var p = parcel else { return }
        if !withPictures { p.pictures = [:] }
        let form = form, readings = readings, full = p, brews = brews, recipe = recipes.first, links = isAll && withLinks ? library.links : []
        let slug = (items.count == 1 ? items[0].title : "\(Brand.name) \(Day.today)").lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-")
        var image: Data?
        if form == .picture, let b = brews.first { image = picture(of: b, full.recordings[b.id] ?? Recording()) }
        let drawn = image
        let made: (URL, Int)? = await Task.detached {
            let data: Data?, ending: String
            switch form {
            case .complete: data = try? Exporter.zip(full, readings: readings, links: links); ending = "zip"
            case .text: data = try? Exporter.json(full, readings: readings); ending = "json"
            case .plain: data = Data((brews.first.map { Exporter.markdown($0, full.recordings[$0.id]) } ?? recipe.map(Exporter.markdown) ?? "").utf8); ending = "md"
            case .table: data = Data((brews.count == 1 ? Exporter.csv(brews[0], full.recordings[brews[0].id] ?? Recording()) : Exporter.csv(brews)).utf8); ending = "csv"
            case .picture: data = drawn; ending = "png"
            }
            guard let data else { return nil }
            let folder = URL.temporaryDirectory.appending(path: "share")
            try? FileManager.default.removeItem(at: folder); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(slug.isEmpty ? tr("coffee") : slug).\(ending)")
            return (try? data.write(to: url)).map { (url, data.count) }
        }.value
        guard !Task.isCancelled, let made else { return }
        size = Int64(made.1).formatted(.byteCount(style: .file)).lowercased(); file = made.0
    }

    private func picture(of b: Brew, _ r: Recording) -> Data? {
        let view = VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) { if b.simulated { SimulatedTag() }; Text(b.title).font(.serif(.title)); Text([b.recipe?.name, BrewWords.numbers(b)].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.quiet) }
            BrewGraph(trace: Trace(brew: b, recording: r), height: 220, hasSwitches: false)
        }
        .padding(28).frame(width: 640).foregroundStyle(.ink).background(.paper).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view); renderer.scale = 3
        return renderer.uiImage?.pngData()
    }
}
