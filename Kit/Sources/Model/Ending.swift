import Foundation

/// One thing that ends a stage of a shot, or a wait between two pours. A step has up to three, the main one first.
/// Any of them is enough.
public struct Ending: Codable, Hashable, Sendable {
    public enum When: String, Codable, CaseIterable, Sendable {
        /// Seconds in this step. For a wait they count from the end of the pour, however long that took.
        case time
        /// Grams in the cup, all together.
        case weight
        /// Bar, once it has held for a moment.
        case pressureOver
        /// Bar, but only after the pressure was above it.
        case pressureUnder
        /// The first coffee in the cup. It has no value.
        case firstDrip
        /// Grams a second into the cup, from two seconds after the first drops. Flow into the puck is something else, and no scale sees it.
        case flowOver
        /// The same, but only after it was above.
        case flowUnder
        /// Somebody pours again. For a wait between pours, when the person watches the bed and the scale watches the person.
        case pour
        public var hasValue: Bool { self != .firstDrip && self != .pour }
        /// Whether this kind of step can end by it.
        public func fits(_ kind: Step.Kind) -> Bool { switch self { case .time: kind == .stage || kind == .wait; case .pour: kind == .wait; default: kind == .stage } }
        public var needsPressure: Bool { self == .pressureOver || self == .pressureUnder }
        public var needsScale: Bool { [.weight, .firstDrip, .flowOver, .flowUnder, .pour].contains(self) }
    }
    public var when: When
    public var value: Double?
    public init(_ when: When, _ value: Double? = nil) { self.when = when; self.value = when.hasValue ? value : nil }

    /// More than three and nobody can follow it any more.
    public static let most = 3
}

// A later version may know endings this one doesn't. Then the rest is still worth having.
extension KeyedDecodingContainer {
    private func known(_ key: Key) throws -> [Ending]? { try decodeIfPresent([Maybe<Ending>].self, forKey: key)?.compactMap(\.value) }
    func decode(_ type: [Ending].Type, forKey key: Key) throws -> [Ending] { try known(key) ?? [] }
    func decodeIfPresent(_ type: [Ending].Type, forKey key: Key) throws -> [Ending]? { try known(key) }
    func decodeIfPresent(_ type: Ending.Type, forKey key: Key) throws -> Ending? { try decodeIfPresent(Maybe<Ending>.self, forKey: key)?.value }
}
private struct Maybe<T: Decodable>: Decodable { let value: T?; init(from decoder: any Decoder) { value = try? T(from: decoder) } }

public extension Step {
    /// Everything that ends this stage, the main one first. An older recipe says it in other fields, which mean the same.
    /// Empty where only a touch does, and for a wait that goes by the recipe's clock. The time that is there for safety is among them, see `usualTime`.
    var endings: [Ending] {
        if !until.isEmpty, kind == .stage || kind == .wait { return until + (usualTime ?? spareTime).map { [Ending(.time, $0)] }.orNone }
        guard kind == .stage else { return [] }
        let weight = target.map { [Ending(.weight, $0)] }.orNone, time = limit.map { [Ending(.time, $0)] }.orNone
        return switch ends {
        case .time: time + weight
        case .weight: weight + time
        case .pressure: advancePressure.map { [Ending(.pressureOver, $0)] }.orNone + weight + time
        case .firstDrip: [Ending(.firstDrip)] + weight + time
        case .manual: []
        }
    }

    /// The most seconds it takes, when the recipe names something that may never come and no time beside it.
    var usualTime: Double? {
        guard kind == .stage || kind == .wait && !until.isEmpty, longest == nil, duration == nil else { return nil }
        let main: Ending.When? = until.first?.when ?? { switch ends { case .weight: .weight; case .pressure: .pressureOver; case .firstDrip: .firstDrip; case .time, .manual: nil } }()
        guard !until.contains(where: { $0.when == .time }) else { return nil }
        return switch main { case .pressureOver, .pressureUnder: 15; case .firstDrip: 30; case .weight, .flowOver, .flowUnder, .pour: 45; case .time, nil: nil }
    }
    /// The length it usually takes stands in for a time nobody named.
    private var spareTime: Double? { until.contains { $0.when == .time } ? nil : longest ?? duration }

    /// The most seconds a stage takes. Nil where only a touch ends it.
    var limit: Double? {
        if let t = until.first(where: { $0.when == .time })?.value { return t }
        if !until.isEmpty { return longest ?? duration ?? usualTime }
        return switch ends { case .time: duration; case .manual: nil; default: longest ?? duration ?? usualTime }
    }

    /// The sentence for people. The last stage goes on to its weight however long that takes, so its time isn't an end.
    func endingWords(isLast: Bool = false) -> String {
        let all = endings, goesToWeight = isLast && all.contains { $0.when == .weight }
        return (goesToWeight ? all.filter { $0.when != .time } : all).words + (usualTime != nil && !goesToWeight ? tr(" (the usual time)") : "")
    }

    /// Says what ends a stage. The older fields take it as long as they can, so an older ladera follows the recipe too.
    /// What they can't say goes in `until`, with the nearest thing beside it.
    mutating func end(when list: [Ending]) {
        var all: [Ending] = []
        for e in list.prefix(Ending.most) where !all.contains(where: { $0.when == e.when }) { all.append(e) }
        func value(_ w: Ending.When) -> Double? { all.first { $0.when == w }?.value }
        if kind == .wait {
            // Its seconds count from the end of the pour, which the older fields can't say.
            until = all; longest = nil; advance = all.isEmpty ? .manual : nil
            if all.first?.when == .time || duration == nil { duration = value(.time) ?? duration }
            return
        }
        until = []; target = value(.weight); advancePressure = value(.pressureOver); longest = nil; advance = nil
        guard let main = all.first else { advance = .manual; return }
        let kinds = all.map(\.when), time = value(.time)
        switch main.when {
        case .time: duration = time
        case .weight: advance = duration == nil ? nil : .weight; longest = time
        case .pressureOver: advance = .pressure; longest = time
        case .firstDrip: advance = .firstDrip; longest = time
        case .pressureUnder, .flowOver, .flowUnder, .pour: advance = target == nil ? .time : .weight; longest = target == nil ? nil : time; if target == nil { duration = duration ?? time ?? 15 }
        }
        // The order after the main one is only for the words.
        let isPlain = kinds.filter { $0 != main.when && $0 != .weight && $0 != .time }.isEmpty && [.time, .weight, .pressureOver, .firstDrip].contains(main.when)
        if !isPlain { until = all }
    }

    /// Keeps the older fields and `until` saying the same, after one of them was changed or read from a file.
    mutating func settle(changed: Set<Ending.When> = []) {
        guard kind == .stage || kind == .wait, !until.isEmpty else { return }
        var all = until
        if kind == .wait {
            if let i = all.firstIndex(where: { $0.when == .time }) { if changed.contains(.time), let duration { all[i].value = duration } }
            return end(when: all)
        }
        for (w, v) in [(Ending.When.weight, target), (.pressureOver, advancePressure), (.time, all.first?.when == .time ? duration : longest)] {
            guard let v else { continue }
            if let i = all.firstIndex(where: { $0.when == w }) { if changed.contains(w) { all[i].value = v } } else if changed.contains(w) || w != .pressureOver, all.count < Ending.most { all.append(Ending(w, v)) }
        }
        let usual = duration
        end(when: all)
        if all.first?.when != .time { duration = usual }
        // Asked for in so many words, so it stays in so many words.
        until = all
    }
}

private extension Optional where Wrapped == [Ending] { var orNone: [Ending] { self ?? [] } }

public extension [Ending] {
    /// "until 7.5 bar, at 12 g, or after 10 seconds".
    var words: String {
        guard let main = first else { return tr("until you tap") }
        func n(_ e: Ending) -> String { Words.number(e.value ?? 0) }
        func flow(_ e: Ending) -> String { Words.flow(e.value ?? 0) + " g/s" }
        func seconds(_ e: Ending) -> String { tr("after \(n(e)) \(e.value == 1 ? tr("second") : tr("seconds"))") }
        let start = switch main.when {
        case .time: seconds(main)
        case .weight: tr("until \(n(main)) g are in the cup")
        case .pressureOver: tr("until \(n(main)) bar")
        case .pressureUnder: tr("until it falls under \(n(main)) bar")
        case .firstDrip: tr("until the first drops")
        case .flowOver: tr("until more than \(flow(main)) run into the cup")
        case .flowUnder: tr("until less than \(flow(main)) run into the cup")
        case .pour: tr("until you pour again")
        }
        let rest = dropFirst().map { e in
            switch e.when {
            case .time: seconds(e)
            case .weight: tr("at \(n(e)) g")
            case .pressureOver: tr("at \(n(e)) bar")
            case .pressureUnder: tr("under \(n(e)) bar")
            case .firstDrip: tr("at the first drops")
            case .flowOver: tr("over \(flow(e))", "flow")
            case .flowUnder: tr("under \(flow(e))")
            case .pour: tr("when you pour again")
            }
        }
        guard let last = rest.last else { return start }
        return ([start] + rest.dropLast()).joined(separator: ", ") + tr(", or ") + last
    }
}
