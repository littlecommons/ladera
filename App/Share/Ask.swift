import Assistant
import Exchange
import Model
import Security
import SwiftUI

/// The key for a provider. It lives only in this phone's keychain: not in files, not in backups to other phones.
/// Each key belongs to one host, so changing the address never sends a key somewhere else.
nonisolated enum KeyBox {
    private static func query(_ host: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "assistant-key", kSecAttrAccount: host] }
    static func read(_ host: String) -> String? {
        var q = query(host); q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func empty() { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "assistant-key"] as [CFString: Any] as CFDictionary) }
    @discardableResult static func write(_ key: String?, _ host: String) -> Bool {
        SecItemDelete(query(host) as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return true }
        var q = query(host); q[kSecValueData] = Data(key.utf8); q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// The optional assistant. Off until someone turns it on and brings their own key.
@Observable final class AssistantSettings {
    enum Provider: String, CaseIterable { case claude, other
        var words: String { self == .claude ? tr("Claude") : tr("another one") }
    }
    var isOn: Bool { didSet { keep(isOn, "assistant.isOn"); if !isOn { allowed = [] } } }
    /// Who may be sent questions, by address. Someone says yes once for each, and it is forgotten with the key or when
    /// the assistant is turned off.
    private var allowed: Set<String> { didSet { keep(allowed.sorted(), "assistant.allowed") } }
    var provider: Provider { didSet { keep(provider.rawValue, "assistant.provider") } }
    var claudeModel: String { didSet { keep(claudeModel, "assistant.claudeModel") } }
    var address: String { didSet { keep(address, "assistant.address") } }
    var model: String { didSet { keep(model, "assistant.model") } }
    /// Only for Claude keys that work in several workspaces. It is kept beside the key and goes when the key goes.
    var workspace: String { didSet { KeyBox.write(workspace, Self.workspaceBox) } }
    private static let workspaceBox = "api.anthropic.com workspace"
    init() {
        let d = UserDefaults.standard
        // The keychain outlives a deleted app. If this one never had the assistant on, whatever is there is from before.
        if d.object(forKey: "assistant.isOn") == nil { KeyBox.empty() }
        workspace = KeyBox.read(Self.workspaceBox) ?? ""
        allowed = Set(d.stringArray(forKey: "assistant.allowed") ?? [])
        isOn = d.bool(forKey: "assistant.isOn"); provider = Provider(rawValue: d.string(forKey: "assistant.provider") ?? "") ?? .claude
        claudeModel = d.string(forKey: "assistant.claudeModel") ?? ClaudeService.model
        address = d.string(forKey: "assistant.address") ?? ""; model = d.string(forKey: "assistant.model") ?? ""
    }
    private func keep(_ v: Any, _ key: String) { UserDefaults.standard.set(v, forKey: key) }

    var service: any AssistantService { provider == .claude ? ClaudeService(model: claudeModel, workspace: workspace) : ChatService(address: address, model: model) }
    /// Who gets what is sent.
    var host: String? { provider == .claude ? "api.anthropic.com" : ChatService.url(address)?.host() }
    /// The same, by name, for people.
    var receiver: String? { provider == .claude ? tr("Anthropic (api.anthropic.com)") : host }
    private var place: String? { provider == .claude ? host : ChatService.url(address)?.absoluteString }
    var isAllowed: Bool { place.map(allowed.contains) == true }
    func allow() { if let place { allowed.insert(place) } }
    func deleteKey() {
        if let host { KeyBox.write(nil, host); allowed = allowed.filter { URL(string: $0)?.host() != host && $0 != host } }
        if provider == .claude { workspace = "" }
    }
    var isReady: Bool { isOn && host.map { KeyBox.read($0) != nil } == true && !(provider == .claude ? claudeModel : model).isEmpty }
}

/// Sends one question. It follows no redirects, so the key and the data only reach the host that was chosen.
private nonisolated final class Post: NSObject, URLSessionTaskDelegate, Sendable {
    // The async form of this one crashes the Swift 6.4 compiler.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    static func send(_ talk: Talk, _ service: any AssistantService, key: String) async throws -> Answer {
        #if DEBUG
        if let pretend = Rehearsals.answer(to: try service.request(talk, key: key)) { return try service.answer(pretend.0, status: pretend.1) }
        #endif
        let session = URLSession(configuration: .ephemeral, delegate: Post(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: service.request(talk, key: key))
        return try service.answer(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// One talk with the assistant. What goes along is listed before it is sent, and a file it writes is only looked at:
/// nothing is saved without the import page.
struct AskScreen: View {
    let task: AssistantGuide.Task
    /// What could go along. Everything can be left out.
    var items: [any Item] = []
    @Environment(Library.self) private var library
    @Environment(AssistantSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var question: String?
    @State private var left: Set<UUID> = []
    @State private var pictures: [Picture] = []
    @State private var added: [UUID: Data] = [:]
    @State private var talk: Talk?
    @State private var answer: Answer?
    @State private var problem: String?
    @State private var needsWorkspace = false
    @State private var asksFirst = false
    @State private var work: Task<Void, Never>?
    @State private var importing: Navigator.Incoming?

    private var start: String { switch task { case .recipe: tr("write me a recipe for "); case .revision: tr("how could this be better?"); case .variation: items.isEmpty ? tr("make a variation of ") : tr("make a variation of this for "); case .coffee: tr("fill in this coffee from the picture"); case .anything: "" } }
    private var canSend: Bool { work == nil && !(question ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let talk {
                        ForEach(talk.turns) { t in
                            if t.isMine { Text(t.id == talk.turns.first?.id ? firstWords : t.text).padding(14).block(corner: 18).frame(maxWidth: .infinity, alignment: .trailing) }
                            else { Text(Self.styled(Answer(text: t.text).prose)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        }
                    }
                    if work != nil { HStack(spacing: 12) { ProgressView(); Text(tr("this can take a minute")).foregroundStyle(.quiet); Spacer(); Button(tr("stop", "button")) { work?.cancel(); work = nil; undoTurn() }.buttonStyle(ChipButton(rest: Theme.block)) } }
                    if let answer {
                        if answer.isCut { Text(tr("the answer was too long and stops in the middle. ask for something shorter.")).foregroundStyle(.alert) }
                        if answer.hasFile { Button(tr("look at what it wrote")) { importing = .init(data: Data(answer.text.utf8)) }.buttonStyle(BigButton()) }
                        if let i = answer.tokensIn, let o = answer.tokensOut { Text(tr("your provider counted \(i.formatted()) tokens in and \(o.formatted()) out")).font(.footnote).foregroundStyle(.quiet) }
                    }
                    if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.alert) }
                    if needsWorkspace { WorkspaceField() }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(talk == nil ? tr("what do you want?") : tr("say more")).font(.subheadline).foregroundStyle(.quiet).accessibilityHidden(true)
                        TextField("", text: Binding(get: { question ?? "" }, set: { question = $0 }), axis: .vertical).font(.serif(.title3)).lineLimit(3...14).focused($isWriting).accessibilityLabel(talk == nil ? tr("what do you want?") : tr("say more"))
                    }
                    .padding(18).block().contentShape(.rect).onTapGesture { isWriting = true }
                    if talk == nil {
                        if task == .coffee || task == .anything { 
                            PicturePicker(pictures: $pictures, added: $added, framesNew: false)
                            if pictures.contains(where: { $0.frame != nil }) { Text(tr("of a picture you framed, only what is in the frame is sent.")).font(.footnote).foregroundStyle(.quiet) }
                        }
                        if !along.isEmpty || !gear.isEmpty { Block(tr("goes along")) { SwitchList { if !gear.isEmpty { Toggle(isOn: Binding(get: { !left.contains(Self.equipment) }, set: { if $0 { left.remove(Self.equipment) } else { left.insert(Self.equipment) } })) { VStack(alignment: .leading) { Text(tr("the names of your equipment")); Text(gear.count == 1 ? tr("1 thing, and what it can do") : tr("\(gear.count) things, and what they can do")).font(.footnote).foregroundStyle(.quiet) } }.frame(minHeight: 54).tint(.water) }; ForEach(along, id: \.id) { i in Toggle(isOn: Binding(get: { !left.contains(i.id) }, set: { if $0 { left.remove(i.id) } else { left.insert(i.id) } })) { VStack(alignment: .leading) { Text(i.title); Text(kind(i)).font(.footnote).foregroundStyle(.quiet) } }.frame(minHeight: 54).tint(.water) } } } }
                    }
                    Text(tr("this goes to \(settings.receiver ?? tr("your provider")) with your key. they may charge you for it and keep it for a while: their terms apply, not ours. nothing else in the app is sent.")).font(.footnote).foregroundStyle(.quiet)
                    Button(tr("send")) { send() }.buttonStyle(BigButton()).disabled(!canSend)
                }
                .column().padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .page().navigationTitle(tr("ask")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("done")) { work?.cancel(); dismiss() } } }
            .sheet(item: $importing) { ImportScreen(data: $0.data) }
            .sheet(isPresented: $asksFirst) { FirstQuestion(hasItems: !along.isEmpty, hasGear: !gear.isEmpty && !left.contains(Self.equipment), hasPictures: task == .coffee || task == .anything) { settings.allow(); send() } }
        }
        .tint(.ink)
        .onAppear { if question == nil { question = start } }
        // A swipe mustn't throw away a question or an answer that was paid for. "done" still closes it.
        .interactiveDismissDisabled(talk != nil || problem != nil || (question ?? start) != start)
    }

    @FocusState private var isWriting: Bool
    @State private var firstWords = ""
    /// Stands for the list of equipment among what can be left out.
    private static let equipment = UUID()
    private var gear: [String] { task == .coffee ? [] : AssistantGuide.equipment(library.parcel) }
    /// What was chosen, and any recipe or coffee whose name is in the question. "make my calendar pour a bit hotter for
    /// lot 12" is enough. They show up in the list before anything is sent.
    private var along: [any Item] {
        guard talk == nil, task != .coffee, let words = question, words != start else { return items }
        let known = Set(items.map(\.id)), p = library.parcel
        func isNamed(_ i: any Item) -> Bool { !known.contains(i.id) && i.archived == nil && i.title.count > 3 && words.localizedCaseInsensitiveContains(i.title) }
        return items + (p.newestRecipes.filter(isNamed) as [any Item]).prefix(4) + (p.coffees.filter(isNamed) as [any Item]).prefix(4)
    }
    private static func styled(_ s: String) -> AttributedString { (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s) }
    private func kind(_ i: any Item) -> String { i is Brew ? tr("brew, with its tasting and one reading a second") : type(of: i).kind.word() }
    private func undoTurn() { guard talk?.turns.last?.isMine == true else { return }; talk?.turns.removeLast(); if talk?.turns.isEmpty == true { talk = nil } }

    private func send() {
        guard let host = settings.host, let key = KeyBox.read(host) else { problem = tr("add your key in settings first"); return }
        // Nothing leaves before someone has said yes to this provider.
        guard settings.isAllowed else { asksFirst = true; return }
        let words = question ?? "", service = settings.service, first = talk == nil, task = task
        let chosen = along.filter { !left.contains($0.id) }, sent = pictures.compactMap { p in added[p.id].flatMap { d in p.frame == nil ? d : Pictures.cutFile(d, to: p.frame) } }
        problem = nil; answer = nil; if first { firstWords = words }
        work = Task {
            var next = talk ?? Talk(instructions: "")
            let names = left.contains(Self.equipment) ? nil : library.parcel
            if first {
                let parcel = await library.parcel(of: chosen, pictures: false)
                next.instructions = AssistantGuide.text(for: task, with: names)
                let data = await Task.detached { parcel.isEmpty ? nil : try? Exporter.json(parcel, readings: .summary) }.value
                next.turns.append(.init(isMine: true, text: words + (data.map { tr("\n\nWhat I have:\n\n```json\n\(String(decoding: $0, as: UTF8.self))\n```") } ?? ""), pictures: sent))
            } else { next.turns.append(.init(isMine: true, text: words)) }
            talk = next; question = nil
            do {
                let a = try await Post.send(next, service, key: key)
                guard !Task.isCancelled else { return }
                talk?.turns.append(.init(isMine: false, text: a.text, raw: a.raw)); answer = a; needsWorkspace = false
            } catch {
                guard !Task.isCancelled else { return }
                problem = (error as? AssistantProblem)?.words ?? tr("there's no connection to the provider")
                needsWorkspace = (error as? AssistantProblem)?.isAboutWorkspace == true
                undoTurn(); question = words
            }
            work = nil
        }
    }
}

/// Before the first question to a provider: who gets what. Only "allow" sends it.
struct FirstQuestion: View {
    let hasItems: Bool, hasGear: Bool, hasPictures: Bool
    let allow: () -> Void
    @Environment(AssistantSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    private var sent: [String] {
        [tr("what you write"), hasItems ? tr("the brews, recipes and coffees you leave switched on, with their notes and tasting") : nil, hasGear ? tr("the names of your equipment and what it can do") : nil, hasPictures ? tr("the pictures you add") : nil,
         tr("when you say more, everything said before in the same talk")].compactMap(\.self)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(tr("may ladera send this to an AI service?")).font(.serif(.title)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("it goes to")).font(.footnote).foregroundStyle(.quiet)
                    Text(settings.receiver ?? "").font(.serif(.title3))
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block().accessibilityElement(children: .combine)
                Block(tr("what is sent")) {
                    VStack(alignment: .leading, spacing: 10) { ForEach(sent, id: \.self) { t in Label(t, systemImage: "arrow.up").labelStyle(.titleAndIcon) } }
                }
                Text(tr("your key goes along, so they know whose question it is. they may charge you, and may keep what you send, under their own terms. nothing comes to us."))
                Text(tr("ladera remembers a yes for this provider. it forgets it when you delete the key or turn this off in settings.")).font(.footnote).foregroundStyle(.quiet)
            }
            .column().padding(.top, 34).padding(.bottom, 16)
        }
        .page()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button(tr("allow")) { dismiss(); allow() }.buttonStyle(BigButton())
                Button(tr("not now")) { dismiss() }.frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .column().padding(.top, 10).background(.paper)
        }
        .tint(.ink)
    }
}

/// Where a Claude key that works in several workspaces is told which one to use.
struct WorkspaceField: View {
    @Environment(AssistantSettings.self) private var settings
    @FocusState private var isWriting: Bool
    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("workspace ID")).font(.footnote).foregroundStyle(.quiet).accessibilityHidden(true)
                TextField("", text: $settings.workspace, prompt: Text("wrkspc_…").foregroundStyle(.quiet)).focused($isWriting).accessibilityLabel(tr("workspace ID"))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            .padding(.horizontal, 18).padding(.vertical, 12).block().contentShape(.rect).onTapGesture { isWriting = true }
            Text(LocalizedStringKey(tr("most keys don't need this. yours does if it works in several workspaces. it's in the ID column on [platform.claude.com/settings/workspaces](https://platform.claude.com/settings/workspaces)"))).font(.footnote).foregroundStyle(.quiet).tint(.water)
        }
    }
}

/// Turning it on, and whose it is.
struct AssistantSetup: View {
    @Environment(AssistantSettings.self) private var settings
    @State private var key: String?
    @State private var hasKey = false
    var body: some View {
        @Bindable var settings = settings
        Block(tr("ask from inside the app")) {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("optional. you need your own key from a provider, and they may charge you for each question. the app works the same without it.")).foregroundStyle(.quiet)
                SwitchBlock(tr("use it"), isOn: $settings.isOn)
                if settings.isOn {
                    VStack(alignment: .leading, spacing: 10) {
                        ChipChoice(tr("provider"), selection: $settings.provider, options: AssistantSettings.Provider.allCases.map { ($0, $0.words) })
                        FactFields(fields: settings.provider == .claude ? [.text(tr("model"), $settings.claudeModel.orNothing)] : [.long(tr("address"), $settings.address.orNothing), .text(tr("model"), $settings.model.orNothing)])
                        if hasKey { HStack { Label(tr("your key is saved on this phone"), systemImage: "key.fill"); Spacer(); Button(tr("delete")) { settings.deleteKey(); look() }.frame(minHeight: 44) }.padding(.horizontal, 18).frame(minHeight: 60).block() }
                        else if settings.host != nil {
                            HStack { SecureField(tr("paste your key"), text: Binding(get: { key ?? "" }, set: { key = $0 })).textContentType(nil); Button(tr("save")) { if let h = settings.host { KeyBox.write(key, h) }; key = nil; look() }.disabled((key ?? "").isEmpty).frame(minHeight: 44) }.padding(.horizontal, 18).frame(minHeight: 60).block()
                        }
                    }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if settings.provider == .claude { WorkspaceField() }
                    if settings.provider == .other { Text(settings.address.isEmpty || settings.host != nil ? tr("any service with the common “chat completions” form. the address looks like https://…/v1") : tr("the address has to start with https://")).font(.footnote).foregroundStyle(settings.address.isEmpty || settings.host != nil ? Theme.quiet : Theme.alert) }
                    Text(tr("the key stays in this phone's keychain. it's never in a file or a copy of your data.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
        }
        .onAppear(perform: look).onChange(of: settings.host) { look() }
    }
    private func look() { hasKey = settings.host.flatMap(KeyBox.read) != nil }
}
