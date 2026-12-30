import Foundation
import Model

/// The brew being made, written down line by line while it happens. If the app stops, the next launch
/// can rebuild the brew up to its last second.
public struct Journal: Sendable {
    public typealias Line = BrewLine

    public struct Draft: Sendable, Equatable {
        public var brew: Brew
        public var recording: Recording
    }

    public let url: URL
    public init(url: URL) { self.url = url }

    /// Reads as much as was written. A half-written last line is normal after a crash and is skipped.
    public func recover() -> Draft? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSON.decoder()
        var draft: Draft?, last = 0.0
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? decoder.decode(Line.self, from: raw) else { continue }
            switch line {
            case .start(let brew): draft = Draft(brew: brew, recording: Recording())
            case .weight(let w): draft?.recording.weight.append(w); last = max(last, w.t)
            case .pressure(let p): draft?.recording.pressure.append(p); last = max(last, p.t)
            case .offset(let o): draft?.recording.offsets.append(o)
            case .event(let e): draft?.brew.events.append(e); last = max(last, e.at)
            case .exclusion(let x): draft?.brew.excluded.append(x)
            }
        }
        draft?.brew.duration = last
        return draft
    }

    public func discard() { try? FileManager.default.removeItem(at: url) }
}

/// Appends to the journal. Lines are gathered and pushed to disk about once a second.
public actor JournalWriter {
    private let handle: FileHandle
    private let encoder = JSON.encoder()
    private var waiting = Data()

    public init(_ journal: Journal, brew: Brew) throws {
        try FileManager.default.createDirectory(at: journal.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let first = try JSON.encoder().encode(Journal.Line.start(brew)) + Data("\n".utf8)
        try first.write(to: journal.url, options: .atomic)
        handle = try FileHandle(forWritingTo: journal.url)
        try handle.seekToEnd()
    }

    public func append(_ lines: [Journal.Line]) {
        for line in lines { if let data = try? encoder.encode(line) { waiting += data; waiting.append(UInt8(ascii: "\n")) } }
    }

    public func flush() {
        guard !waiting.isEmpty else { return }
        do { try handle.write(contentsOf: waiting); try handle.synchronize(); waiting = Data() } catch {}
    }

    public func close() { flush(); try? handle.close() }
}
