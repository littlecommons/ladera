import Foundation
import Model

/// The little that the widgets show, written beside the library each time something changes. The library itself
/// never moves: this is a copy that can be thrown away and made again.
public struct GlanceFile: Codable, Hashable, Sendable {
    /// Raised when an older widget couldn't make sense of the file any more. Fields can be added without it.
    public static let version = 1
    public var version = GlanceFile.version
    public var next: Next?
    public var coffees: [Bean] = []
    public var last: Last?
    public init() {}

    /// What the large card on the first page starts.
    public struct Next: Codable, Hashable, Sendable {
        public var name: String
        public var coffee: String?
        public var isShot: Bool
        public var dose, output, temperature: Double?
        public var grind: String?
        public var line: Line
        public init(name: String, coffee: String? = nil, isShot: Bool = false, dose: Double? = nil, output: Double? = nil, temperature: Double? = nil, grind: String? = nil, line: Line = Line([])) {
            self.name = name; self.coffee = coffee; self.isShot = isShot; self.dose = dose; self.output = output; self.temperature = temperature; self.grind = grind; self.line = line
        }
    }

    /// An open coffee. The days are counted when it is shown, because the file may be older than today.
    public struct Bean: Codable, Hashable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
        public var roaster: String?
        /// Grams in all its open bags, and what they held when they were new. Unknown stays unknown.
        public var left, full: Double?
        public var roasted: Day?
        public var frozen: [Freeze] = []
        public init(id: UUID, name: String, roaster: String? = nil, left: Double? = nil, full: Double? = nil, roasted: Day? = nil, frozen: [Freeze] = []) {
            self.id = id; self.name = name; self.roaster = roaster; self.left = left; self.full = full; self.roasted = roasted; self.frozen = frozen
        }
        public func age(on day: Day) -> Age? { Age(roasted: roasted, frozen: frozen, on: day) }
        /// How much of it is still there, 0 to 1.
        public var part: Double? { left.flatMap { l in full.flatMap { $0 > 0 ? min(max(l / $0, 0), 1) : nil } } }
    }

    public struct Last: Codable, Hashable, Sendable {
        public var id: UUID
        public var name: String
        public var recipe: String?
        public var started: Date
        public var isShot: Bool
        /// Grams of coffee, and of water poured or beverage in the cup.
        public var dose, output: Double?
        public var seconds: Double
        /// Out of ten, once someone has said it.
        public var enjoyment: Double?
        public var line: Line
        public init(id: UUID, name: String, recipe: String? = nil, started: Date, isShot: Bool = false, dose: Double? = nil, output: Double? = nil, seconds: Double, enjoyment: Double? = nil, line: Line = Line([])) {
            self.id = id; self.name = name; self.recipe = recipe; self.started = started; self.isShot = isShot; self.dose = dose; self.output = output; self.seconds = seconds; self.enjoyment = enjoyment; self.line = line
        }
    }

    /// The outline of a recipe or a brew, from 0 to 1 both ways, with no more points than a small picture needs.
    public struct Line: Codable, Hashable, Sendable {
        public var x: [Double] = [], y: [Double] = []
        public init(_ points: [(Double, Double)], most: Int = 48) {
            guard points.count > 1, let end = points.map(\.0).max(), let top = points.map(\.1).max(), end > 0, top > 0 else { return }
            let step = max(Int((Double(points.count) / Double(most)).rounded(.up)), 1)
            for (i, p) in points.enumerated() where i % step == 0 || i == points.count - 1 {
                x.append((min(max(p.0 / end, 0), 1) * 1000).rounded() / 1000); y.append((min(max(p.1 / top, 0), 1) * 1000).rounded() / 1000)
            }
        }
        public var points: [(x: Double, y: Double)] { zip(x, y).map { ($0, $1) } }
        public var isEmpty: Bool { x.count < 2 }
    }

    // MARK: On the phone

    public static func url(group: String) -> URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "glance.json") }

    /// Nil when there is none yet, or when it is from a newer version than this one understands.
    public static func read(_ url: URL?) -> GlanceFile? {
        guard let url, let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(GlanceFile.self, from: data), file.version <= version else { return nil }
        return file
    }

    /// Writes it whole or not at all. True when something is different from before.
    @discardableResult public func write(to url: URL?) throws -> Bool {
        guard let url, Self.read(url) != self else { return false }
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
        // Widgets are drawn while the phone is locked too, once it was unlocked after it started.
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try JSONEncoder().encode(self).write(to: url, options: options)
        return true
    }
}

/// Where a tap on a widget or on the lock screen goes. The address isn't registered with the system, so no other app can use it.
public enum GlanceLink: Hashable, Sendable {
    case next, now, coffees
    case coffee(UUID), brew(UUID), taste(UUID)
    private static let scheme = "glance"

    public var url: URL {
        let text = switch self {
        case .next: "next"
        case .now: "now"
        case .coffees: "coffees"
        case .coffee(let id): "coffee/\(id)"
        case .brew(let id): "brew/\(id)"
        case .taste(let id): "taste/\(id)"
        }
        return URL(string: "\(Self.scheme)://\(text)")!
    }

    public init?(_ url: URL) {
        guard url.scheme == Self.scheme, let place = url.host() else { return nil }
        let id = UUID(uuidString: url.lastPathComponent)
        switch (place, id) {
        case ("next", nil): self = .next
        case ("now", nil): self = .now
        case ("coffees", nil): self = .coffees
        case ("coffee", let id?): self = .coffee(id)
        case ("brew", let id?): self = .brew(id)
        case ("taste", let id?): self = .taste(id)
        default: return nil
        }
    }
}
