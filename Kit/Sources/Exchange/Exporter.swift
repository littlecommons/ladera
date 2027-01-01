import Brewing
import Foundation
import Model

public enum Exporter {
    public enum Readings: String, CaseIterable, Sendable {
        /// Every reading, for keeping a complete copy.
        case all
        /// One a second inside the analysis, small enough to paste to an assistant.
        case summary
        case none
    }

    public struct File: Sendable { public var name: String; public var data: Data }

    /// The JSON on its own. Pictures can't be in it, so it says how many were left out.
    public static func json(_ parcel: Parcel, readings: Readings = .all, on date: Date = .now) throws -> Data {
        try document(parcel, readings: readings, picturesInside: false, on: date).data(pretty: true)
    }

    /// A zip with export.json and the pictures.
    /// - Parameter links: the links of the person and their secret keys. Only for a complete copy that stays with them.
    public static func zip(_ parcel: Parcel, readings: Readings = .all, links: [MyLink] = [], on date: Date = .now) throws -> Data {
        var top = try document(parcel, readings: readings, picturesInside: true, on: date)
        if !links.isEmpty { top[MyLink.field] = try MyLink.json(links) }
        var files = [(name: "export.json", data: try top.data(pretty: true))]
        for id in Set(parcel.pictureIDs).sorted(by: { $0.uuidString < $1.uuidString }) { if let data = parcel.pictures[id] { files.append((path(id, data), data)) } }
        return try Zip.make(files)
    }

    static func path(_ id: UUID, _ data: Data) -> String { "pictures/\(id.uuidString.lowercased()).\(Pictures.ending(data))" }

    static func document(_ parcel: Parcel, readings: Readings, picturesInside: Bool, on date: Date) throws -> JSONValue {
        // A file is the same whatever language its owner speaks.
        try Tongue.$chosen.withValue(.english) { try filled(parcel, readings: readings, picturesInside: picturesInside, on: date) }
    }

    private static func filled(_ parcel: Parcel, readings: Readings, picturesInside: Bool, on date: Date) throws -> JSONValue {
        var top: [String: JSONValue] = ["format": .string(Format.name), "version": .number(Double(Format.version)), "exported": .string(JSON.string(date)), "conventions": conventions(readings)]
        var missing = 0
        for kind in ItemKind.allCases where !parcel[kind].isEmpty {
            top[kind.plural] = .array(try parcel[kind].map { item in
                var value = try Parcel.json(item)
                if let pictures = value["pictures"]?.list {
                    value["pictures"] = .array(pictures.map { p in
                        guard let id = p["id"]?.text.flatMap(UUID.init(uuidString:)) else { return p }
                        var p = p
                        if picturesInside, let data = parcel.pictures[id] { p["file"] = .string(path(id, data)) } else { missing += 1 }
                        return p
                    })
                }
                if let brew = item as? Brew, readings != .none, let recording = parcel.recordings[brew.id], !(recording.weight.isEmpty && recording.pressure.isEmpty) {
                    if readings == .all { value["recording"] = try JSONValue(data: JSON.encoder().encode(recording)) }
                    value["analysis"] = try analysis(brew, recording, curve: readings == .summary)
                }
                return value
            })
        }
        if missing > 0 { top["picturesLeftOut"] = .number(Double(missing)) }
        return .object(top)
    }

    private static func conventions(_ readings: Readings) -> JSONValue {
        var o: [String: JSONValue] = [
            "units": .string("grams, seconds, °C, bar, g/s, cm, rpm. days are 2026-12-29, moments are ISO 8601"),
            "weight": .string("pour-over: water poured onto the coffee. espresso: beverage in the cup. never both"),
            "flow": .string("pour-over: water leaving the kettle. espresso: beverage reaching the cup, not flow into the puck"),
            "time": .string("seconds since the first water or first pressure"),
            "natures": .string("measured: read from a device or typed by the person. calculated: arithmetic on measurements. interpreted: rests on a rule, given in how"),
        ]
        switch readings {
        case .all: o["readings"] = .string("complete and raw, as the devices sent them. subtract offsets to get water or beverage")
        case .summary: o["readings"] = .string("thinned to one a second in analysis.curve. the full recording was left out of this file")
        case .none: o["readings"] = .string("left out of this file")
        }
        return .object(o)
    }

    static func round(_ v: Double, _ digits: Int = 2) -> Double { let p = pow(10, Double(digits)); return (v * p).rounded() / p }

    private static func analysis(_ brew: Brew, _ recording: Recording, curve: Bool) throws -> JSONValue {
        let a = Analysis(brew: brew, recording: recording)
        func n(_ v: Double?) -> JSONValue? { v.map { .number(round($0)) } }
        func object(_ pairs: [(String, JSONValue?)]) -> JSONValue { .object(Dictionary(uniqueKeysWithValues: pairs.compactMap { k, v in v.map { (k, $0) } })) }
        var out: [String: JSONValue] = [
            "metrics": .array(a.metrics.map { m in object([("name", .string(m.name)), ("value", n(m.value)), ("unit", m.unit.isEmpty ? nil : .string(m.unit)), ("nature", .string(m.nature.rawValue)), ("how", .string(m.how)), ("planned", n(m.planned))]) }),
        ]
        if !a.pours.isEmpty {
            out["pours"] = .array(a.pours.map { p in object([("from", n(p.from)), ("to", n(p.to)), ("added", n(p.added)), ("total", n(p.total)), ("averageFlow", n(p.averageFlow)), ("highestFlow", n(p.peakFlow)), ("flowVariation", n(p.flowVariation)), ("plannedTotal", n(p.plannedTotal)), ("plannedStart", n(p.plannedStart)), ("plannedFlow", n(p.plannedFlow)), ("secondsSinceLastPour", n(p.pause))]) })
            out["pourRule"] = .string(brew.pours == nil ? "found by the app: at least \(Analysis.Rule.pourFlow) g/s for \(Analysis.Rule.pourLength) s and \(Analysis.Rule.pourGrams) g" : "corrected by the person")
        }
        if !a.stages.isEmpty {
            out["stages"] = .array(a.stages.map { s in object([("step", .number(Double(s.id + 1))), ("name", s.name.map { .string($0) }), ("from", n(s.from)), ("to", n(s.to)), ("beverageGained", n(s.gained)), ("beverageTotal", n(s.total)), ("averagePressure", n(s.averagePressure)), ("highestPressure", n(s.highestPressure)), ("averageFlow", n(s.averageFlow)), ("distanceFromTargetPressure", n(s.pressureError)), ("distanceFromTargetFlow", n(s.flowError)), ("plannedSeconds", n(s.plannedDuration)), ("plannedTotal", n(s.plannedTotal))]) })
        }
        if curve {
            var points: [JSONValue] = [], next = 0.0, p = 0
            let pressure = recording.steadyPressure
            for c in a.curve where c.grams != nil && c.t >= next {
                while p + 1 < pressure.count, pressure[p + 1].t <= c.t { p += 1 }
                let bar = pressure.indices.contains(p) && abs(pressure[p].t - c.t) < 1 ? pressure[p].bar : nil
                points.append(object([("t", .number(round(c.t, 1))), ("grams", c.grams.map { .number(round($0, 1)) }), ("flow", c.flow.map { .number(round($0)) }), ("bar", n(bar)),
                                      ("targetBar", n(Analysis.pressureTarget(at: c.t, brew: brew, grams: c.grams)))]))
                next = c.t.rounded(.down) + 1
            }
            out["curve"] = .array(points)
        }
        return .object(out)
    }

    // MARK: Tables

    static func cell(_ s: String) -> String { s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacing("\"", with: "\"\"") + "\"" : s }
    private static func number(_ v: Double?, _ digits: Int = 3) -> String { v.map { Checker.tidy(round($0, digits)) } ?? "" }

    /// Every reading of one brew. `counted` says whether it took part in the analysis.
    public static func csv(_ brew: Brew, _ recording: Recording) -> String {
        let flows = Dictionary(Analysis.curve(recording, excluded: brew.excluded, shot: brew.method.weighsBeverage).compactMap { p in p.flow.map { (p.t, $0) } }, uniquingKeysWith: { a, _ in a })
        let touches = recording.weightTouches(excluded: brew.excluded, shot: brew.method.weighsBeverage).map { Exclusion(from: $0.from, to: $0.to, reason: .bump) }, steady = Set(recording.steadyPressure.map(\.t))
        var rows: [(t: Double, text: String)] = recording.weight.map { r in
            let out = (brew.excluded + touches).first { r.t >= $0.from && r.t < $0.to }
            return (r.t, "\(number(r.t)),\(number(r.grams)),\(number(r.grams - recording.offset(at: r.t))),\(number(flows[r.t])),\(number(r.flow)),,\(out == nil ? tr("yes") : tr("no")),\(out?.reason.rawValue ?? "")")
        }
        rows += recording.pressure.map { p in (p.t, "\(number(p.t)),,,,,\(number(p.bar)),\(steady.contains(p.t) ? tr("yes") + "," : tr("no") + ",bump")") }
        let what = brew.method.weighsBeverage ? tr("beverage") : tr("water")
        return tr("seconds,raw_grams,\(what)_grams,flow_g_per_s_calculated,flow_g_per_s_from_scale,pressure_bar,counted,left_out_because") + "\n" + rows.sorted { $0.t < $1.t }.map(\.text).joined(separator: "\n") + "\n"
    }

    /// One row for each brew.
    public static func csv(_ brews: [Brew]) -> String { Tongue.$chosen.withValue(Tongue.now.withPoints) { rows(brews) } }

    private static func rows(_ brews: [Brew]) -> String {
        var lines = [tr("started,coffee,roaster,recipe,recipe_version,method,dose_g,temperature_c,grinder,burrs,grind,rpm,slow_feeding,brewer,water_profile,water_or_beverage_g,ratio,time_s,days_since_roast,days_frozen,tds_percent,extraction_percent,enjoyment,tasting_words,notes,simulated,method_name,variation,changed,target_ratio,coffee_in_cup_g,tds_meter,also_used,preinfusion_s,pressure_set_bar,ice_g,water_added_after_g,shot_time_s")]
        for b in brews {
            let fields: [String] = [JSON.string(b.started), b.coffee?.name ?? "", b.coffee?.roaster ?? "", b.recipe?.name ?? "", b.recipe.map { "\($0.version)" } ?? "", b.method.rawValue, number(b.dose), number(b.temperature),
                                    b.grinder?.name ?? b.setup.grinder?.name ?? "", b.grinder?.burrs ?? b.setup.burrs ?? "", b.setup.grind ?? "", number(b.setup.speed, 0), feeding(b.setup.slowFeeding) ?? tr("no"), b.brewer?.name ?? b.setup.brewer?.name ?? "", b.water?.name ?? b.setup.water?.name ?? "", number(b.finalWeight), number(b.ratio, 2), number(b.duration, 1), b.coffee?.daysSinceRoast.map(String.init) ?? "", b.coffee?.daysFrozen.map(String.init) ?? "",
                                    number(b.tds), number(b.extraction, 2), number(b.tasting?.enjoyment), b.tasting?.words.joined(separator: "; ") ?? "", b.notes ?? "", b.simulated ? tr("yes") : tr("no"), b.brewKind.words,
                                    b.variation?.name ?? "", b.differences.map(\.short).joined(separator: "; "), number(b.targetRatio, 2), number(b.method.weighsBeverage ? b.beverage ?? b.finalWeight : b.beverage), b.tdsMeter?.name ?? "", b.setup.accessories.map(\.words).joined(separator: "; "), number(b.setup.preinfusion, 1), number(b.setup.pressure, 1), number(b.ice?.grams), number(b.addedWater?.grams), number(b.shotTime, 1)]
            lines.append(fields.map(cell).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Words

    public static func clock(_ s: Double) -> String { let t = Int(s.rounded()); return "\(t / 60):\(t % 60 < 10 ? "0" : "")\(t % 60)" }
    private static func short(_ v: Double, _ digits: Int = 1) -> String { Words.number(v, digits) }

    private static func feeding(_ f: SlowFeeding?) -> String? {
        f.map { f in let t = [f.feeder, f.setting?.shownSetting, f.rate.map { "\(short($0, 2)) g/s, \(f.rateIsMeasured ? tr("measured") : tr("estimated"))" }].compactMap { $0 }.joined(separator: ", "); return t.isEmpty ? tr("yes") : t }
    }

    /// A recipe a person can read and follow without the app.
    public static func markdown(_ r: Recipe) -> String {
        var t = "# \(r.name)\n\n"
        func line(_ name: String, _ value: String?) { if let value, !value.isEmpty { t += "- \(name): \(value)\n" } }
        line(tr("coffee"), r.coffee?.name); line(tr("dose"), "\(short(r.dose)) g"); line(tr("water"), r.water.map { "\(short($0)) g" }); line(tr("ice in the server"), r.ice.map { "\(short($0)) g" }); line(tr("water to add afterwards"), r.addedWater.map { "\(short($0)) g" }); line(tr("in the cup"), r.yield.map { "\(short($0)) g" }); line(tr("ratio"), r.ratio.map { "1:\(short($0))" + (r.besides > 0 ? r.pouredRatio.map { tr(" with all the water, 1:\(short($0)) through the coffee") } ?? "" : "") })
        line(tr("temperature"), r.temperature.map { "\(short($0)) °C" }); line(tr("time"), r.time.map { tr("\(clock($0.low)) to \(clock($0.high))") }); line(tr("brewer"), r.setup.brewer?.name); line(tr("filter"), r.setup.filter); line(tr("grinder"), r.setup.grinder?.name); line(tr("burrs"), r.setup.burrs)
        line(tr("grind"), r.setup.grind?.shownSetting); line(tr("speed"), r.setup.speed.map { "\(short($0)) rpm" }); line(tr("slow feeding"), feeding(r.setup.slowFeeding)); line(tr("water profile"), r.setup.water?.name)
        line(tr("pre-infusion"), r.setup.preinfusion.map { "\(short($0)) s" }); line(tr("pressure"), r.setup.pressure.map { "\(short($0)) bar" }); line(tr("heat"), r.setup.heatLevel); for row in r.setup.accessoryRows { line(row.name, row.value) }
        line(tr("source"), [tr(choice: r.source.kind.rawValue), r.source.credit, r.source.link].compactMap { $0 }.joined(separator: ", ")); line(tr("version"), "\(r.version)" + (r.parent.map { tr(", from \($0.name)") } ?? "")); line(tr("what changed"), r.changes)
        if let i = r.intent { t += "\n\(i)\n" }
        if !r.machineNotes.isEmpty { t += tr("\n## get ready\(r.madeOn.map { tr(", on the \($0.name)") } ?? "")\n\n") + r.machineNotes.map { "- \($0)\n" }.joined() }
        if !r.steps.isEmpty { t += tr("\n## steps\n\n") }
        for p in r.plan() {
            let s = p.step
            var parts = [s.kind == .handsOn ? s.handsWords : s.name ?? tr(choice: s.kind.rawValue)]
            if s.kind != .stage, let g = s.target { parts.append(tr("to \(short(g)) g")) }
            if let f = s.flow { parts.append(tr("at \(short(f.target)) g/s")) }
            if let t = s.temperature { parts.append(tr("with water at \(short(t)) °C")) }
            if let c = s.pressure { parts.append(c.points.map { "\(short($0.value)) bar" }.joined(separator: " → ") + (c.along == .yield ? tr(" by weight in the cup") : "")) }
            if s.kind == .stage || !s.until.isEmpty { parts.append(p.ending) }
            else if let d = s.duration, s.kind != .pour { parts.append("\(short(d)) s") }
            if s.kind != .stage, let d = s.longest { parts.append(tr("at the latest after \(short(d)) s")) }
            if let h = s.height { parts.append(tr("\(short(h.low))–\(short(h.high)) cm high")) }
            for extra in [s.style, s.lever, s.note, s.machineNote.map { tr("on the \(r.madeOn?.name ?? tr("machine it was made for")): \($0)") }] { if let extra { parts.append(extra) } }
            t += "\(p.knowsStart ? clock(p.start) : tr("then")) · \(parts.joined(separator: ", "))  \n"
        }
        if let i = r.instructions { t += "\n\(i)\n" }
        return t
    }

    /// A variation in words: what it changes, and then the whole recipe with the changes in it.
    public static func markdown(_ v: Variation, of r: Recipe) -> String {
        var whole = r.with(v); whole.name = "\(r.name), \(v.title)"; whole.changes = nil
        let changes = r.changes(to: r.with(v))
        return tr("\(v.title), a variation of \(r.name)\n") + (changes.isEmpty ? tr("\nit changes nothing.\n") : "\n" + changes.map { "- \($0.name): \($0.to ?? tr("none"))" + ($0.from.map { tr(", instead of \($0)") } ?? "") }.joined(separator: "\n") + "\n") + (v.notes.map { "\n\($0)\n" } ?? "") + "\n" + markdown(whole)
    }

    /// A brew in words: what was planned, what happened and how it tasted.
    public static func markdown(_ b: Brew, _ recording: Recording?) -> String {
        var t = "# \(b.title)\n\n"
        if b.simulated { t += tr("**simulated. no coffee was made.**\n\n") }
        func line(_ name: String, _ value: String?) { if let value, !value.isEmpty { t += "- \(name): \(value)\n" } }
        line(tr("brewed"), b.started.formatted(date: .long, time: .shortened)); line(tr("roaster"), b.coffee?.roaster)
        line(tr("roasted"), b.coffee?.roasted.map { "\($0)" + (b.coffee?.daysSinceRoast.map { tr(", \($0) days before") } ?? "") + (b.coffee?.daysFrozen.map { $0 > 0 ? tr(", \($0) of them frozen") : "" } ?? "") })
        line(tr("recipe"), b.recipe.map { tr("\($0.name), version \($0.version)") + (b.variation.map { tr(", variation \($0.name)") } ?? "") }); line(tr("changed"), b.differences.map(\.short).joined(separator: ", ")); line(tr("ratio aimed for"), b.targetRatio.map { "1:\(short($0))" }); line(tr("dose"), b.dose.map { "\(short($0)) g" }); line(tr("temperature"), b.temperature.map { "\(short($0)) °C" })
        line(tr("grinder"), b.grinder?.name ?? b.setup.grinder?.name); line(tr("burrs"), b.grinder?.burrs ?? b.setup.burrs); line(tr("grind"), b.setup.grind?.shownSetting); line(tr("speed"), b.setup.speed.map { "\(short($0)) rpm" }); line(tr("slow feeding"), feeding(b.setup.slowFeeding)); line(tr("filter"), b.setup.filter); line(tr("brewer"), b.brewer?.name ?? b.setup.brewer?.name); line(tr("water profile"), b.water?.name ?? b.setup.water?.name)
        line(tr("pre-infusion"), b.setup.preinfusion.map { "\(short($0)) s" }); line(tr("pressure set"), b.setup.pressure.map { "\(short($0)) bar" }); line(tr("heat"), b.setup.heatLevel); for row in b.setup.accessoryRows { line(row.name, row.value) }; line(tr("strength measured with"), b.tdsMeter?.name)
        let a = Analysis(brew: b, recording: recording ?? Recording())
        if !a.metrics.isEmpty {
            t += tr("\n| | value | planned | |\n|---|---|---|---|\n")
            for m in a.metrics { let isTime = m.unit == "s" && m.value >= 60; func say(_ v: Double) -> String { isTime ? clock(v) : "\(short(v))\(m.unit.isEmpty ? "" : " \(m.unit)")" }; t += "| \(m.name) | \(say(m.value)) | \(m.planned.map(say) ?? "") | \(tr(choice: m.nature.rawValue)) |\n" }
        }
        if !a.pours.isEmpty { t += tr("\n## pours\n\n") + a.pours.enumerated().map { i, p in tr("\(i + 1). \(clock(p.from - b.from)) to \(clock(p.to - b.from)), \(short(p.added)) g at \(short(p.averageFlow)) g/s") }.joined(separator: "\n") + "\n" }
        if !a.stages.isEmpty { t += tr("\n## stages\n\n") + a.stages.map { s in tr("\(s.id + 1). \(s.name ?? tr("stage")), \(clock(s.from - b.from)) to \(clock(s.to - b.from))") + (s.averagePressure.map { tr(", \(short($0)) bar on average") } ?? "") + (s.gained.map { tr(", \(short($0)) g into the cup") } ?? "") + (s.why.map { ". \($0)" } ?? "") }.joined(separator: "\n") + "\n" }
        let marks = b.events.filter { $0.kind == .note || $0.kind == .firstDrip }
        if !marks.isEmpty { t += tr("\n## marked while brewing\n\n") + marks.map { "- \(clock(max($0.at - b.from, 0))): \($0.kind == .firstDrip ? tr("first drip") : $0.text ?? tr("a moment"))" }.joined(separator: "\n") + "\n" }
        if let taste = b.tasting, !taste.isEmpty {
            t += tr("\n## tasting\n\n")
            line(tr("words"), taste.words.joined(separator: ", ")); for r in taste.ratings { line(tr(choice: r.quality.rawValue), tr("\(short(r.value)) of 10")) }
            line(tr("enjoyment"), taste.enjoyment.map { tr("\(short($0)) of 10") }); line(tr("hot"), taste.hot); line(tr("warm"), taste.warm); line(tr("cool"), taste.cool); line(tr("notes"), taste.notes)
        }
        if let n = b.notes { t += "\n\(n)\n" }
        return t
    }
}
