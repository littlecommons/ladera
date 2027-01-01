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
            out = [count(doses, tr("container of it goes too"), tr("containers of it go too")), c.pictures.isEmpty ? nil : tr("its pictures go too"),
                   count(brews { $0.coffee?.id }, tr("brew stays as it is"), tr("brews stay as they are")), count(recipes { $0.coffee?.id }, tr("recipe keeps its name"), tr("recipes keep its name")),
                   count(library.collections.filter { $0.entries.contains { $0.coffee?.id == c.id } }.count, tr("collection keeps its name"), tr("collections keep its name"))]
        case is Recipe:
            out = [count(library.variations(of: item.id).count, tr("variation of it goes too"), tr("variations of it go too")), count(brews { $0.recipe?.id }, tr("brew keeps its own copy"), tr("brews keep their own copy")), count(recipes { $0.parent?.id }, tr("newer version stays"), tr("newer versions stay"))]
        case let b as Brew:
            let found = library.coffees.lazy.compactMap { c in c.use(for: b.id).map { (c, $0.bag, $0.use) } }.first
            out = [tr("its graph and notes go too"), b.pictures.isEmpty ? nil : tr("its pictures go too"), found.map { c, bag, use in
                let grams = Checker.tidy(Exporter.round(use.grams, 1))
                if bag.wasWeighed(after: use) { return tr("the \(grams) g it used stay as they are, because you weighed the coffee afterwards") }
                return tr("it used \(grams) g of \(c.name)") + (bag.finished != nil ? tr(". that bag stays finished") : "")
            }]
        case is Grinder: out = [count(recipes { $0.setup.grinder?.id }, tr("recipe keeps its name"), tr("recipes keep its name")), count(brews { $0.grinder?.id }, tr("brew keeps its own copy"), tr("brews keep their own copy"))]
        case is Brewer: out = [count(recipes { $0.setup.brewer?.id }, tr("recipe keeps its name"), tr("recipes keep its name")), count(brews { $0.brewer?.id }, tr("brew keeps its own copy"), tr("brews keep their own copy"))]
        case is Water: out = [count(recipes { $0.setup.water?.id }, tr("recipe keeps its name"), tr("recipes keep its name")), count(brews { $0.water?.id }, tr("brew keeps its own copy"), tr("brews keep their own copy"))]
        case is Variation: out = [tr("the recipe stays as it is"), count(brews { $0.variation?.id }, tr("brew keeps its own copy"), tr("brews keep their own copy"))]
        case is Accessory: out = [count(library.brews.filter { b in b.setup.accessories.contains { $0.id == item.id } || b.tdsMeter?.id == item.id || b.setup.slowFeeding?.feeder == item.title }.count, tr("brew keeps its name"), tr("brews keep its name"))]
        case is Vessel: out = [count(library.brews.filter { $0.cupWeight?.vessel?.id == item.id }.count, tr("brew keeps the weight it had"), tr("brews keep the weight it had"))]
        case let c as Collection: out = [c.entries.isEmpty ? nil : tr("the coffees in it stay")]
        case is Device: out = [tr("the app won't connect to it until you add it again"), tr("brews made with it stay as they are")]
        default: break
        }
        if let p = (item as? any Pictured)?.pictures, !p.isEmpty { out.append(tr("your photo of it goes too")) }
        return out.compactMap { $0 }
    }

    /// The coffee of these brews that can go back where it came from, in grams. None for a brew that never took any,
    /// and none once what is left was weighed: that number is right already.
    public static func returnable(_ items: [any Item], in library: Parcel) -> Double {
        let gone = Set(items.map(\.id))
        return items.compactMap { $0 as? Brew }.compactMap { b in library.coffees.lazy.filter { !gone.contains($0.id) }.compactMap { $0.use(for: b.id) }.first }.filter { !$0.bag.wasWeighed(after: $0.use) }.reduce(0) { $0 + $1.use.grams }
    }

    /// Everything to store for a deletion. Undoing them brings it all back, pictures and graph included.
    /// `givingBack` puts the coffee the brews used back into its bag, tube or dose.
    public static func changes(deleting items: [any Item], givingBack: Bool = false, in library: Parcel) -> [Change] {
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
        if givingBack {
            for coffee in library.coffees where !ids.contains(coffee.id) {
                var c = coffee
                for b in items where b is Brew { if let u = c.use(for: b.id), !u.bag.wasWeighed(after: u.use) { c.recordBrew(b.id, grams: nil, bag: nil, container: nil) } }
                if c != coffee, let change = try? Change.save(c) { out.append(change) }
            }
        }
        return out + pictures.filter { !kept.contains($0) }.map { .deletePicture($0) }
    }
}
