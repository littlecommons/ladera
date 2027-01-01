import CoreGraphics
import Foundation

public enum ItemKind: String, Codable, CaseIterable, Sendable, Hashable {
    case coffee, recipe, variation, brew, grinder, brewer, accessory, vessel, water, collection, device

    /// The name of its list in exported files.
    public var plural: String { self == .accessory ? "accessories" : rawValue + "s" }
    /// For people. The two above are for files.
    public func word(_ count: Int = 1) -> String { tr(choice: count == 1 ? rawValue : plural) }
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

/// A picture is stored once and whole, by id, apart from the item that shows it.
public struct Picture: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var caption: String?
    /// Which part of it is shown. Without one it is the middle.
    public var frame: Frame?
    public init(id: UUID = UUID(), caption: String? = nil, frame: Frame? = nil) { self.id = id; self.caption = caption; self.frame = frame }

    /// A square on a picture. Everything is a part of the picture's short side, from the top left corner after it was turned.
    /// It only says where to look, so it can always be changed. Numbers that make no sense are brought back inside when it is used.
    /// A normal photo always fills it. A cut-out, a picture whose background is see-through, may be smaller than its frame.
    public struct Frame: Codable, Hashable, Sendable {
        public var x, y, side: Double
        /// Quarter turns to the right.
        public var turns: Int
        public init(x: Double, y: Double, side: Double, turns: Int = 0) { self.x = x; self.y = y; self.side = side; self.turns = turns }

        /// As large as it can be, in the middle. Width and height are those of the turned picture.
        public static func middle(width: Double, height: Double, turns: Int = 0) -> Frame {
            let short = max(min(width, height), 1)
            return Frame(x: (width / short - 1) / 2, y: (height / short - 1) / 2, side: 1, turns: turns)
        }
        public var quarter: Int { ((turns % 4) + 4) % 4 }

        /// Around something with this place on the picture (in the turned picture's points), with a little space.
        public static func around(_ r: CGRect, width: Double, height: Double, turns: Int = 0) -> Frame {
            let short = max(min(width, height), 1), s = max(r.width, r.height) / short * 1.14
            return Frame(x: r.midX / short - s / 2, y: r.midY / short - s / 2, side: s, turns: turns).inside(width: width, height: height, isCutOut: true)
        }
        /// The largest a frame can be.
        public static func largest(width: Double, height: Double, isCutOut: Bool) -> Double { isCutOut ? max(width, height) / max(min(width, height), 1) * 1.6 : 1 }
        /// Where its corner can go. All of it stays on a photo. The middle of it stays on a cut-out.
        public static func places(side: Double, width: Double, height: Double, isCutOut: Bool) -> (x: ClosedRange<Double>, y: ClosedRange<Double>) {
            let short = max(min(width, height), 1), w = width / short, h = height / short
            return isCutOut ? (-side / 2 ... w - side / 2, -side / 2 ... h - side / 2) : (0 ... max(w - side, 0), 0 ... max(h - side, 0))
        }

        /// Moved and sized so that it makes sense on a picture of this size.
        public func inside(width: Double, height: Double, isCutOut: Bool = false) -> Frame {
            let s = min(max(side, 0.01), Self.largest(width: width, height: height, isCutOut: isCutOut)), p = Self.places(side: s, width: width, height: height, isCutOut: isCutOut)
            return Frame(x: min(max(x, p.x.lowerBound), p.x.upperBound), y: min(max(y, p.y.lowerBound), p.y.upperBound), side: s, turns: quarter)
        }

        /// What a place of another shape shows, in the turned picture's own points. A wide place shows more at the sides,
        /// a tall one more above and below, as far as there is picture. A photo never has an empty edge.
        public func area(shape: Double = 1, width: Double, height: Double, isCutOut: Bool = false) -> CGRect {
            let f = inside(width: width, height: height, isCutOut: isCutOut), short = max(min(width, height), 1), s = f.side * short
            var w = s * max(shape, 1), h = s * max(1 / shape, 1)
            if isCutOut { return CGRect(x: (f.x + f.side / 2) * short - w / 2, y: (f.y + f.side / 2) * short - h / 2, width: w, height: h) }
            let fit = min(width / w, height / h, 1); w *= fit; h *= fit
            let x = (f.x + f.side / 2) * short - w / 2, y = (f.y + f.side / 2) * short - h / 2
            return CGRect(x: min(max(x, 0), width - w), y: min(max(y, 0), height - h), width: w, height: h)
        }

        /// The same part of the picture after one more quarter turn to the right. Width and height are those before it.
        public func turned(width: Double, height: Double, isCutOut: Bool = false) -> Frame {
            let short = max(min(width, height), 1)
            return Frame(x: height / short - y - side, y: x, side: side, turns: quarter + 1).inside(width: height, height: width, isCutOut: isCutOut)
        }
        /// True when it shows the same as another one.
        public func isLike(_ m: Frame) -> Bool { quarter == m.quarter && abs(x - m.x) < 0.002 && abs(y - m.y) < 0.002 && abs(side - m.side) < 0.002 }
    }
}
