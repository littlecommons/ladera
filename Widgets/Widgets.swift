import Glance
import Model
import SwiftUI
import WidgetKit

@main
struct LaderaWidgets: WidgetBundle {
    var body: some Widget { NextBrewWidget(); CoffeesWidget(); LastBrewWidget(); BrewLiveActivity() }
}

// MARK: - What they show, and when

nonisolated struct Glimpse: TimelineEntry { var date: Date; var file: GlanceFile? }

/// The app says when something changed. By themselves they only have to know that a new day began.
nonisolated struct Glimpses: TimelineProvider {
    func placeholder(in context: Context) -> Glimpse { Glimpse(date: .now, file: .example) }
    func getSnapshot(in context: Context, completion: @escaping (Glimpse) -> Void) {
        let file = GlanceFile.read(GlanceGroup.url)
        // The gallery shows made-up coffee until there is some.
        completion(Glimpse(date: .now, file: context.isPreview && file?.last == nil ? .example : file))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Glimpse>) -> Void) {
        let file = GlanceFile.read(GlanceGroup.url), today = Calendar.current.startOfDay(for: .now)
        let days = (1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
        completion(Timeline(entries: ([.now] + days).map { Glimpse(date: $0, file: file) }, policy: .atEnd))
    }
}

nonisolated extension GlanceFile {
    static var example: GlanceFile {
        var g = GlanceFile()
        let pour: [(Double, Double)] = [(0, 0), (10, 50), (45, 50), (70, 150), (90, 150), (115, 240), (160, 240)]
        g.next = .init(name: tr("three clear pours"), dose: 15, output: 240, temperature: 98, grind: "58", line: .init(pour))
        func bean(_ n: Int, _ name: String, _ left: Double, _ days: Int) -> Bean { .init(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")!, name: name, left: left, full: 250, roasted: Day(.now.addingTimeInterval(Double(-days) * 86_400))) }
        g.coffees = [bean(1, tr("a washed one"), 167, 12), bean(2, tr("a natural"), 230, 6), bean(3, tr("decaf"), 84, 31)]
        g.last = .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000009")!, name: tr("a washed one"), recipe: tr("three clear pours"), started: .now.addingTimeInterval(-7200), dose: 15, output: 240, seconds: 158, enjoyment: 8, line: .init(pour))
        return g
    }
}

// MARK: - The look

/// An outline filled down to the edge, the way recipes and brews look in the app.
nonisolated struct Slope: Shape {
    let line: GlanceFile.Line
    func path(in r: CGRect) -> Path {
        guard !line.isEmpty else { return Path(CGRect(x: r.minX, y: r.maxY - 3, width: r.width, height: 3)) }
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            for q in line.points { p.addLine(to: CGPoint(x: r.minX + q.x * r.width, y: r.maxY - q.y * r.height)) }
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
        }
    }
}

/// The large coloured part of a widget. When the person tints the home screen or makes it clear, the system draws
/// everything in one colour, so there it steps back and what is written on it stays readable.
private struct Water<S: Shape>: View {
    let shape: S
    var color = Theme.water
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View { shape.fill(color).opacity(mode == .fullColor ? 1 : 0.16).widgetAccentable().accessibilityHidden(true) }
}
private extension View {
    /// Words on the water.
    func onWater(_ mode: WidgetRenderingMode) -> some View { foregroundStyle(mode == .fullColor ? Theme.onWater : Theme.ink) }
    func paper() -> some View { foregroundStyle(Theme.ink).containerBackground(for: .widget) { Theme.field } }
}

/// What there is to say when nothing is there yet. Still a way into the app.
private struct Nothing: View {
    let title: String, text: String
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .accessoryInline { Text(title) }
        else if family == .accessoryCircular { ZStack { AccessoryWidgetBackground(); Image(systemName: "drop.fill").font(.title3) }.accessibilityLabel(title) }
        else {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(family.isSmallPrint ? .headline : .serif(.title3)).minimumScaleFactor(0.7)
                Text(text).font(.footnote).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(family.isSmallPrint ? 0 : 16)
        }
    }
}
private extension WidgetFamily { var isSmallPrint: Bool { self == .accessoryRectangular || self == .accessoryInline || self == .accessoryCircular } }

private enum Facts {
    static func grams(_ from: Double?, _ to: Double?) -> String? {
        let all = [from, to].compactMap { $0.map { Say.kept(Say.grams($0)) } }
        return all.isEmpty ? nil : all.joined(separator: " · ")
    }
    /// Days since the roast, without those in the freezer. It counts and says nothing about how good it is.
    static func days(_ b: GlanceFile.Bean, on date: Date) -> String? {
        b.age(on: Day(date)).map { a in a.isFrozen ? tr("frozen, \(a.outside) \(a.outside == 1 ? tr("day") : tr("days"))") : a.total == 0 ? tr("roasted today") : "\(a.outside) \(a.outside == 1 ? tr("day") : tr("days"))" }
    }
}

// MARK: - Brew

/// One touch to the page before a brew, with everything as it was last time.
struct NextBrewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: Glimpses()) { e in NextBrewView(next: e.file?.next).widgetURL(GlanceLink.next.url) }
            .configurationDisplayName(tr("brew", "verb"))
            .description(tr("your next brew, with everything as it was last time."))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

struct NextBrewView: View {
    let next: GlanceFile.Next?
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let next {
                switch family {
                case .accessoryInline: Label(tr("brew \(next.name)"), systemImage: "drop.fill")
                case .accessoryCircular: ZStack { AccessoryWidgetBackground(); Image(systemName: "drop.fill").font(.title2).widgetAccentable() }.accessibilityLabel(tr("brew \(next.name)"))
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("brew", "verb")).font(.caption).foregroundStyle(.secondary)
                        Text(next.name).font(.headline).widgetAccentable().lineLimit(1).minimumScaleFactor(0.8)
                        if let g = Facts.grams(next.dose, next.output) { Text(g).font(.subheadline.monospacedDigit()).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                default: page(next)
                }
            } else { Nothing(title: tr("what will you brew?"), text: tr("open ladera once, and your next brew is here.")) }
        }
        .paper()
    }

    private func page(_ n: GlanceFile.Next) -> some View {
        let isWide = family == .systemMedium
        return ZStack(alignment: .bottomTrailing) {
            GeometryReader { g in Water(shape: Slope(line: n.line)).frame(height: g.size.height * (size > .xLarge ? 0.34 : isWide ? 0.46 : 0.42)).frame(maxHeight: .infinity, alignment: .bottom) }
            VStack(alignment: .leading, spacing: 3) {
                Text(n.name).font(.serif(isWide ? .title2 : .headline)).lineLimit(isWide ? 1 : 2).minimumScaleFactor(0.75)
                Text(facts(n, isWide)).font(isWide ? .subheadline : .footnote).lineLimit(1).minimumScaleFactor(0.7)
                if isWide, let c = n.coffee { Text(c).font(.subheadline).foregroundStyle(.quiet).lineLimit(1).privacySensitive() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
            Text(tr("brew", "verb")).font(.serif(isWide ? .title2 : .title3)).onWater(mode).padding(.horizontal, 16).padding(.bottom, 11)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel([tr("brew \(n.name)"), facts(n, true), n.coffee].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(.isButton)
    }
    private func facts(_ n: GlanceFile.Next, _ isWide: Bool) -> String {
        ([Facts.grams(n.dose, n.output)] + (isWide ? [n.temperature.map { Say.kept("\(Say.number($0)) °C") }, n.grind.map { tr("grind \($0.shownSetting)") }] : [])).compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Coffees

/// What is open, how much of it is left and how many days ago it was roasted.
struct CoffeesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "coffees", provider: Glimpses()) { e in CoffeesView(coffees: e.file?.coffees ?? [], date: e.date) }
            .configurationDisplayName(tr("coffees"))
            .description(tr("what is left of your open coffees, and the days since the roast."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
            .contentMarginsDisabled()
    }
}

struct CoffeesView: View {
    let coffees: [GlanceFile.Bean], date: Date
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let first = coffees.first {
                switch family {
                case .accessoryCircular:
                    Gauge(value: first.part ?? 0) { Text("g") } currentValueLabel: { Text(first.left.map { Say.number($0, 0) } ?? "–").monospacedDigit() }
                        .gaugeStyle(.accessoryCircular).widgetAccentable()
                        .accessibilityElement(children: .ignore).accessibilityLabel(words(first))
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        Text(first.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                        Text(left(first)).font(.subheadline.monospacedDigit()).widgetAccentable()
                        if let d = Facts.days(first, on: date) { Text(d).font(.caption).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                case .systemSmall: one(first)
                default: if coffees.count == 1 { one(first) } else { many }
                }
            } else { Nothing(title: tr("no open coffee"), text: tr("add one, and what's left of it is here.")) }
        }
        .paper().widgetURL(((family == .systemMedium || family == .systemLarge) && coffees.count > 1 ? nil : coffees.first).map { GlanceLink.coffee($0.id).url } ?? GlanceLink.coffees.url)
    }

    private func left(_ b: GlanceFile.Bean) -> String { b.left.map { tr("\(Say.kept(Say.grams($0.rounded()))) left") } ?? tr("open") }
    private func words(_ b: GlanceFile.Bean) -> String { [b.name, left(b), Facts.days(b, on: date).map { $0.hasPrefix("frozen") || $0.hasPrefix("roasted") ? $0 : tr("\($0) since the roast") }].compactMap { $0 }.joined(separator: ", ") }

    /// The coffee stands in the widget as high as it stands in its bag.
    private func one(_ b: GlanceFile.Bean) -> some View {
        ZStack(alignment: .topLeading) {
            if let part = b.part { GeometryReader { g in Water(shape: Rectangle(), color: Theme.soft).frame(height: g.size.height * part).frame(maxHeight: .infinity, alignment: .bottom) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(b.name).font(.serif(.headline)).lineLimit(2).minimumScaleFactor(0.75).privacySensitive()
                Spacer(minLength: 0)
                if let g = b.left { HStack(alignment: .firstTextBaseline, spacing: 4) { Text(Say.number(g, 0)).font(.system(.largeTitle, design: .serif, weight: .medium)); Text(tr("g left")).font(.footnote) }.lineLimit(1).minimumScaleFactor(0.6) }
                if let d = Facts.days(b, on: date) { Text(d).font(.footnote).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(words(b)).accessibilityAddTraits(.isButton)
    }

    private var many: some View {
        let shown = Array(coffees.prefix(family == .systemLarge ? 7 : 3))
        return VStack(spacing: 0) {
            ForEach(shown) { b in
                Link(destination: GlanceLink.coffee(b.id).url) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(b.name).font(.serif(.headline)).lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                            if let d = Facts.days(b, on: date) { Text(d).font(.caption).foregroundStyle(.quiet).lineLimit(1) }
                        }
                        Spacer(minLength: 6)
                        if let g = b.left { HStack(alignment: .firstTextBaseline, spacing: 3) { Text(Say.number(g, 0)).font(.serif(.title3)); Text("g").font(.caption).foregroundStyle(.quiet) } }
                    }
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: family == .systemLarge ? 78 : .infinity)
                    .background { if let part = b.part { GeometryReader { g in Water(shape: Rectangle(), color: Theme.soft).frame(width: g.size.width * part) } } }
                    .overlay(alignment: .bottom) { if b.id != shown.last?.id { Rectangle().fill(Theme.field).frame(height: 2) } }
                    .accessibilityElement(children: .ignore).accessibilityLabel(words(b))
                }
            }
            if family == .systemLarge { Spacer(minLength: 0) }
        }
    }
}

// MARK: - Last brew

/// The last brew and what it was given. Until somebody says how it tasted, it asks.
struct LastBrewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "last", provider: Glimpses()) { e in
            LastBrewView(last: e.file?.last).widgetURL(e.file?.last.map { ($0.enjoyment == nil ? GlanceLink.taste($0.id) : .brew($0.id)).url } ?? GlanceLink.next.url)
        }
        .configurationDisplayName(tr("last brew"))
        .description(tr("your last brew and how much you liked it. if you haven't said yet, it takes you there."))
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct LastBrewView: View {
    let last: GlanceFile.Last?
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group { if let last { page(last) } else { Nothing(title: tr("no brew yet"), text: tr("your last one shows up here, with how much you liked it.")) } }.paper()
    }

    private func page(_ b: GlanceFile.Last) -> some View {
        let isWide = family == .systemMedium
        return ZStack(alignment: .bottomTrailing) {
            GeometryReader { g in Water(shape: Slope(line: b.line)).frame(height: g.size.height * (size > .xLarge ? 0.34 : 0.42)).frame(maxHeight: .infinity, alignment: .bottom) }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.name).font(.serif(isWide ? .title3 : .headline)).lineLimit(isWide ? 1 : 2).minimumScaleFactor(0.75).privacySensitive()
                    Text(isWide ? [Facts.grams(b.dose, b.output), Say.clock(b.seconds)].compactMap { $0 }.joined(separator: " · ") : day(b)).font(isWide ? .subheadline : .footnote).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if isWide { Text([b.recipe, day(b)].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(.quiet).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if isWide, let e = b.enjoyment { Text(Say.number(e)).font(.system(size: 44, weight: .medium, design: .serif)).minimumScaleFactor(0.6).privacySensitive() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
            Group {
                if let e = b.enjoyment { if !isWide { Text(Say.number(e)).font(.system(.title, design: .serif, weight: .medium)).privacySensitive() } }
                else { Text(tr("how was it?")).font(.serif(isWide ? .title3 : .headline)) }
            }
            .onWater(mode).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 16).padding(.bottom, 11)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([b.name, day(b), b.enjoyment.map { tr("you gave it \(Say.number($0)) of 10") } ?? tr("write down how it was")].joined(separator: ", ")).accessibilityAddTraits(.isButton)
    }
    /// The day and no hour: the widget may be older than an hour.
    private func day(_ b: GlanceFile.Last) -> String { Calendar.current.isDateInToday(b.started) ? tr("today") : Say.day(b.started) }
}
