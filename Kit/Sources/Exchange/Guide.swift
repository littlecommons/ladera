import Foundation
import Model

/// What an assistant needs to know to write a file this app can read. Made from the same description that checks the files.
public enum AssistantGuide {
    public enum Task: String, CaseIterable, Sendable, Identifiable {
        case anything, recipe, revision, variation, coffee
        public var id: String { rawValue }
        var request: String {
            switch self {
            case .anything: tr("Help me with my coffee. When I ask for something the app can store, answer with a file in the format below.")
            case .recipe: tr("Write a brew recipe for me as a file in the format below. Ask me about my coffee and equipment first if you don't know them.")
            case .revision: tr("Look at the recipe and brews below. Suggest a better version of the recipe, changing as little as you can, and explain why in “changes”. Send the COMPLETE new recipe, not only what changed. Give it a new “id”, add 1 to “version”, and set “parent” to the id and name of the recipe it comes from.")
            case .variation: tr("Change one of my recipes a little, for one coffee or one day, without making another recipe of it. Answer with a file in the format below that holds a variation: name the recipe in “base” exactly as I call it, and write only what differs. If you can't tell which recipe I mean, ask me first.")
            case .coffee: tr("Turn what I send you about a coffee (text or a picture of the bag) into a file in the format below. Leave out everything the bag doesn't say.")
            }
        }
        var kinds: [ItemKind] {
            switch self { case .anything: ItemKind.allCases.filter { $0 != .brew && $0 != .device }; case .recipe: [.recipe, .variation]; case .revision: [.recipe]; case .variation: [.variation]; case .coffee: [.coffee] }
        }
    }

    static let rules = """
    ## Rules

    1. Answer with one JSON code block holding one object. No comments inside it, no “...”, nothing left for me to fill in.
    2. It starts with "format": "\(Format.name)" and "version": \(Format.version). Then come lists: coffees, recipes, variations, grinders, brewers, accessories, vessels, waters, collections. Use only the ones you need.
    3. Numbers are plain numbers without units: 15, not "15 g". Units are always grams, seconds, °C, bar, g/s, cm, rpm, mg/L.
    4. A step's "target" is the TOTAL on the scale when the step is done, not what that step adds. In a 240 g pour-over with three pours it could be 50, 150, 240.
    5. In pour-over, weight is water poured. In espresso, weight is beverage in the cup.
    6. Swirls and stirs are steps of their own, kind "handsOn", with a "duration" of 5 to 10 seconds, placed after a pour. Nobody can pour during them. The app goes from step to step by itself, so every step needs something that ends it: a "target", a "duration", or "advance". A stage that waits for a pressure, a weight or the first drip can say in "longest" after how many seconds it goes on all the same. When a stage needs more than that, such as “until it falls under 4 bar, or at 30 g”, give it "until": one to three endings, the main one first, and the first that comes true ends the stage. Always add a "time" when the main one is a pressure or the first drops. Flow is flow into the cup; flow into the puck and volume don't exist here. A wait between pours goes by the recipe's clock. When its length has to count from the end of the pour, as when coffee soaks, give it "until": [{"when": "time", "value": 40}]. When the person should watch the bed and pour when they see it, [{"when": "pour"}, {"when": "time", "value": 32}], with what to look for in the "note". The scale can't see whether the bed has drained, so never promise that.
    7. “water” is what is poured over the coffee, and the pours add up to it. Ice in the server goes in “ice”, and water put into the finished coffee in “addedWater”. The ratio counts all three. Opening or closing a valve is a "handsOn" step with "action": "openValve" or "closeValve". A pour with cooler or hotter water than the rest says so in its own "temperature".
    8. Leave out what you don't know. Never invent tasting notes, dates, minerals, grind settings or results.
    9. Set "source": {"kind": "ai", "credit": "your name"}. Leave out "validated": only the person can say a recipe works.
    10. "id" can be any short text you make up, such as "recipe-1". To point to something I already have, copy its id and name exactly.
    11. A grind setting only means something for one grinder with one burr set. Always name both.
    12. When I want one of my recipes with small changes, for a coffee or a day of a calendar, write a variation and not another recipe. “base” names my recipe. Everything you leave out stays as the recipe has it. If you aren't sure which recipe I mean, ask.
    13. What only makes sense on one machine, such as "turn it up to three lights", goes in “machineNotes”, or in the “machineNote” of the step it belongs to. The app hides both on any other machine. “instructions” and “note” are for what holds everywhere. Always write the real temperature in “temperature” too. The basket, a paper under or on top of the coffee and a screen on top go in “setup.accessories”, with their size in mm. Most recipes need none of this.
    """

    static let example = """
    ```json
    {
      "format": "\(Format.name)",
      "version": \(Format.version),
      "recipes": [
        {
          "id": "recipe-1",
          "name": "three pours for a washed Ethiopian",
          "method": "pourOver",
          "dose": 15,
          "water": 240,
          "temperature": 94,
          "time": { "low": 150, "high": 190 },
          "setup": {
            "brewer": { "name": "Hario V60" },
            "grinder": { "name": "DF83V, SSP MP" },
            "burrs": "SSP MP",
            "grind": "58"
          },
          "source": { "kind": "ai", "credit": "the assistant's name" },
          "intent": "clear and floral, with a light body",
          "steps": [
            { "kind": "pour", "name": "bloom", "start": 0, "duration": 10, "target": 50, "flow": { "target": 5 }, "height": { "low": 3, "high": 4 }, "style": "small circles" },
            { "kind": "handsOn", "action": "swirl", "strength": "gentle", "start": 10, "duration": 5 },
            { "kind": "wait", "start": 15, "duration": 25 },
            { "kind": "pour", "name": "second pour", "start": 40, "duration": 20, "target": 150, "flow": { "target": 5, "range": { "low": 4, "high": 6 } } },
            { "kind": "wait", "start": 60, "duration": 10 },
            { "kind": "pour", "name": "last pour", "start": 70, "duration": 18, "target": 240, "flow": { "target": 5 } },
            { "kind": "drawdown", "start": 88 }
          ]
        }
      ]
    }
    ```
    """

    static let espressoExample = """
    An espresso recipe uses "stage" steps:

    ```json
    {
      "name": "slow ramp", "method": "espresso", "dose": 18, "yield": 45, "temperature": 93,
      "setup": {
        "brewer": { "name": "Flair 58 Plus 2" },
        "accessories": [
          { "name": "step-down basket", "use": "basket", "diameter": 58, "innerDiameter": 49 },
          { "name": "49 mm paper filter", "use": "paperFilter", "diameter": 49, "place": "under" },
          { "name": "honeycomb screen", "use": "puckScreen", "diameter": 58, "place": "top" }
        ]
      },
      "machineNotes": ["turn it up to three lights"],
      "steps": [
        { "kind": "stage", "name": "fill", "duration": 8, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }] }, "until": [{ "when": "firstDrip" }, { "when": "time", "value": 15 }] },
        { "kind": "stage", "name": "press", "duration": 6, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }, { "at": 6, "value": 8 }], "tolerance": 0.5 } },
        { "kind": "stage", "name": "ease off", "target": 45, "advance": "weight", "pressure": { "along": "yield", "points": [{ "at": 10, "value": 8 }, { "at": 45, "value": 4 }] } }
      ]
    }
    ```
    """

    static let variationExample = """
    A variation keeps only what differs from a recipe I already have:

    ```json
    {
      "format": "\(Format.name)",
      "version": \(Format.version),
      "variations": [
        {
          "base": { "name": "calendar pour" },
          "number": 4,
          "coffee": { "name": "Example Lot 4" },
          "temperature": 96,
          "setup": { "grind": "56" },
          "steps": [ { "step": "3", "duration": 35 } ],
          "source": { "kind": "ai", "credit": "the assistant's name" },
          "notes": "hotter and a longer bloom, because it is a light roast"
        }
      ]
    }
    ```
    """

    /// Text to paste to any assistant, with the person's own items after it when they chose some.
    /// The names of the equipment go along, so the answer uses the same ones and asks a machine only for what it can do.
    public static func text(for task: Task, about file: Data? = nil, with library: Parcel? = nil) -> String {
        // The rules, fields and choices are words of the format, so they stay as they are in every language.
        let tongue = Tongue.isSpanish ? "Respóndeme en español. En el archivo, los nombres de los campos y sus opciones quedan en inglés, como aparecen abajo; los textos, como nombres y notas, van en español.\n\n" : ""
        var t = task.request + "\n\n" + tongue + rules + "\n\n## Example\n\n" + (task == .variation ? variationExample : example)
        if task != .coffee, task != .variation { t += "\n\n" + espressoExample }
        if task == .anything || task == .recipe { t += "\n\n" + variationExample }
        t += "\n\n## Fields\n\nA star means it is required.\n"
        for kind in task.kinds { t += "\n### \(kind.plural)\n\n" + outline(Format.fields(of: kind), 0) }
        if task != .coffee, let lines = library.map(equipment), !lines.isEmpty {
            t += "\n## My equipment\n\nUse these names exactly. A machine can only do what is said here.\n\n" + lines.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }
        if let file, let text = String(data: file, encoding: .utf8) { t += "\n## What I have\n\n```json\n\(text)\n```\n" }
        return t
    }

    /// One line for each thing that isn't archived.
    public static func equipment(_ p: Parcel) -> [String] {
        func machine(_ b: Brewer) -> String {
            guard let a = b.abilities else { return "espresso machine" }
            func span(_ s: Span?, _ unit: String) -> String { s.map { $0.low == $0.high ? " \(Checker.tidy($0.low)) \(unit)" : " \(Checker.tidy($0.low)) to \(Checker.tidy($0.high)) \(unit)" } ?? "" }
            let can = [a.setsTemperature && !b.takesKettle ? "temperature" + span(a.temperature, "°C") : nil, a.setsPressure ? "pressure" + span(a.pressure, "bar") : nil, a.setsFlow ? "flow" : nil, a.setsPreinfusion ? "pre-infusion" + span(a.preinfusion, "s") : nil].compactMap(\.self)
            return "espresso machine" + (a.isLever ? ", lever" : "") + (can.isEmpty ? ", nothing can be set" : ", can set " + can.joined(separator: ", ")) + (a.most.map { ", at most \(Checker.tidy($0)) ml in a shot" } ?? "")
                + (b.heatLevels.isEmpty ? "" : ", heats in steps: " + b.heatLevels.map { "\($0.name) about \(Checker.tidy($0.celsius)) °C" }.joined(separator: ", ")) + (b.takesKettle ? ", its water comes from a kettle" : "")
        }
        return p.brewers.filter { !$0.isArchived }.map { "\($0.name) (\($0.isMachine ? machine($0) : "brewer" + ($0.drains.flatMap { [.valve: ", opens and closes", .onCup: ", holds water until it stands on a cup", .plunger: ", pressed with a plunger"][$0] } ?? "") + ($0.room.map { ", holds \(Words.number($0, 0)) g while closed" } ?? "")))" }
            + p.grinders.filter { !$0.isArchived }.map { "\($0.name) (grinder\($0.burrs.map { ", burrs \($0)" } ?? ""))" }
            + p.accessories.filter { !$0.isArchived && $0.isForBrewing }.map { a in "\(a.name) (\([.slowFeeder: "slow feeder", .puckScreen: "puck screen", .paperFilter: "paper filter"][a.use] ?? a.use.rawValue)\(a.sizeWords.map { ", \($0)" } ?? "")\(a.doses.map { ", for \(Checker.tidy($0.low)) to \(Checker.tidy($0.high)) g" } ?? "")\(a.setting.map { ", usually at \($0)" } ?? ""))" }
    }

    static func outline(_ fields: [Field], _ depth: Int) -> String {
        let pad = String(repeating: "  ", count: depth)
        return fields.filter { !["created", "updated", "archived", "analysis"].contains($0.key) && !$0.isOld }.map { f in
            var line = "\(pad)- `\(f.key)`\(f.required ? "*" : ""): \(name(f.shape))"
            if !f.note.isEmpty { line += ". \(f.note)" }
            line += "\n"
            if let inner = inside(f.shape) {
                // Links and spans are simple enough for one line.
                if inner.allSatisfy({ inside($0.shape) == nil && $0.note.count < 40 }), inner.count <= 3 { return line.dropLast() + " { " + inner.map { "\($0.key)\($0.required ? "*" : ""): \(name($0.shape))" }.joined(separator: ", ") + " }\n" }
                line += outline(inner, depth + 1)
            }
            return line
        }.joined()
    }

    private static func inside(_ s: Shape) -> [Field]? { switch s { case .group(let f): f; case .list(let i): inside(i); default: nil } }

    static func name(_ s: Shape) -> String {
        switch s {
        case .text: "text"
        case .number(let r, let unit): "number" + (unit.map { " in \($0)" } ?? "") + (r.map { ", \(Checker.tidy($0.lowerBound)) to \(Checker.tidy($0.upperBound))" } ?? "")
        case .whole: "whole number"
        case .flag: "true or false"
        case .day: "day, 2026-12-29"
        case .moment: "moment, 2026-12-29T18:30:00Z"
        case .id: "id"
        case .choice(let all): "one of " + all.map { "`\($0)`" }.joined(separator: ", ")
        case .list(let inner): "list of " + (inside(inner) != nil ? "groups" : name(inner))
        case .group: "group"
        }
    }

    /// docs/file-format.md. A test keeps the file in step with this.
    public static var document: String {
        """
        # File format, version \(Format.version)

        Everything the app keeps can leave it and come back: coffees, recipes, variations of recipes, brews, grinders, brewers and espresso machines, accessories, vessels, waters, collections and devices, one at a time, several, or all of it. This page is made from the same description the app checks files with (`Kit/Sources/Exchange/Schema.swift`). The JSON Schema is in [`file-format.schema.json`](file-format.schema.json).

        ## The two kinds of file

        - **`.json`**: everything but the pictures. Easy to paste into an assistant. If items had pictures, `picturesLeftOut` says how many.
        - **`.zip`**: the same JSON as `export.json`, and each picture as `pictures/<id>.jpg`, or `.png` when its background is see-through. An item's `pictures` list names its files. Pictures are at most 2048 pixels on the long side (4096 for a panorama), and carry no place or camera data. They are whole: `frame` says which square of one is shown, and nothing outside it is cut away.

        When importing, a picture may also be inside the JSON, as base64 in `data`.

        ## The outside

        ```json
        { "format": "\(Format.name)", "version": \(Format.version), "exported": "2026-12-29T18:30:00Z", "conventions": { }, "recipes": [ ] }
        ```

        `format` and `version` are required in a file others will read. `conventions` explains the units and how numbers were made, and is ignored when importing.

        ## How the app reads a file

        - Text around the JSON, code fences, curly quotes, comments and commas too many are tolerated, and the app says so.
        - `"15 g"` is read as 15 when the unit is the right one. `"200 °F"` is refused, never converted in silence.
        - `roaster_notes` is read as `roasterNotes`. Fields it doesn't know are left out and listed.
        - A missing or misspelled value is never guessed. An item with a problem isn't imported, and the others still can be.
        - `id` may be any text. Links between items by `id` or by exact `name` are joined up.
        - A preview always comes first. An item that is already there and differs is kept twice unless you choose to replace yours or skip it. The whole import can be undone.
        - A file from a newer version of the format is refused with a message.
        - `validated` is turned off for recipes written by an assistant.

        ## Brews and measurements

        - `recording.weight` holds grams exactly as the scale sent them. `offsets` turn them into water or beverage: from time `at` on, subtract `value`.
        - `excluded` are stretches when someone held the dripper. The readings are there, and no calculation uses them.
        - `analysis` is only for reading. Each figure says whether it is measured, calculated or interpreted, and how.
        - An export made for an assistant has one point a second in `analysis.curve` instead of `recording`, and says so in `conventions.readings`. Importing it doesn't touch a recording you already have.
        - `simulated: true` means no coffee was made.

        ## Changes between versions

        Version 1 was the first. The app still reads its files, and a later version always will.

        Version 2 added variations, accessories, vessels with their empty weight, what an espresso machine can do, roast color, the target ratio of a brew without a recipe, and how the coffee in the cup and its strength were measured. A grinder's `slowFeeder` and a brewer's `accessories` from version 1 become accessories when they are read. An app that only knows version 1 refuses these files with a message and changes nothing.

        ## Variations

        - A variation belongs to a recipe, its `base`, and holds only what differs. The recipe's other values hold for it too, also when the recipe is corrected later.
        - `water` or `yield` alone change every pour in proportion. `steps` then changes single steps on top of that.
        - A step whose `duration` changes moves the steps after it, unless they say their own `start`.
        - When `base` names no recipe, or several, the app asks which one it is before anything can be saved.
        - A brew made with one holds the whole recipe as it was followed, so later changes never reach it.

        \(rules)

        ## Example

        \(example)

        \(espressoExample)

        \(variationExample)

        ## Fields

        A star means it is required.

        """ + ItemKind.allCases.map { "\n### \($0.plural)\n\n" + outline(Format.fields(of: $0), 0) }.joined()
    }
}
