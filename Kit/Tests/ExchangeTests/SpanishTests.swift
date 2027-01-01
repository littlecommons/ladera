import Foundation
import Testing
@testable import Assistant
@testable import Brewing
@testable import Exchange
@testable import Model
@testable import Storage

/// The app in Spanish. The table is read from where the app has it. `tools/words.py` checks that no text is missing in it.
@Suite struct SpanishTests {
    static let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Both/es.lproj/Localizable.strings").standardizedFileURL
    static let table = NSDictionary(contentsOf: file) as? [String: String] ?? [:]
    static let colombia = Tongue(code: "es", locale: Locale(identifier: "es_CO"), table: table)
    static let mexico = Tongue(code: "es", locale: Locale(identifier: "es_MX"), table: table)
    private func inSpanish<T>(_ t: Tongue = colombia, _ body: () throws -> T) rethrows -> T { try Tongue.$others.withValue([t]) { try Tongue.$chosen.withValue(t, operation: body) } }
    private func inEnglish<T>(_ body: () throws -> T) rethrows -> T { try Tongue.$others.withValue([Self.colombia]) { try Tongue.$chosen.withValue(.english, operation: body) } }

    @Test func theTableIsThere() { #expect(Self.table.count > 2000) }

    /// Every gap of the English is filled once in the Spanish, or a number would be missing from a sentence.
    @Test func gapsMatch() {
        for (english, spanish) in Self.table {
            let plain = spanish.ranges(of: "%@").count, named = spanish.matches(of: /%(\d)\$@/).compactMap { Int($0.1) }
            #expect(plain == 0 || named.isEmpty, "\(english)")
            #expect((named.isEmpty ? Array(1...max(plain, 1)).prefix(plain).map { $0 } : named.sorted()) == Array(0..<english.ranges(of: "%@").count).map { $0 + 1 }, "\(english)")
        }
    }

    /// A choice of the format that people see has a word of its own. In a file it stays English.
    @Test func everyChoiceHasAWord() {
        var all = ItemKind.allCases.flatMap { [$0.rawValue, $0.plural] }
        all += Step.Kind.allCases.map(\.rawValue) + Step.Strength.allCases.map(\.rawValue) + Step.Advance.allCases.map(\.rawValue) + Ending.When.allCases.map(\.rawValue)
        all += [Step.Action.swirl, .stir, .tap, .press].map(\.rawValue) + Tasting.Quality.allCases.map(\.rawValue) + Source.Kind.allCases.map(\.rawValue)
        all += Roast.allCases.map(\.rawValue) + Meant.allCases.map(\.rawValue) + Container.Style.allCases.map(\.rawValue) + ["measured", "calculated", "interpreted"]
        all += SharedRecipe.Part.allCases.map(\.rawValue) + ["light", "dark", "brewers", "grinders", "accessories", "servers and cups", "water"]
        for c in all { #expect(Self.table["\(c) (choice)"] != nil, "\(c)") }
    }

    @Test func wordsAndNumbers() {
        inSpanish {
            #expect(tr("pour to \("50")") == "vierte hasta 50")
            #expect(tr("brew", "verb") == "preparar"); #expect(tr("brew") == "preparación")
            #expect(Words.number(15.5) == "15,5"); #expect(Words.flow(5) == "5,0")
            #expect(Step(.handsOn).with { $0.action = .swirl; $0.strength = .gentle }.handsWords == "girar con suavidad")
            #expect([Ending(.pressureOver, 7.5), Ending(.time, 10)].words == "hasta 7,5 bar, o después de 10 segundos")
        }
        inSpanish(Self.mexico) { #expect(Words.number(15.5) == "15.5") }
        inEnglish { #expect(Words.number(15.5) == "15.5"); #expect(tr("pour to \("50")") == "pour to 50") }
    }

    /// "15,5" typed on a Spanish keyboard is 15.5 in the library and in files, and is shown with a comma again.
    @Test func commasInSettings() {
        #expect("15,5".keptSetting == "15.5"); #expect("15,".keptSetting == "15."); #expect("2 turns, 3".keptSetting == "2 turns, 3"); #expect("1,2,3".keptSetting == "1,2,3")
        inSpanish { #expect("15.5".shownSetting == "15,5"); #expect("15.".shownSetting == "15,"); #expect("21 clics".shownSetting == "21 clics") }
        inSpanish(Self.mexico) { #expect("15,5".shownSetting == "15.5") }
        inEnglish { #expect("15,5".shownSetting == "15.5") }
    }

    private func library() -> Parcel {
        var p = Parcel(); p.recipes = Seeds.recipes; p.coffees = Seeds.coffees; p.grinders = Seeds.grinders; p.brewers = Seeds.brewers; p.waters = Seeds.waters; p.accessories = Seeds.accessories
        var b = Brew(); b.started = Date(timeIntervalSince1970: 1_790_000_000); b.recipe = p.recipes[0]; b.dose = 15.5; b.setup.grind = "58.5"; b.tasting = Tasting(); b.tasting?.words = ["dulce"]
        p.brews = [b]
        return p
    }

    /// The same things make the same file, byte for byte, whatever language the app speaks.
    @Test func filesAreTheSameInBothLanguages() throws {
        let mine = inEnglish { library() }, day = Date(timeIntervalSince1970: 1_790_000_000)
        let english = try inEnglish { try Exporter.document(mine, readings: .all, picturesInside: false, on: day) }
        let spanish = try inSpanish { try Exporter.document(mine, readings: .all, picturesInside: false, on: day) }
        #expect(english == spanish)
    }

    @Test func aSpanishFileOpensInEnglishAndBack() throws {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        let mine = inSpanish { library() }
        let file = try inSpanish { try Exporter.json(mine, readings: .all) }
        #expect(mine.recipes[0].name == "tres vertidos claros")
        let plan = inEnglish { Importer.plan(file, into: Parcel()) }
        #expect(plan.entries.allSatisfy { $0.status == .new }, "\(plan.entries.filter { $0.status != .new }.map(\.title))")
        let recipe = try #require(plan.entries.compactMap { $0.item as? Recipe }.first { $0.id == mine.recipes[0].id })
        #expect(recipe.name == "tres vertidos claros"); #expect(recipe.steps == mine.recipes[0].steps)
        let other = inEnglish { library() }
        let back = try inSpanish { Importer.plan(try inEnglish { try Exporter.json(other, readings: .all) }, into: Parcel()) }
        #expect(back.entries.allSatisfy { $0.status == .new })
        _ = day
    }

    /// Nobody gets the app's own recipes twice because of a language.
    @Test func startingRecipesInTwoLanguages() throws {
        let spanish = inSpanish { Seeds.recipes }, english = inEnglish { Seeds.recipes }
        #expect(spanish.map(\.id) == english.map(\.id)); #expect(spanish[0].name != english[0].name)
        inEnglish { #expect(spanish.allSatisfy(Parcel.isUntouched)); #expect(Parcel.retold(spanish).map(\.name) == english.map(\.name)); #expect(Parcel.retold(english).isEmpty) }
        var p = Parcel(); p.recipes = spanish
        let file = try inSpanish { try Exporter.json(p, readings: .none) }
        var mine = Parcel(); mine.recipes = english
        #expect(inEnglish { Importer.plan(file, into: mine) }.entries.allSatisfy { $0.status == .identical })

        // One that somebody changed stays as it is, in the library and when a file comes.
        var changed = spanish; changed[0].temperature = 94
        inEnglish {
            #expect(!Parcel.isUntouched(changed[0])); #expect(Parcel.retold(changed).map(\.id) == [english[1].id])
            var own = Parcel(); own.recipes = changed
            let plan = Importer.plan(file, into: own)
            #expect(plan.entries.first { $0.item?.id == changed[0].id }?.choice == .skip)
        }
        p.recipes = [changed[0]]
        let theirs = try inSpanish { try Exporter.json(p, readings: .none) }
        #expect(inEnglish { Importer.plan(theirs, into: mine) }.entries.first?.choice == .replace)
    }

    @Test func textToReadAndTheTable() {
        inSpanish {
            let p = library(), text = Exporter.markdown(p.brews[0], nil), table = Exporter.csv(p.brews)
            #expect(text.contains("dosis") && text.contains("15,5"), "\(text)")
            #expect(table.hasPrefix("comienzo,cafe,")); #expect(table.contains(",15.5,")); #expect(!table.contains("15,5"))
            let lines = table.split(separator: "\n"); #expect(lines[0].split(separator: ",").count == inEnglish { Exporter.csv(p.brews) }.split(separator: "\n")[0].split(separator: ",").count)
        }
    }

    @Test func anAssistantAnswersInSpanish() {
        let es = inSpanish { AssistantGuide.text(for: .recipe) }, en = inEnglish { AssistantGuide.text(for: .recipe) }
        #expect(es.contains("Respóndeme en español")); #expect(!en.contains("español"))
        // Everything that is the format stays word for word.
        #expect(es.contains(AssistantGuide.rules) && es.components(separatedBy: "## Fields").last == en.components(separatedBy: "## Fields").last)
        #expect(inSpanish { AssistantGuide.document } == inEnglish { AssistantGuide.document })
    }

    @Test func aBagInSpanish() {
        let bag = BagText(["Tostadora del Sur", "El Mirador", "Huila, Colombia", "Variedad: Caturra", "Proceso: Lavado", "1.750 msnm", "Notas de cata: panela, mandarina, cacao", "Tueste medio", "Fecha de tueste: 15 de septiembre de 2026", "Peso neto 340 gramos"].enumerated().map { .init($1, size: $0 == 1 ? 3 : 1) }, today: Day("2026-10-01")!)
        #expect(bag.name == "El Mirador"); #expect(bag.roaster == "Tostadora del Sur"); #expect(bag.country == "Colombia"); #expect(bag.region == "Huila")
        #expect(bag.variety == "Caturra"); #expect(bag.process == "lavado"); #expect(bag.altitude == Span(1750, 1750)); #expect(bag.notes == ["panela", "mandarina", "cacao"])
        #expect(bag.roast == .medium); #expect(bag.roasted == Day("2026-09-15")); #expect(bag.grams == 340); #expect(bag.rest.isEmpty, "\(bag.rest)")
        #expect(BagText([.init("Tostión media")]).roast == .medium); #expect(BagText([.init("tostado medio oscuro")]).roast == .mediumDark); #expect(BagText([.init("Tueste: claro")]).roast == .light)
        #expect(BagText([.init("descafeinado")]).decaf); #expect(BagText([.init("tueste para filtro")]).meant == .filter); #expect(BagText([.init("para espresso y filtro")]).meant == .both)
        #expect(BagText([.init("caturra lavado")]).process == "lavado"); #expect(BagText([.init("1900 m s. n. m.")]).altitude == Span(1900, 1900))
    }
}

private extension Step { func with(_ change: (inout Step) -> Void) -> Step { var s = self; change(&s); return s } }
