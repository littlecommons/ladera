import Foundation
import Model
import Storage

/// What deleting or archiving something does to everything else. Finished brews keep their own copies, so they never change.
public enum Removal {
    /// Plain sentences for the question before deleting. Empty when nothing else is touched.
    public static func effects(of item: any Item, in library: Parcel) -> [String] {
        func count(_ n: Int, _ one: String, _ many: String) -> String? { n == 0 ? nil : "\(n) \(n == 1 ? one : many)" }
        func recipes(_ key: (Recipe) -> UUID?) -> Int { library.recipes.filter { key($0) == item.id }.count }
        func brews(_ key: (Brew) -> UUID?) -> Int { library.brews.filter { key($0) == item.id }.count }
        var out: [String?] = []
        switch item {
        case let c as Coffee:
            let doses = c.bags.flatMap { b in b.containers.filter { b.left(in: $0) > 0.05 } }.count
            out = [count(doses, "container of it goes too", "containers of it go too"), c.pictures.isEmpty ? nil : "its pictures go too",
                   count(brews { $0.coffee?.id }, "brew stays as it is", "brews stay as they are"), count(recipes { $0.coffee?.id }, "recipe keeps its name", "recipes keep its name"),
                   count(library.collections.filter { $0.entries.contains { $0.coffee?.id == c.id } }.count, "collection keeps its name", "collections keep its name")]
        case is Recipe:
            out = [count(library.variations(of: item.id).count, "variation of it goes too", "variations of it go too"), count(brews { $0.recipe?.id }, "brew keeps its own copy", "brews keep their own copy"), count(recipes { $0.parent?.id }, "newer version stays", "newer versions stay")]
        case let b as Brew:
            let left = library.coffees.lazy.compactMap { $0.use(for: b.id)?.use.grams }.first
            out = ["its graph and notes go too", b.pictures.isEmpty ? nil : "its pictures go too", left.map { "the \(Checker.tidy(Exporter.round($0, 1))) g it used stay counted as used" }]
        case is Grinder: out = [count(recipes { $0.setup.grinder?.id }, "recipe keeps its name", "recipes keep its name"), count(brews { $0.grinder?.id }, "brew keeps its own copy", "brews keep their own copy")]
        case is Brewer: out = [count(recipes { $0.setup.brewer?.id }, "recipe keeps its name", "recipes keep its name"), count(brews { $0.brewer?.id }, "brew keeps its own copy", "brews keep their own copy")]
        case is Water: out = [count(recipes { $0.setup.water?.id }, "recipe keeps its name", "recipes keep its name"), count(brews { $0.water?.id }, "brew keeps its own copy", "brews keep their own copy")]
        case is Variation: out = ["the recipe stays as it is", count(brews { $0.variation?.id }, "brew keeps its own copy", "brews keep their own copy")]
        case is Accessory: out = [count(library.brews.filter { b in b.setup.accessories.contains { $0.id == item.id } || b.tdsMeter?.id == item.id || b.setup.slowFeeding?.feeder == item.title }.count, "brew keeps its name", "brews keep its name")]
        case is Vessel: out = [count(library.brews.filter { $0.cupWeight?.vessel?.id == item.id }.count, "brew keeps the weight it had", "brews keep the weight it had")]
        case let c as Collection: out = [c.entries.isEmpty ? nil : "the coffees in it stay"]
        case is Device: out = ["the app won't connect to it until you add it again", "brews made with it stay as they are"]
        default: break
        }
        if let p = (item as? any Pictured)?.pictures, !p.isEmpty { out.append("your photo of it goes too") }
        return out.compactMap { $0 }
    }

    /// Everything to store for a deletion. Undoing them brings it all back, pictures and graph included.
    public static func changes(deleting items: [any Item], in library: Parcel) -> [Change] {
        // A variation says only what differs, so without its recipe it says nothing.
        let items = items + items.filter { $0 is Recipe }.flatMap { r in library.variations(of: r.id).filter { v in !items.contains { $0.id == v.id } } as [any Item] }
        let ids = Set(items.map(\.id))
        var out: [Change] = [], pictures: [UUID] = []
        for item in items {
            out.append(.delete(type(of: item).kind, item.id))
            pictures += item.shownPictures.map(\.id)
            if let b = item as? Brew { out.append(.deleteRecording(b.id)) }
        }
        // A picture two items share stays while one of them does.
        let kept = Set(ItemKind.allCases.flatMap { k in library[k].filter { !ids.contains($0.id) }.flatMap(\.shownPictures).map(\.id) })
        return out + pictures.filter { !kept.contains($0) }.map { .deletePicture($0) }
    }
}
