import Foundation
import Model

/// One change to what is stored. Applying changes gives back the changes that undo them.
public enum Change: Sendable, Equatable {
    case put(ItemKind, UUID, Data)
    case delete(ItemKind, UUID)
    case putRecording(UUID, Data)
    case deleteRecording(UUID)
    case putPicture(UUID, Data)
    case deletePicture(UUID)
    case putFact(String, Data)
    case deleteFact(String)

    public static func save<T: Item>(_ item: T) throws -> Change { .put(T.kind, item.id, try JSON.encoder().encode(item)) }
    public static func remove<T: Item>(_ item: T) -> Change { .delete(T.kind, item.id) }
    public static func save(_ recording: Recording, for brew: UUID) throws -> Change { .putRecording(brew, try JSON.encoder().encode(recording)) }
}

/// Everything the app keeps, in one file on the phone.
///
/// Each item is one JSON document, in the same shape as an exported file. SQLite gives all-or-nothing
/// writes, so an import or a deletion that touches many items can't stop halfway.
public actor Store {
    /// Each entry brings the file from one version to the next. Never edit one that has shipped: add another.
    static let migrations: [@Sendable (Database) throws -> Void] = [
        { db in
            try db.run("CREATE TABLE items (kind TEXT NOT NULL, id TEXT NOT NULL, json BLOB NOT NULL, PRIMARY KEY (kind, id)) WITHOUT ROWID")
            try db.run("CREATE TABLE recordings (brew TEXT PRIMARY KEY, json BLOB NOT NULL)")
        },
        { db in try db.run("CREATE TABLE pictures (id TEXT PRIMARY KEY, jpeg BLOB NOT NULL)") },
        { db in try db.run("CREATE TABLE facts (key TEXT PRIMARY KEY, value BLOB NOT NULL)") },
        accessoriesApart,
    ]

    /// Slow feeders and other accessories were words on a grinder or brewer. Now each is a thing of its own.
    private static func accessoriesApart(_ db: Database) throws {
        func read<T: Item>(_ type: T.Type) throws -> [T] {
            try db.run("SELECT json FROM items WHERE kind = ?", [.text(T.kind.rawValue)]) { Database.blob($0, 0) }.compactMap { try? JSON.decoder().decode(T.self, from: $0) }
        }
        func write<T: Item>(_ x: T) throws { try db.run("INSERT OR REPLACE INTO items VALUES (?, ?, ?)", [.text(T.kind.rawValue), .text(x.id.uuidString), .blob(try JSON.encoder().encode(x))]) }
        var made: [Accessory] = []
        func add(_ a: Accessory) { made.removeAll { $0.id == a.id }; made.append(a) }
        for var g in try read(Grinder.self).sorted(by: { $0.name < $1.name }) { if let a = AccessoryWords.split(&g, known: made) { add(a); try write(g) } }
        for var b in try read(Brewer.self).sorted(by: { $0.name < $1.name }) where !b.accessories.isEmpty { AccessoryWords.split(&b, known: made).forEach(add); try write(b) }
        for a in made { try write(a) }
    }

    private let db: Database

    public init(url: URL) throws { try self.init(url: url, migrations: Self.migrations) }

    init(url: URL, migrations: [@Sendable (Database) throws -> Void]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        let db = try Database(path: url.path)
        let version = try db.version
        guard version <= migrations.count else { throw StorageError.madeByNewerVersion }
        if version < migrations.count {
            if !isNew, version > 0 {
                // A copy from just before the upgrade, in case something goes wrong with it.
                let copy = url.deletingPathExtension().appendingPathExtension("before-\(migrations.count).sqlite")
                try? FileManager.default.removeItem(at: copy)
                try db.run("VACUUM INTO ?", [.text(copy.path)])
            }
            try db.transaction {
                for step in migrations[version...] { try step(db) }
                try db.run("PRAGMA user_version = \(migrations.count)")
            }
        }
        self.db = db
    }

    // MARK: Reading

    /// Items that can't be read are counted, never dropped from the file.
    public func all<T: Item>(_ type: T.Type) throws -> (items: [T], unreadable: Int) {
        let decoder = JSON.decoder()
        let rows = try db.run("SELECT json FROM items WHERE kind = ?", [.text(T.kind.rawValue)]) { Database.blob($0, 0) }
        let items = rows.compactMap { try? decoder.decode(T.self, from: $0) }
        return (items, rows.count - items.count)
    }

    public func item<T: Item>(_ type: T.Type, _ id: UUID) throws -> T? {
        try json(T.kind, id).map { try JSON.decoder().decode(T.self, from: $0) }
    }

    private func json(_ kind: ItemKind, _ id: UUID) throws -> Data? {
        try db.run("SELECT json FROM items WHERE kind = ? AND id = ?", [.text(kind.rawValue), .text(id.uuidString)]) { Database.blob($0, 0) }.first
    }

    public func recording(for brew: UUID) throws -> Recording? { try recordingData(brew).map { try JSON.decoder().decode(Recording.self, from: $0) } }
    /// The readings just as they are stored.
    public func recordingData(_ brew: UUID) throws -> Data? {
        try db.run("SELECT json FROM recordings WHERE brew = ?", [.text(brew.uuidString)]) { Database.blob($0, 0) }.first
    }
    public func recordingIDs() throws -> Set<UUID> { Set(try db.run("SELECT brew FROM recordings") { Database.text($0, 0) }.compactMap(UUID.init(uuidString:))) }
    public func picture(_ id: UUID) throws -> Data? {
        try db.run("SELECT jpeg FROM pictures WHERE id = ?", [.text(id.uuidString)]) { Database.blob($0, 0) }.first
    }
    public func pictureIDs() throws -> Set<UUID> { Set(try db.run("SELECT id FROM pictures") { Database.text($0, 0) }.compactMap(UUID.init(uuidString:))) }

    /// Small facts about the app itself, such as whether the first recipes were added.
    public func fact(_ key: String) throws -> Data? { try db.run("SELECT value FROM facts WHERE key = ?", [.text(key)]) { Database.blob($0, 0) }.first }
    public func setFact(_ key: String, _ value: Data) throws { try db.run("INSERT OR REPLACE INTO facts VALUES (?, ?)", [.text(key), .blob(value)]) }

    /// Every fact whose name begins like this.
    public func facts(_ start: String) throws -> [String: Data] {
        Dictionary(try db.run("SELECT key, value FROM facts") { (Database.text($0, 0), Database.blob($0, 1)) }.filter { $0.0.hasPrefix(start) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Writing

    /// Applies all the changes or none, and returns what undoes them.
    @discardableResult
    public func apply(_ changes: [Change]) throws -> [Change] {
        try db.transaction {
            var undo: [Change] = []
            for change in changes {
                switch change {
                case .put(let kind, let id, let data):
                    undo.append(try json(kind, id).map { .put(kind, id, $0) } ?? .delete(kind, id))
                    try db.run("INSERT OR REPLACE INTO items VALUES (?, ?, ?)", [.text(kind.rawValue), .text(id.uuidString), .blob(data)])
                case .delete(let kind, let id):
                    if let old = try json(kind, id) { undo.append(.put(kind, id, old)) }
                    try db.run("DELETE FROM items WHERE kind = ? AND id = ?", [.text(kind.rawValue), .text(id.uuidString)])
                case .putRecording(let brew, let data):
                    undo.append(try recordingData(brew).map { .putRecording(brew, $0) } ?? .deleteRecording(brew))
                    try db.run("INSERT OR REPLACE INTO recordings VALUES (?, ?)", [.text(brew.uuidString), .blob(data)])
                case .deleteRecording(let brew):
                    if let old = try recordingData(brew) { undo.append(.putRecording(brew, old)) }
                    try db.run("DELETE FROM recordings WHERE brew = ?", [.text(brew.uuidString)])
                case .putPicture(let id, let data):
                    undo.append(try picture(id).map { .putPicture(id, $0) } ?? .deletePicture(id))
                    try db.run("INSERT OR REPLACE INTO pictures VALUES (?, ?)", [.text(id.uuidString), .blob(data)])
                case .deletePicture(let id):
                    if let old = try picture(id) { undo.append(.putPicture(id, old)) }
                    try db.run("DELETE FROM pictures WHERE id = ?", [.text(id.uuidString)])
                case .putFact(let key, let data):
                    undo.append(try fact(key).map { .putFact(key, $0) } ?? .deleteFact(key))
                    try setFact(key, data)
                case .deleteFact(let key):
                    if let old = try fact(key) { undo.append(.putFact(key, old)) }
                    try db.run("DELETE FROM facts WHERE key = ?", [.text(key)])
                }
            }
            return undo.reversed()
        }
    }
}
