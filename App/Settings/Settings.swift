import Exchange
import Model
import SwiftUI

struct SettingsScreen: View {
    enum Place: Hashable { case devices, device(UUID), equipment, kinds, assistants, files, links, help, privacy }
    @Environment(Copies.self) private var copies
    @Environment(Library.self) private var library
    @Environment(Preferences.self) private var preferences
    @Environment(Navigator.self) private var navigator

    @ViewBuilder static func page(_ p: Place) -> some View {
        switch p { case .devices: DevicesScreen(); case .device(let id): DevicePage(id: id); case .equipment: EquipmentScreen(); case .kinds: KindsScreen(); case .assistants: AssistantsScreen(); case .files: FilesScreen(); case .links: SharedLinksScreen(); case .help: HelpScreen(); case .privacy: PrivacyScreen() }
    }

    var body: some View {
        @Bindable var preferences = preferences
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                VStack(spacing: 0) {
                    link(tr("scales and sensors"), "\(library.parcel.devices.filter { !$0.isArchived }.count)", .devices)
                    link(tr("equipment"), "\([ItemKind.grinder, .brewer, .accessory, .vessel, .water].reduce(0) { $0 + library.parcel[$1].count { !$0.isArchived } })", .equipment)
                    link(tr("kinds of brew"), "\(preferences.kinds.count)", .kinds)
                }
                Block(tr("while brewing")) {
                    VStack(spacing: 0) {
                        toggle(tr("sounds"), $preferences.sounds); toggle(tr("vibration"), $preferences.taps); toggle(tr("say the next step out loud"), $preferences.voice); toggle(tr("show the brew on the lock screen"), $preferences.showsOnLockScreen); toggle(tr("graph with a recipe"), $preferences.showsGraph); toggle(tr("graph without a recipe"), $preferences.showsGraphFreely); toggle(tr("start the scale's own timer too"), $preferences.scaleTimer)
                    }
                }
                Block(tr("share and import")) {
                    VStack(spacing: 0) { link(tr("your data"), copies.trouble != nil ? tr("no fresh copy") : "", .files); if Links.isOn { link(tr("what you shared"), library.links.isEmpty ? "" : "\(library.links.count)", .links) }; link(tr("use it with an assistant"), "", .assistants) }
                }
                Block(tr("look")) { Picker(tr("look"), selection: $preferences.look) { ForEach(Preferences.Look.allCases, id: \.self) { Text($0 == .system ? tr("like the phone") : tr(choice: $0.rawValue)).tag($0) } }.pickerStyle(.segmented) }
                VStack(spacing: 0) { link(tr("help"), "", .help); link(tr("privacy"), "", .privacy) }
                LittleCommonsSection()
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("settings"))
    }
    private func toggle(_ name: String, _ on: Binding<Bool>) -> some View { Toggle(name, isOn: on).frame(minHeight: 52).tint(.water).overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) } }
    private func link(_ name: String, _ value: String, _ place: Place) -> some View {
        NavigationLink(value: place) {
            HStack { Text(name); Spacer(); Text(value).foregroundStyle(.quiet); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true) }
                .frame(minHeight: 52).contentShape(.rect).overlay(alignment: .bottom) { Rectangle().fill(.hair).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}

/// The people behind it, and the other apps. The links go to the website, so new App Store pages need no update here.
private struct LittleCommonsSection: View {
    private static let apps: [(name: String, line: String, page: String, logo: ImageResource, isRounded: Bool)] = [
        ("demora", tr("makes changes to your screen-time rules wait"), "demora", .demoraLogo, true), ("dian", tr("a paper-like journal for your days"), "dian", .dianLogo, true),
        ("dot remote", tr("your coffee scale on one calm screen"), "dot-remote", .dotRemoteLogo, false), ("so la", tr("learn to read sheet music"), "so-la", .soLaLogo, false),
        ("abcdash", tr("how fast can you type the alphabet?"), "abcdash", .abcdashLogo, false), ("roce", tr("a racing game where the walls make you faster"), "roce", .roceLogo, false),
        ("pinza", tr("keeps track of your clothes and what needs a wash"), "pinza", .pinzaLogo, false),
    ]
    @ScaledMetric(relativeTo: .headline) private var bird = 17.0
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Link(destination: Brand.site) {
                HStack(spacing: 9) {
                    LittleCommonsBird().stroke(style: StrokeStyle(lineWidth: bird * LittleCommonsBird.line, lineCap: .round, lineJoin: .round)).frame(width: bird * LittleCommonsBird.aspect, height: bird).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                    Text(tr("by little commons")).font(.serif(.title3))
                }
                .frame(minHeight: 44)
            }
            Text(tr("free apps without ads, accounts or tracking. the code is open.")).foregroundStyle(.quiet)
            Text(tr("also by little commons")).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
            ForEach(Self.apps, id: \.page) { a in
                Link(destination: Brand.site.appending(path: a.page + "/")) {
                    HStack(spacing: 14) {
                        Image(a.logo).resizable().interpolation(.high).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: a.isRounded ? 0 : 11)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) { Text(a.name).font(.headline); Text(a.line).font(.footnote).foregroundStyle(.quiet) }.multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 56).contentShape(.rect)
                }
                .accessibilityHint(tr("opens the browser"))
            }
            FlowRow(spacing: 10) {
                Link("littlecommons.org", destination: Brand.site); Link(tr("write to us"), destination: Brand.contact)
            }
            .buttonStyle(ChipButton()).padding(.top, 6)
            Text("\(Brand.name) \(Brand.version)").font(.footnote).foregroundStyle(.quiet)
        }
        .foregroundStyle(.ink)
    }
}

struct FilesScreen: View {
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                Block(tr("take it with you")) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("everything you keep, in one file that you can open without this app.")).foregroundStyle(.quiet)
                        Button(tr("share everything")) { navigator.sharing = .init(items: library.everything, isAll: true) }.buttonStyle(BigButton())
                        FlowRow { ForEach(ItemKind.allCases.filter { $0 != .device && !library.parcel[$0].isEmpty }, id: \.self) { k in Button("\(library.parcel[k].count) \(k.word(library.parcel[k].count))") { navigator.sharing = .init(items: library.parcel[k]) }.buttonStyle(ChipButton()) } }
                    }
                }
                CopiesBlock()
                Block(tr("bring something in")) { VStack(alignment: .leading, spacing: 12) { Text(tr("a file from this app, the zip from Beanconqueror, or what an assistant wrote. you'll see what's in it first.")).foregroundStyle(.quiet); FlowRow { ImportButtons() }.buttonStyle(ChipButton()) } }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("your data"))
    }
}

struct AssistantsScreen: View {
    @Environment(Library.self) private var library
    @Environment(AssistantSettings.self) private var settings
    @State private var asking: AssistantGuide.Task?
    @State private var copied: AssistantGuide.Task?
    @State private var file: URL?
    private func words(_ t: AssistantGuide.Task) -> (String, String) {
        switch t { case .recipe: (tr("write a recipe"), tr("it asks about your coffee first. it can also make a variation of one you have, when you say its name.")); case .coffee: (tr("read a coffee bag"), tr("paste this, then send a picture of the bag.")); case .revision: (tr("improve a recipe"), tr("copy this from a brew or recipe instead, so your data goes along.")); case .variation: (tr("change a recipe a little"), tr("for one coffee or one day, without another recipe. say which recipe it is.")); case .anything: (tr("anything else"), tr("all the rules of the file format.")) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text(tr("works with any assistant you already use. copy the instructions, paste them there, then copy its answer and import it. this way the app itself sends nothing. the names of your equipment are in the instructions.")).foregroundStyle(.quiet)
                VStack(spacing: 8) { ForEach([AssistantGuide.Task.recipe, .variation, .coffee, .anything]) { t in
                    VStack(alignment: .leading, spacing: 8) { Text(words(t).0).font(.serif(.title3)); Text(words(t).1).foregroundStyle(.quiet); FlowRow { Button(copied == t ? tr("copied") : tr("copy instructions")) { UIPasteboard.general.string = AssistantGuide.text(for: t, with: library.parcel); copied = t }.buttonStyle(ChipButton(isOn: copied == t, rest: Theme.paper)); if settings.isReady { Button(tr("ask here")) { asking = t }.buttonStyle(ChipButton(rest: Theme.paper)) } } }.padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
                } }
                Text(tr("to improve a recipe, open it or one of its brews and choose share.")).foregroundStyle(.quiet)
                Block(tr("then")) { FlowRow { ImportButtons() }.buttonStyle(ChipButton()) }
                AssistantSetup()
                if let file { Block(tr("the whole guide")) { ShareLink(tr("share it as a file"), item: file).buttonStyle(ChipButton()) } }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("assistants"))
        .sheet(item: $asking) { AskScreen(task: $0) }
        .task { let u = URL.temporaryDirectory.appending(path: "coffee-file-format.md"); if (try? Data(AssistantGuide.document.utf8).write(to: u)) != nil { file = u } }
    }
}

private struct HelpScreen: View {
    private static let parts: [(String, String)] = [
        (tr("brewing"), tr("choose a recipe, put the brewer on the scale, tap start and pour. the steps go on by themselves: a pour at its weight, a wait after its time, a stage of a shot at whatever its recipe names first. the screen says what comes next, and two small arrows go on early or back. starting and ending can happen by themselves too, that's for you to choose.")),
        (tr("reading the screen"), tr("the water climbs to the line where you stop. the stream is as wide as you pour: keep it between the two posts. if it spills over in red, pour slower. the small mark on the left shows where the water should be by now.")),
        (tr("waiting"), tr("the next line comes down to the surface. when it arrives, pour.")),
        (tr("swirling and stirring"), tr("when you hold the brewer, the scale's numbers mean nothing, so they aren't counted. the graph has a gap there. you can start a swirl yourself whenever you want.")),
        (tr("the end"), tr("lift the brewer when it's empty. the scale notices and the brew ends.")),
        (tr("lifting by accident"), tr("the brew pauses its judging and goes on when the brewer is back.")),
        (tr("espresso"), tr("the block is your pressure. meet the line that comes from the right. the bar at the bottom is the cup.")),
        (tr("without a scale"), tr("the app counts the time and shows where the water should be, as an outline. you tap next if you're faster.")),
        (tr("on the lock screen"), tr("while you brew, the lock screen and the dynamic island show the time, the weight, the step and what comes next. when nothing new arrives, the numbers go away instead of getting old. your phone asks once if ladera may do this, and there's a switch in settings.")),
        (tr("widgets"), tr("brew opens your next brew as it was last time. coffees shows what's left. last brew asks how it was until you've said it. hold an empty place on your home or lock screen to add one.")),
        (tr("freezing"), tr("open a coffee and its bag. freeze the whole bag, or divide it into doses first. the days in the freezer are counted apart. the app never says how fresh a coffee is.")),
        (tr("numbers"), tr("tap any number of a brew to see how it's known: measured by a device, calculated from that, or interpreted. for pour-over the scale sees water going in, never coffee coming out.")),
        (tr("adding a coffee"), tr("take a picture of the bag and check what was filled in. or let an assistant write it: copy its answer, touch + and import, then paste.")),
        (tr("changing one thing"), tr("a brew keeps what you really used, so the next one starts from there. on a finished brew, make a new version and the change is already in it. the old version stays.")),
        (tr("notes while brewing"), tr("touch note to mark a first drip, a spill or a clog. you can give it better words afterwards, and correct what you used.")),
        (tr("simulated brews"), tr("nobody pours and no coffee is used. they are marked everywhere.")),
    ]
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(Self.parts, id: \.0) { p in VStack(alignment: .leading, spacing: 6) { Text(p.0).font(.serif(.title3)).accessibilityAddTraits(.isHeader); Text(p.1) }.padding(18).frame(maxWidth: .infinity, alignment: .leading).block() }; FlowRow { Link(tr("ask us"), destination: Brand.contact); Link(tr("read it on the web"), destination: Brand.help) }.buttonStyle(ChipButton()) }.column().padding(.vertical, 8) }
            .page().navigationTitle(tr("help"))
    }
}

private struct PrivacyScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(tr("your coffee stays on your phone.")).font(.serif(.title))
                Text(tr("there's no account, no ads and no tracking. \(Links.isOn ? tr("the app sends us something only when you share a recipe or a brew with a link.") : tr("the app never sends anything to us.")) if you turn on asking an assistant with your own key, what you choose goes to that provider when you press send, and nowhere else. it's off until you turn it on, and it asks you before the first question to each provider."))
                if Links.isOn {
                    Text(tr("before something goes online you see everything that will be there: the recipe, the coffee, equipment and pictures you leave in, and a name if you type one. how a brew went and tasted goes only when you share that brew. prices, dates and everything else you keep never go. anyone with the link can see it, and there's no public list."))
                    Text(tr("it's kept on a server of ours at Cloudflare. so that only the real app can use it, Apple gives us a number for this installation of the app. it doesn't say who you are. you can delete what you shared in settings. a link that nobody opens for 12 months is deleted."))
                }
                Text(tr("bluetooth is only used to find, read and control the scales and sensors you add. the camera is only used when you take a picture, and pictures lose their location when you add them."))
                Text(tr("while you brew, the recipe's name, the time and the weight are on your lock screen, where others can see them. you can turn that off in settings. widgets read a small copy of your next brew, your open coffees and your last brew. it stays on this phone too."))
                Text(tr("a file leaves the app only when you share it, or when you turn on a copy by itself. that one goes into the folder you choose, and nowhere else. a folder in iCloud Drive is also kept by Apple. your phone's own backup may include the app's data, as with any app."))
                Text(tr("deleting the app deletes your coffees, recipes and brews, so share a copy first if you want to keep them. if you saved a key for an assistant, delete it in settings before that, because iOS may keep it."))
                FlowRow { Link(tr("ask about your data"), destination: Brand.privacy); Link(tr("read it on the web"), destination: Brand.privacyPage) }.buttonStyle(ChipButton())
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("privacy"))
    }
}
