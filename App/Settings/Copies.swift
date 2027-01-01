import Exchange
import Model
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Keeps a fresh copy of everything in a folder the person chose. It is made when they leave the app after a change,
/// and it is the same file "share everything" makes, so an import gets it all back.
@Observable final class Copies {
    enum Trouble: String { case gone, full, large, unreadable, other }

    private(set) var isOn: Bool
    /// What the folder is called.
    private(set) var folder: String?
    /// The copies this app wrote there and hasn't taken away, the newest last.
    private(set) var made: [Backup.Made]
    private(set) var trouble: Trouble?
    private(set) var isWorking = false

    @ObservationIgnored private var bookmark: Data?
    @ObservationIgnored private var working: Task<Void, Never>?
    @ObservationIgnored private let kept = UserDefaults.standard
    @ObservationIgnored private let log = Logger(subsystem: "coffee", category: "copies")

    init() {
        isOn = kept.bool(forKey: "copies.on"); folder = kept.string(forKey: "copies.name"); bookmark = kept.data(forKey: "copies.folder")
        made = kept.data(forKey: "copies.made").flatMap { try? JSONDecoder().decode([Backup.Made].self, from: $0) } ?? []
        trouble = kept.string(forKey: "copies.trouble").flatMap(Trouble.init)
    }

    var words: String? {
        switch trouble {
        case nil: nil
        case .gone: tr("the folder can't be found anymore. choose it again, or another one.")
        case .full: tr("there's no space left for a copy.")
        case .large: tr("there are too many pictures for one file.")
        case .unreadable: tr("some of your things can't be read right now, so the older copies stay as they are.")
        case .other: tr("the last try didn't work. ladera tries again the next time.")
        }
    }

    // MARK: Choices

    /// The system lets the app back into this folder later, and only into this one.
    func choose(_ url: URL, _ library: Library) {
        let mine = url.startAccessingSecurityScopedResource(); defer { if mine { url.stopAccessingSecurityScopedResource() } }
        guard let b = try? url.bookmarkData() else { say(.gone); return }
        // The copies in the folder before stay there. This app doesn't look after them anymore.
        if b != bookmark { made = [] }
        bookmark = b; folder = url.lastPathComponent; isOn = true; say(nil); keep()
        make(library)
    }
    func turn(on: Bool, _ library: Library) {
        isOn = on; if !on { say(nil) }; keep()
        if on { makeIfDue(library) }
    }
    var hasFolder: Bool { bookmark != nil }

    private func keep() {
        kept.set(isOn, forKey: "copies.on"); kept.set(folder, forKey: "copies.name"); kept.set(bookmark, forKey: "copies.folder"); kept.set(try? JSONEncoder().encode(made), forKey: "copies.made")
    }
    private func say(_ t: Trouble?) { trouble = t; kept.set(t?.rawValue, forKey: "copies.trouble") }

    // MARK: Making one

    func makeIfDue(_ library: Library) {
        guard isOn, library.isLoaded, trouble != nil || Backup.isDue(changed: library.changed, last: made.last) else { return }
        make(library)
    }

    func make(_ library: Library) {
        guard isOn, let bookmark, working == nil else { return }
        // Something that can't be read would be missing from the new copy, and maybe it is only in the old one.
        guard library.isLoaded, library.trouble == nil else { say(.unreadable); return }
        isWorking = true
        // The system lets the app finish this after someone left it.
        var pass = UIBackgroundTaskIdentifier.invalid
        pass = UIApplication.shared.beginBackgroundTask(withName: tr("copy")) { [weak self] in self?.working?.cancel(); UIApplication.shared.endBackgroundTask(pass); pass = .invalid }
        let made = made, parcel = library.parcel, device = UIDevice.current.model
        working = Task {
            let start = Date.now, items = parcel.count
            let temporary = URL.temporaryDirectory.appending(path: "copy-\(UUID().uuidString).zip")
            do {
                try await library.write(parcel, to: temporary)
                let done = try await Task.detached { try Self.put(temporary, in: bookmark, device: device, items: items, at: start, made: made) }.value
                self.made = done.made; self.bookmark = done.bookmark; folder = done.folder
                say(nil); keep()
            } catch is CancellationError {
                // Out of time. It is still due, so it is made when the app is opened again.
            } catch {
                log.error("copy: \(error)")
                let isNew = trouble == nil
                say(Self.trouble(error))
                // Said once. After that it stands in the settings until a copy works again.
                if isNew { withAnimation { library.notice = .init(text: tr("no copy could be made. “your data” in the settings says why"), undo: []) } }
            }
            try? FileManager.default.removeItem(at: temporary)
            isWorking = false; working = nil
            if pass != .invalid { UIApplication.shared.endBackgroundTask(pass); pass = .invalid }
        }
    }

    private nonisolated struct Gone: Error {}
    private nonisolated static func trouble(_ error: any Error) -> Trouble {
        if error is Gone { return .gone }
        if error as? ZipError == .tooBig { return .large }
        let e = error as NSError, under = e.userInfo[NSUnderlyingErrorKey] as? NSError
        if e.domain == NSCocoaErrorDomain, e.code == NSFileWriteOutOfSpaceError { return .full }
        if [e, under].contains(where: { $0?.domain == NSPOSIXErrorDomain && $0?.code == Int(ENOSPC) }) { return .full }
        if e.domain == NSCocoaErrorDomain, [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(e.code) { return .gone }
        return .other
    }

    /// Puts the finished file into the folder, and only then takes the oldest one of its own away.
    private nonisolated static func put(_ file: URL, in bookmark: Data, device: String, items: Int, at: Date, made: [Backup.Made]) throws -> (made: [Backup.Made], bookmark: Data, folder: String) {
        var isOld = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isOld) else { throw Gone() }
        let mine = folder.startAccessingSecurityScopedResource(); defer { if mine { folder.stopAccessingSecurityScopedResource() } }
        guard !folder.pathComponents.contains(".Trash"), (try? folder.checkResourceIsReachable()) == true else { throw Gone() }
        let there = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        let (name, old) = Backup.next("ladera", on: device, day: Day(at), items: items, made: made, there: there)
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        // Other apps and iCloud look at this folder too, so they are told before something in it changes.
        func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions, _ work: (URL) throws -> Void) throws {
            var outer: NSError?, result: Result<Void, any Error> = .failure(Gone())
            NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &outer) { to in result = Result { try work(to) } }
            if let outer { throw outer }
            try result.get()
        }
        try coordinate(folder.appending(path: name), .forReplacing) { to in
            try Data(contentsOf: file, options: .mappedIfSafe).write(to: to, options: .atomic)
            guard try FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Int == size else { throw CocoaError(.fileWriteUnknown) }
        }
        for o in old where there.contains(o) { try? coordinate(folder.appending(path: o), .forDeleting) { try FileManager.default.removeItem(at: $0) } }
        let left = made.filter { $0.name != name && !old.contains($0.name) } + [Backup.Made(name: name, at: at, size: size, items: items)]
        return (left, isOld ? (try? folder.bookmarkData()) ?? bookmark : bookmark, folder.lastPathComponent)
    }
}

/// The switch for it, on the page of the person's own data.
struct CopiesBlock: View {
    @Environment(Library.self) private var library
    @Environment(Copies.self) private var copies
    @State private var isPicking = false

    var body: some View {
        Block(tr("a copy by itself")) {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("everything you keep is only on this device. ladera can put a fresh copy in a folder you choose. in iCloud Drive it's still there when the device isn't.")).foregroundStyle(.quiet)
                SwitchBlock(tr("keep a copy in a folder"), isOn: Binding(get: { copies.isOn }, set: { on in if on, !copies.hasFolder { isPicking = true } else { copies.turn(on: on, library) } })) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let words = copies.words { Label(words, systemImage: "exclamationmark.triangle").foregroundStyle(.alert) }
                        if let last = copies.made.last {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(copies.trouble == nil ? tr("last copy") : tr("last good copy")).font(.footnote).foregroundStyle(.quiet)
                                Text(Say.day(last.at)).font(.serif(.title3))
                                Text(tr("in “\(copies.folder ?? "")”, \(Int64(last.size).formatted(.byteCount(style: .file)))")).font(.subheadline).foregroundStyle(.quiet)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        FlowRow {
                            Button(copies.isWorking ? tr("making a copy…") : tr("make one now")) { copies.make(library) }.disabled(copies.isWorking)
                            Button(tr("choose another folder")) { isPicking = true }.disabled(copies.isWorking)
                        }
                        .buttonStyle(ChipButton(rest: Theme.paper))
                        Text(tr("a new one is made when you leave the app after a change, at most once a day when your pictures make it large. the last three days stay. to get everything back, bring a copy in below.")).font(.subheadline).foregroundStyle(.quiet)
                    }
                    .padding(.bottom, 8)
                }
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { r in if case .success(let url) = r { copies.choose(url, library) } }
    }
}
