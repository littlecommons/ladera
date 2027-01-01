import Foundation
import Model

/// Any number of items of any kind, with the recordings and pictures that belong to them.
/// It is what an export is made from, what an import becomes, and a picture of the library to compare with.
public struct Parcel: Sendable {
    public var coffees: [Coffee] = []
    public var recipes: [Recipe] = []
    public var variations: [Variation] = []
    public var brews: [Brew] = []
    public var grinders: [Grinder] = []
    public var brewers: [Brewer] = []
    public var accessories: [Accessory] = []
    public var vessels: [Vessel] = []
    public var waters: [Water] = []
    public var collections: [Collection] = []
    public var devices: [Device] = []
    public var recordings: [UUID: Recording] = [:]
    /// Pictures by their id, as `Pictures` makes them.
    public var pictures: [UUID: Data] = [:]
    public init() {}

    public subscript(kind: ItemKind) -> [any Item] {
        switch kind {
        case .coffee: coffees; case .recipe: recipes; case .variation: variations; case .accessory: accessories; case .vessel: vessels; case .brew: brews; case .grinder: grinders
        case .brewer: brewers; case .water: waters; case .collection: collections; case .device: devices
        }
    }
    public var count: Int { ItemKind.allCases.reduce(0) { $0 + self[$1].count } }
    public var isEmpty: Bool { count == 0 }

    public mutating func add(_ item: any Item) {
        switch item {
        case let x as Coffee: coffees.append(x)
        case let x as Recipe: recipes.append(x)
        case let x as Variation: variations.append(x)
        case let x as Accessory: accessories.append(x)
        case let x as Vessel: vessels.append(x)
        case let x as Brew: brews.append(x)
        case let x as Grinder: grinders.append(x)
        case let x as Brewer: brewers.append(x)
        case let x as Water: waters.append(x)
        case let x as Collection: collections.append(x)
        case let x as Device: devices.append(x)
        default: break
        }
    }

    /// Recipes that nothing newer has replaced.
    public var newestRecipes: [Recipe] {
        let old = Set(recipes.filter { !$0.isArchived }.compactMap { $0.parent?.id })
        return recipes.filter { !$0.isArchived && !old.contains($0.id) }
    }
    public func variations(of recipe: UUID) -> [Variation] { variations.filter { $0.base.id == recipe } }

    /// Every picture its items show.
    public var pictureIDs: [UUID] { ItemKind.allCases.flatMap { k in self[k].flatMap { $0.shownPictures.map(\.id) } } }

    static func type(of kind: ItemKind) -> any Item.Type {
        switch kind { case .coffee: Coffee.self; case .recipe: Recipe.self; case .variation: Variation.self; case .accessory: Accessory.self; case .vessel: Vessel.self; case .brew: Brew.self; case .grinder: Grinder.self; case .brewer: Brewer.self; case .water: Water.self; case .collection: Collection.self; case .device: Device.self }
    }

    /// What an item says, without when it was made and changed.
    static func bare(_ item: any Item) -> JSONValue? { var v = try? json(item); v?["updated"] = nil; v?["created"] = nil; return v }

    /// A starting recipe exactly as it came with the app, in whatever language that was.
    public static func isUntouched(_ r: Recipe) -> Bool {
        let starts = Seeds.everywhere.filter { $0.id == r.id }
        guard !starts.isEmpty, let mine = bare(r) else { return false }
        return starts.contains { bare($0) == mine }
    }
    /// The starting recipes nobody has touched that still speak another language, as they read in this one.
    public static func retold(_ recipes: [Recipe]) -> [Recipe] {
        Seeds.recipes.compactMap { start in
            guard let mine = recipes.first(where: { $0.id == start.id }), bare(mine) != bare(start), isUntouched(mine) else { return nil }
            var new = start; new.created = mine.created; new.updated = mine.updated; return new
        }
    }

    static func json(_ item: any Item) throws -> JSONValue {
        var value = try JSONValue(data: JSON.encoder().encode(item))
        // These only mean something on the phone they come from.
        if item is Device { value["peripheral"] = nil; value["readingChecked"] = nil }
        return withRequiredLists(value, .group(Format.fields(of: Swift.type(of: item).kind)))
    }

    /// Items leave out empty lists. The format wants the ones that are required to be there.
    private static func withRequiredLists(_ value: JSONValue, _ shape: Shape) -> JSONValue {
        switch (value, shape) {
        case (.array(let a), .list(let inner)): return .array(a.map { withRequiredLists($0, inner) })
        case (.object(var o), .group(let fields)):
            for f in fields {
                if let v = o[f.key] { o[f.key] = withRequiredLists(v, f.shape) } else if f.required, case .list = f.shape { o[f.key] = .array([]) }
            }
            return .object(o)
        default: return value
        }
    }
}
