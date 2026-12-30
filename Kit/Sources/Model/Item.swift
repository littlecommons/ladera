import Foundation

public enum ItemKind: String, Codable, CaseIterable, Sendable, Hashable {
    case coffee, recipe, variation, brew, grinder, brewer, accessory, vessel, water, collection, device

    /// The name of its list in exported files.
    public var plural: String { self == .accessory ? "accessories" : rawValue + "s" }
}

/// Anything the app keeps. Every kind can be archived, deleted, exported and imported.
public protocol Item: Codable, Hashable, Identifiable, Sendable where ID == UUID {
    static var kind: ItemKind { get }
    var id: UUID { get set }
    var created: Date { get set }
    var updated: Date { get set }
    var archived: Date? { get set }
    var title: String { get }
}

/// Something to brew with that can have a photo of its own instead of its drawing.
public protocol Pictured: Item { var pictures: [Picture]? { get set } }
extension Grinder: Pictured {}
extension Brewer: Pictured {}
extension Accessory: Pictured {}
extension Vessel: Pictured {}

public extension Item {
    /// Every picture it shows, the first one first.
    var shownPictures: [Picture] { (self as? Coffee)?.pictures ?? (self as? Brew)?.pictures ?? (self as? any Pictured)?.pictures ?? [] }
    var isArchived: Bool { archived != nil }
}

/// A link to another item that still reads well after the other item is gone.
public struct Link: Codable, Hashable, Sendable {
    public var id: UUID?
    public var name: String
    public init(id: UUID? = nil, name: String) { self.id = id; self.name = name }
}

public struct Span: Codable, Hashable, Sendable {
    public var low, high: Double
    public init(_ low: Double, _ high: Double) { self.low = min(low, high); self.high = max(low, high) }
    public func contains(_ v: Double) -> Bool { v >= low && v <= high }
    public var middle: Double { (low + high) / 2 }
}

/// A picture is stored once, by id, apart from the item that shows it.
public struct Picture: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var caption: String?
    public init(id: UUID = UUID(), caption: String? = nil) { self.id = id; self.caption = caption }
}
