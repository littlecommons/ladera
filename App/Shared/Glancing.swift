import Glance
import Model
import SwiftUI
import WidgetKit

extension Library {
    /// Leaves the widgets their small copy, and tells them when something in it is new.
    func refreshWidgets() async {
        guard isLoaded, trouble == nil, let url = GlanceGroup.url else { return }
        var g = GlanceFile()
        if let p = usualPlan, let r = p.used {
            g.next = .init(name: r.name, coffee: coffee(p.coffee)?.name, isShot: p.method.weighsBeverage, dose: p.dose, output: p.output, temperature: p.temperature, grind: p.setup.grind, line: .init(RecipeShape.points(r)))
        }
        // The coffee in use first, then the rest as the coffees tab shows them. What was finished isn't there any more.
        let open = parcel.coffees.filter { !$0.isArchived && !$0.openBags.isEmpty }, used = lastBrew(coffee: nil)?.coffee?.id
        g.coffees = (open.filter { $0.id == used } + open.filter { $0.id != used }).prefix(8).map { c in
            let bags = c.openBags, left = bags.compactMap(\.remaining), full = bags.compactMap(\.grams), first = bags[0]
            return .init(id: c.id, name: c.name, roaster: c.roaster, left: left.isEmpty ? nil : left.reduce(0, +), full: full.count == bags.count ? full.reduce(0, +) : nil, roasted: first.roasted, frozen: first.frozen)
        }
        if let b = lastBrew() {
            let line = await outline(of: b).map { (Double($0.x), Double($0.y)) }
            g.last = .init(id: b.id, name: b.title, recipe: b.recipe?.name == b.title ? nil : b.recipe?.name, started: b.started, isShot: b.method.weighsBeverage, dose: b.dose, output: b.finalWeight, seconds: b.shotTime ?? b.duration, enjoyment: b.tasting?.enjoyment, line: .init(line))
        }
        let file = g
        if await Task.detached(operation: { (try? file.write(to: url)) ?? false }).value { WidgetCenter.shared.reloadAllTimelines() }
    }
}

extension Navigator {
    /// A tap on a widget or on the lock screen. A brew that is running stays where it is, whatever was touched.
    func follow(_ link: GlanceLink, in library: Library) {
        guard !isUnderway else { return }
        if brewing != nil {
            // The page before a brew is open. It is already the right one, or it makes room first.
            if link == .next || link == .now { return }
            brewing = nil
            Task { try? await Task.sleep(for: .seconds(0.6)); follow(link, in: library) }
            return
        }
        switch link {
        case .now: break
        case .next: if let p = library.usualPlan { importing = nil; sharing = nil; asking = nil; brew(p) }
        case .coffees: tab = .coffees; paths[.coffees] = NavigationPath()
        case .coffee(let id): if library.coffee(id) != nil { show(CoffeesScreen.Place.coffee(id), in: .coffees) } else { tab = .coffees }
        case .brew(let id): if library.brew(id) != nil { show(BrewsScreen.Place.brew(id), in: .brews) } else { tab = .brews }
        case .taste(let id): if library.brew(id) != nil { tasting = id; show(BrewsScreen.Place.brew(id), in: .brews) } else { tab = .brews }
        }
    }
}
