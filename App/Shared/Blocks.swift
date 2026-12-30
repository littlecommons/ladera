import Model
import SwiftUI

// The main screens' language for pages where things are filled in: colour blocks, large serif numbers for what changes
// most, and empty fields that wait as chips. A page starts with one clear thing, and nothing is a list of dashes.

/// What a block is filled with. Water is for water and what's in the cup, soft for coffee, plain for the rest.
enum Tone {
    case plain, soft, water
    var fill: Color { switch self { case .plain: Theme.block; case .soft: Theme.soft; case .water: Theme.water } }
    var text: Color { self == .water ? Theme.onWater : Theme.ink }
    var label: Color { switch self { case .plain: Theme.quiet; case .soft: Theme.ink; case .water: Theme.onWater } }
    var key: Color { switch self { case .plain: Theme.paper; case .soft: Theme.paper.opacity(0.55); case .water: Theme.onWater.opacity(0.16) } }
}

extension View {
    func block(_ tone: Tone = .plain, corner: CGFloat = 22) -> some View { foregroundStyle(tone.text).background(tone.fill).clipShape(.rect(cornerRadius: corner)) }
}

/// A button inside a block.
struct KeyButton: ButtonStyle {
    var tone = Tone.plain
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(tone.text).background(tone.key.opacity(configuration.isPressed ? 0.6 : 1), in: .rect(cornerRadius: 13)).contentShape(.rect)
    }
}

/// A value large enough to be the picture, with what changes it below or beside it.
struct Dial<Value: View, Keys: View>: View {
    let name: String
    var note: String?
    var tone = Tone.plain
    var isWide = false
    @ViewBuilder var value: Value
    @ViewBuilder var keys: Keys
    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.subheadline).foregroundStyle(tone.label).lineLimit(1).minimumScaleFactor(0.7)
                value
                if let note { Text(note).font(.footnote).foregroundStyle(tone.label) }
            }
            .padding(.leading, isWide ? 8 : 6).padding(.top, isWide ? 0 : 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { keys }.frame(maxWidth: isWide ? 124 : .infinity)
        }
        .padding(.horizontal, isWide ? 10 : 6).padding(.vertical, isWide ? 12 : 6)
        .frame(maxHeight: .infinity)
        .block(tone)
    }
}

private struct LessMore: View {
    let name: String, tone: Tone, change: (Bool) -> Void
    var body: some View {
        Group {
            Button { change(false) } label: { Image(systemName: "minus") }.accessibilityLabel("less \(name)")
            Button { change(true) } label: { Image(systemName: "plus") }.accessibilityLabel("more \(name)")
        }
        .buttonRepeatBehavior(.enabled).buttonStyle(KeyButton(tone: tone))
    }
}

/// A number that may be unknown, large. Touch it to type, or use the buttons. An unknown one starts from what's usual.
struct NumberDial: View {
    let name: String, unit: String
    @Binding var value: Double?
    let step: Double
    var usual: Double?
    /// Written small beside the name, such as a ratio.
    var aside: String?
    var tone = Tone.plain
    var isWide = false
    /// The one number the page is about.
    var isMain = false
    /// Written large before the number, such as the "1:" of a ratio.
    var lead = ""
    @State private var text = ""
    @FocusState private var isTyping: Bool
    @ScaledMetric(relativeTo: .title) private var size = 34.0

    var body: some View {
        Dial(name: [name, aside].compactMap { $0 }.joined(separator: " "), tone: tone, isWide: isWide || isMain) {
            HStack(alignment: .firstTextBaseline, spacing: lead.isEmpty ? 4 : 1) {
                if !lead.isEmpty, value != nil || isTyping { Text(lead).font(.number(size * (isWide ? 1.1 : 1))).accessibilityHidden(true) }
                TextField("", text: $text, prompt: Text("–").foregroundStyle(tone.label.opacity(0.7))).keyboardType(.numbersAndPunctuation).submitLabel(.done).focused($isTyping)
                    .font(.number(isMain ? min(size * 1.75, 96) * min(1, 2.4 / width) : size * (isWide ? 1.1 : min(1, 1.9 / width)))).fixedSize().accessibilityLabel(unit.isEmpty ? name : "\(name), \(unit)")
                if !unit.isEmpty { Text(unit).font(.subheadline).foregroundStyle(tone.label) }
            }
            .frame(minHeight: size * 1.25)
            .overlay(alignment: .bottomLeading) { if isTyping { Rectangle().fill(tone.text).frame(height: 2) } }
        } keys: {
            LessMore(name: name, tone: tone) { up in
                value = value.map { max((($0 + (up ? step : -step)) * 1000).rounded() / 1000, 0) } ?? usual
                if value == nil { isTyping = true }
                text = shown
            }
        }
        .contentShape(.rect).onTapGesture { isTyping = true }
        .onAppear { text = shown }
        .onChange(of: value) { if !isTyping { text = shown } }
        .onChange(of: text) { if isTyping { value = Typed.number(text) } }
        .onChange(of: isTyping) { if !isTyping { text = shown } }
    }
    private var shown: String { value.map { unit == "g/s" ? Say.flow($0) : Say.number($0, 3) } ?? "" }
    /// In ems, so that a long number gets smaller instead of being cut.
    private var width: Double { max(text.reduce(0.0) { $0 + ($1.isNumber ? 0.56 : 0.27) }, 0.5) }
}

/// The grind, the largest number of the page. It is text, because dials differ, but a plain number has buttons.
struct GrindDial: View {
    @Binding var grind: String?
    /// The setting used last on the same grinder.
    var usual: String?
    var note: String?
    @FocusState private var isTyping: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var size = 60.0
    var body: some View {
        let number = grind.flatMap(Typed.number)
        Dial(name: "grind", note: note, isWide: true) {
            TextField("", text: Binding(get: { grind ?? "" }, set: { grind = $0.isEmpty ? nil : $0 }), prompt: Text("–").foregroundStyle(Theme.quiet.opacity(0.7)))
                .font(.number(min(size, 96) * ((grind?.count ?? 0) > 5 ? 0.5 : 1))).keyboardType(.numbersAndPunctuation).submitLabel(.done).focused($isTyping).accessibilityLabel("grind")
                .overlay(alignment: .bottomLeading) { if isTyping { Rectangle().fill(.ink).frame(height: 2) } }
        } keys: {
            if grind == nil || number != nil {
                LessMore(name: "grind", tone: .plain) { up in
                    if let number { grind = Say.number(max(number + (up ? 1 : -1) * (grind!.contains { $0 == "." || $0 == "," } ? 0.1 : 1), 0), 2) }
                    else if let usual { grind = usual } else { isTyping = true }
                }
            }
        }
        .contentShape(.rect).onTapGesture { isTyping = true }
    }
}

/// Dials beside each other, or one below the other when the text is large.
struct DialRow<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let isLarge = type >= .xxLarge
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout { content(isLarge) }.fixedSize(horizontal: false, vertical: true)
    }
}

/// A day, large. Touch it for a calendar.
struct DayDial: View {
    let name: String
    @Binding var day: Day?
    var isWide = false
    @State private var isOpen = false
    @ScaledMetric(relativeTo: .title) private var size = 34.0
    var body: some View {
        Dial(name: name, isWide: isWide) {
            Button { isOpen = true } label: {
                Text(day.map { $0.date.formatted(.dateTime.day().month(.abbreviated)).lowercased() } ?? "–").font(.number(size)).foregroundStyle(day == nil ? Theme.quiet.opacity(0.7) : Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: size * 1.25, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(day.map { $0.date.formatted(date: .long, time: .omitted) } ?? "not known").accessibilityHint("opens a calendar")
        } keys: {
            Button(day == nil ? "choose" : "change") { isOpen = true }.buttonStyle(KeyButton()).accessibilityHidden(true)
        }
        .popover(isPresented: $isOpen) { DayPicker(name: name, day: $day).presentationCompactAdaptation(.popover) }
    }
}

struct DayPicker: View {
    let name: String
    @Binding var day: Day?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 8) {
            DatePicker(name, selection: Binding(get: { day?.date ?? .now }, set: { day = Day($0); dismiss() }), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().tint(.water)
            HStack { Button("today") { day = .today; dismiss() }; Button("not known") { day = nil; dismiss() } }.buttonStyle(ChipButton())
        }
        .padding(16).frame(minWidth: 320).background(.paper)
    }
}

/// A name, written the size the page shows it.
struct HeadlineField: View {
    let name: String
    @Binding var text: String
    let style: Font.TextStyle
    @FocusState private var isTyping: Bool
    init(_ name: String, text: Binding<String>, style: Font.TextStyle) { self.name = name; _text = text; self.style = style }
    var body: some View {
        TextField("", text: Binding(get: { text }, set: { if $0.contains("\n") { isTyping = false } else { text = $0 } }), prompt: Text(name).foregroundStyle(Theme.quiet), axis: .vertical)
            .font(.serif(style)).lineLimit(1...4).focused($isTyping).submitLabel(.done).accessibilityLabel(name).frame(minHeight: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(isTyping ? Theme.water : text.isEmpty ? Theme.line : .clear).frame(height: isTyping ? 2 : 1) }
    }
}

/// One of a few, all in sight.
struct ChipChoice<T: Hashable>: View {
    let name: String
    @Binding var selection: T
    let options: [(T, String)]
    var rest = Theme.block
    init(_ name: String, selection: Binding<T>, options: [(T, String)], rest: Color = Theme.block) { self.name = name; _selection = selection; self.options = options; self.rest = rest }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.subheadline).foregroundStyle(.quiet).accessibilityHidden(true)
            FlowRow { ForEach(options, id: \.0) { o in Button(o.1) { withAnimation(.snappy) { selection = o.0 } }.buttonStyle(ChipButton(isOn: selection == o.0, rest: rest)).accessibilityAddTraits(selection == o.0 ? .isSelected : []) } }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

/// One of many, behind a menu. The name is small and the choice large.
struct MenuField<Items: View>: View {
    let name: String, value: String?
    @ViewBuilder let items: Items
    init(_ name: String, value: String?, @ViewBuilder items: () -> Items) { self.name = name; self.value = value; self.items = items() }
    var body: some View {
        Menu { items } label: { ChosenLabel(name: name, value: value, symbol: "chevron.up.chevron.down") }.buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(value ?? "not set")
    }
}

/// The same, for a choice that has a page of its own.
struct PageField: View {
    let name: String, value: String?, open: () -> Void
    init(_ name: String, value: String?, open: @escaping () -> Void) { self.name = name; self.value = value; self.open = open }
    var body: some View { Button(action: open) { ChosenLabel(name: name, value: value, symbol: "chevron.forward") }.buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(value ?? "not set") }
}

private struct ChosenLabel: View {
    let name: String, value: String?, symbol: String
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.footnote).foregroundStyle(.quiet); Text(value ?? "not set").font(.serif(.headline)).foregroundStyle(value == nil ? Theme.quiet : Theme.ink).multilineTextAlignment(.leading) }
            Spacer(minLength: 8); Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
        }
        .padding(.horizontal, 18).padding(.vertical, 12).frame(minHeight: 62).block().contentShape(.rect)
    }
}

/// Switches that belong together, on one block.
struct SwitchList<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { VStack(alignment: .leading, spacing: 4) { content }.tint(.water).padding(.horizontal, 18).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).block() }
}

private struct DayWords: View {
    let name: String
    @Binding var day: Day?
    @State private var isOpen = false
    var body: some View {
        Button { isOpen = true } label: { Text(day.map { Say.day($0) } ?? "–").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).accessibilityHint("opens a calendar")
            .popover(isPresented: $isOpen) { DayPicker(name: name, day: $day).presentationCompactAdaptation(.popover) }
    }
}

/// A day that is often unknown: an outline until it's set.
struct DayChip: View {
    let name: String
    @Binding var day: Day?
    @State private var isOpen = false
    var body: some View {
        Group {
            if let day { Button("\(name) \(Say.day(day))") { isOpen = true }.buttonStyle(ChipButton(rest: Theme.block)) }
            else { Button { isOpen = true } label: { Label(name, systemImage: "plus") }.buttonStyle(WaitingChip()).accessibilityLabel("add \(name)") }
        }
        .accessibilityHint("opens a calendar")
        .popover(isPresented: $isOpen) { DayPicker(name: name, day: $day).presentationCompactAdaptation(.popover) }
    }
}

/// What is known, side by side on one block. A long one gets the whole width.
struct FactSheet: View {
    let facts: [(name: String, value: String)]
    @Environment(\.dynamicTypeSize) private var type
    init(_ facts: [(String, String?)]) { self.facts = facts.compactMap { f in f.1.flatMap { $0.isEmpty ? nil : (f.0, $0) } } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(row, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) { Text(facts[i].name).font(.footnote).foregroundStyle(.quiet); Text(facts[i].value).font(isLong(i) && facts[i].value.count > 60 ? .body : .serif(.headline)).textSelection(.enabled) }
                            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
    }
    private func isLong(_ i: Int) -> Bool { type.isAccessibilitySize || facts[i].value.count > 34 }
    /// Pairs in their order. A long one stands alone.
    private var rows: [[Int]] {
        var out: [[Int]] = []
        for i in facts.indices { if !isLong(i), let l = out.last, l.count == 1, !isLong(l[0]) { out[out.count - 1].append(i) } else { out.append([i]) } }
        return out
    }
}
extension Binding<String> {
    /// Empty words as nothing, for fields that can wait as chips.
    var orNothing: Binding<String?> { Binding<String?>(get: { wrappedValue.isEmpty ? nil : wrappedValue }, set: { wrappedValue = $0 ?? "" }) }
}

/// A switch on a block, with what belongs to it below while it's on.
struct SwitchBlock<Content: View>: View {
    let name: String
    @Binding var isOn: Bool
    @ViewBuilder let content: Content
    init(_ name: String, isOn: Binding<Bool>, @ViewBuilder content: () -> Content = { EmptyView() }) { self.name = name; _isOn = isOn; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { Toggle(name, isOn: $isOn.animation(.snappy)).tint(.water).frame(minHeight: 44); if isOn { content } }
            .padding(.horizontal, 18).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).block()
    }
}

// MARK: - Fields that can stay empty

/// Facts that are often unknown. What is filled in is shown as words on a block, and the rest waits as chips.
struct FactFields: View {
    enum Field {
        case text(String, Binding<String?>), long(String, Binding<String?>), span(String, String, Binding<Span?>), words(String, Binding<[String]>), number(String, String, Binding<Double?>), day(String, Binding<Day?>)
        var name: String { switch self { case .text(let n, _), .long(let n, _), .span(let n, _, _), .words(let n, _), .number(let n, _, _), .day(let n, _): n } }
        var isSet: Bool { switch self { case .text(_, let b), .long(_, let b): b.wrappedValue != nil; case .span(_, _, let b): b.wrappedValue != nil; case .words(_, let b): !b.wrappedValue.isEmpty; case .number(_, _, let b): b.wrappedValue != nil; case .day(_, let b): b.wrappedValue != nil } }
        var isDay: Bool { if case .day = self { true } else { false } }
        var isLong: Bool { switch self { case .long, .words: true; default: false } }
    }
    let fields: [Field]
    /// Touched, but maybe still empty. An empty one goes back to being a chip when it is left.
    @State private var opened: Set<String> = []
    @FocusState private var focused: String?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let shown = fields.filter { $0.isSet || opened.contains($0.name) }, waiting = fields.filter { !$0.isSet && !opened.contains($0.name) }
        VStack(alignment: .leading, spacing: 10) {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    let short = shown.filter { !$0.isLong }
                    if !short.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: type.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 16) { ForEach(short, id: \.name) { entry($0) } }
                    }
                    ForEach(shown.filter(\.isLong), id: \.name) { entry($0) }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block()
            }
            if !waiting.isEmpty {
                FlowRow { ForEach(waiting, id: \.name) { f in if case .day(let n, let b) = f { DayChip(name: n, day: b) } else { Button { open(f.name) } label: { Label(f.name, systemImage: "plus") }.accessibilityLabel("add \(f.name)") } } }
                    .buttonStyle(WaitingChip())
            }
        }
        .onChange(of: focused) { old, new in
            guard let old, old != new, let f = fields.first(where: { $0.name == old }) else { return }
            withAnimation(.snappy) { if f.isSet { _ = opened.insert(old) } else { _ = opened.remove(old) } }
        }
    }

    private func entry(_ f: Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.name).font(.footnote).foregroundStyle(.quiet).accessibilityHidden(true)
            Group {
                switch f {
                case .text(_, let b): words(f.name, b, isLong: false)
                case .long(_, let b): words(f.name, b, isLong: true)
                case .words(_, let b): WordsField(words: b)
                case .number(_, let unit, let b): NumberField(name: f.name, unit: unit, value: b)
                case .span(_, let unit, let b): SpanField(name: f.name, unit: unit, span: b)
                case .day(_, let b): DayWords(name: f.name, day: b)
                }
            }
            .font(f.isLong ? .body : .serif(.headline)).focused($focused, equals: f.name).modifier(Named(field: f))
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect).onTapGesture { focused = f.name }
        .overlay(alignment: .bottom) { if focused == f.name { Rectangle().fill(.water).frame(height: 2).offset(y: 4) } }
    }
    /// Grows with its words. Return goes on instead of making a new line.
    private func words(_ name: String, _ b: Binding<String?>, isLong: Bool) -> some View {
        TextField("", text: Binding(get: { b.wrappedValue ?? "" }, set: { new in
            if !isLong, new.contains("\n") { next(after: name); return }
            b.wrappedValue = new.isEmpty ? nil : new
        }), prompt: Text("–").foregroundStyle(.quiet), axis: .vertical).lineLimit(1...(isLong ? 12 : 4)).submitLabel(isLong ? .return : .next)
    }
    /// Return opens the next field, so a whole bag is written without closing the keyboard. On an empty one it's over.
    private func next(after name: String) {
        guard let i = fields.firstIndex(where: { $0.name == name }), fields[i].isSet, let n = fields[(i + 1)...].first(where: { !$0.isSet && !$0.isDay }) ?? fields[(i + 1)...].first(where: { !$0.isDay }) else { focused = nil; return }
        open(n.name)
    }
    private func open(_ name: String) {
        withAnimation(.snappy) { _ = opened.insert(name) }
        Task { try? await Task.sleep(for: .seconds(0.05)); focused = name }
    }
}

/// A field that isn't filled in. Only an outline, so it doesn't ask for attention.
struct WaitingChip: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(TightLabel()).font(.subheadline).padding(.horizontal, 12).frame(minHeight: 36).foregroundStyle(.quiet)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1.5) }.frame(minHeight: 44).contentShape(.rect).opacity(configuration.isPressed ? 0.5 : 1)
    }
}
private struct TightLabel: LabelStyle { func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon.font(.caption.weight(.bold)); configuration.title } } }

/// Numbers and words without a line or a name of their own.
struct NumberField: View {
    let name: String, unit: String
    @Binding var value: Double?
    @State private var text = ""
    @FocusState private var isTyping: Bool
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            TextField("", text: $text, prompt: Text("–").foregroundStyle(.quiet)).keyboardType(.numbersAndPunctuation).submitLabel(.done).focused($isTyping).fixedSize().accessibilityLabel(unit.isEmpty ? name : "\(name), \(unit)")
            if !unit.isEmpty { Text(unit).font(.subheadline).foregroundStyle(.quiet) }
        }
        .onAppear { text = shown }
        .onChange(of: value) { if !isTyping { text = shown } }
        .onChange(of: text) { if isTyping { value = Typed.number(text) } }
        .onChange(of: isTyping) { if !isTyping { text = shown } }
    }
    private var shown: String { value.map { unit == "g/s" ? Say.flow($0) : Say.number($0, 3) } ?? "" }
}

struct SpanField: View {
    let name: String, unit: String
    @Binding var span: Span?
    @State private var low: Double?
    @State private var high: Double?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) { NumberField(name: "\(name), from", unit: "", value: $low); Text("to").font(.subheadline).foregroundStyle(.quiet).accessibilityHidden(true); NumberField(name: "\(name), to", unit: unit, value: $high) }
            .onAppear { low = span?.low; high = span?.high }
            .onChange(of: [low, high]) { span = low == nil && high == nil ? nil : Span(low ?? high!, high ?? low!) }
            .onChange(of: span) { if let span, span != Span(low ?? high ?? 0, high ?? low ?? 0) { low = span.low; high = span.high } }
    }
}

struct WordsField: View {
    @Binding var words: [String]
    @State private var text = ""
    var body: some View {
        TextField("", text: $text, prompt: Text("separated by commas").foregroundStyle(.quiet), axis: .vertical).lineLimit(1...4)
            .onAppear { text = words.joined(separator: ", ") }
            .onChange(of: text) { if typed != words { words = typed } }
            .onChange(of: words) { if typed != words { text = words.joined(separator: ", ") } }
    }
    private var typed: [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
}

/// A range names its two boxes itself, "from" and "to".
private struct Named: ViewModifier {
    let field: FactFields.Field
    func body(content: Content) -> some View { if case .span = field { content } else { content.accessibilityLabel(field.name) } }
}

// MARK: - Equipment

/// A burr, a dripper, a drop and the rest, drawn as simply as the hill.
nonisolated struct EquipmentShape: Shape {
    enum Thing { case grinder, brewer, machine, water, feeder, meter, screen, tamper, kettle, cup, server, other }
    let thing: Thing
    init(_ thing: Thing) { self.thing = thing }
    init(kind: ItemKind) { switch kind { case .grinder: thing = .grinder; case .brewer: thing = .brewer; case .accessory: thing = .feeder; case .vessel: thing = .server; default: thing = .water } }
    init(_ item: any Item) {
        if let b = item as? Brewer { self.init(b.isMachine ? .machine : .brewer) }
        else if let a = item as? Accessory { self.init(Self.thing(a.use)) }
        else if let v = item as? Vessel { let t: Thing = switch v.use { case .cup: .cup; case .server: .server; case .brewer: .brewer; case .portafilter: .tamper; case .other: .other }; self.init(t) }
        else { self.init(kind: type(of: item).kind) }
    }
    static func thing(_ u: Accessory.Use) -> Thing { switch u { case .slowFeeder: .feeder; case .tdsMeter, .colorMeter: .meter; case .puckScreen, .distributor: .screen; case .tamper: .tamper; case .kettle: .kettle; case .other: .other } }

    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height), o = CGPoint(x: r.midX - s / 2, y: r.midY - s / 2)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(origin: at(x, y), size: CGSize(width: w * s, height: h * s)) }
        func round(_ p: inout Path, _ b: CGRect, _ c: Double) { p.addRoundedRect(in: b, cornerSize: CGSize(width: s * c, height: s * c)) }
        /// A disc with holes around its middle.
        func disc(_ p: inout Path, _ n: Int, _ far: Double, _ hole: Double) {
            p.addEllipse(in: box(0.03, 0.03, 0.94, 0.94)); p.addEllipse(in: box(0.5 - hole / 2, 0.5 - hole / 2, hole, hole))
            for i in 0..<n { let a = Double(i) / Double(n) * 2 * .pi; p.addEllipse(in: box(0.5 + far * cos(a) - hole / 2, 0.5 + far * sin(a) - hole / 2, hole, hole)) }
        }
        return Path { p in
            switch thing {
            case .grinder:
                for i in 0..<24 { let a = Double(i) / 24 * 2 * .pi, d = i.isMultiple(of: 2) ? 0.5 : 0.39; let q = at(0.5 + d * cos(a), 0.5 + d * sin(a)); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
                p.closeSubpath(); p.addEllipse(in: box(0.33, 0.33, 0.34, 0.34))
            case .brewer:
                p.move(to: at(0.02, 0.1)); p.addLine(to: at(0.98, 0.1)); p.addLine(to: at(0.62, 0.72)); p.addLine(to: at(0.38, 0.72)); p.closeSubpath()
                round(&p, box(0.16, 0.8, 0.68, 0.11), 0.05)
            case .machine:
                round(&p, box(0.04, 0.06, 0.92, 0.3), 0.07); p.addRect(box(0.34, 0.4, 0.27, 0.09)); p.addRect(box(0.62, 0.42, 0.34, 0.05))
                round(&p, box(0.37, 0.58, 0.26, 0.2), 0.06); round(&p, box(0.04, 0.84, 0.92, 0.1), 0.04)
            case .feeder: disc(&p, 6, 0.31, 0.15)
            case .screen: disc(&p, 10, 0.32, 0.09); for i in 0..<5 { let a = Double(i) / 5 * 2 * .pi; p.addEllipse(in: box(0.5 + 0.16 * cos(a) - 0.045, 0.5 + 0.16 * sin(a) - 0.045, 0.09, 0.09)) }
            case .meter: round(&p, box(0.2, 0.03, 0.6, 0.94), 0.14); p.addEllipse(in: box(0.34, 0.14, 0.32, 0.32)); round(&p, box(0.32, 0.6, 0.36, 0.2), 0.05)
            case .tamper: round(&p, box(0.34, 0.04, 0.32, 0.34), 0.14); p.addRect(box(0.43, 0.42, 0.14, 0.22)); round(&p, box(0.12, 0.68, 0.76, 0.24), 0.05)
            case .kettle:
                p.move(to: at(0.38, 0.24)); p.addLine(to: at(0.78, 0.24)); p.addLine(to: at(0.94, 0.92)); p.addLine(to: at(0.3, 0.92)); p.closeSubpath()
                p.move(to: at(0.02, 0.2)); p.addLine(to: at(0.12, 0.2)); p.addLine(to: at(0.2, 0.62)); p.addLine(to: at(0.31, 0.68)); p.addLine(to: at(0.29, 0.79)); p.addLine(to: at(0.12, 0.7)); p.closeSubpath()
                round(&p, box(0.5, 0.08, 0.16, 0.11), 0.04)
            case .cup:
                p.move(to: at(0.05, 0.22)); p.addLine(to: at(0.73, 0.22)); p.addLine(to: at(0.67, 0.64)); p.addQuadCurve(to: at(0.5, 0.8), control: at(0.64, 0.8)); p.addLine(to: at(0.28, 0.8)); p.addQuadCurve(to: at(0.11, 0.64), control: at(0.14, 0.8)); p.closeSubpath()
                p.addArc(center: at(0.75, 0.43), radius: s * 0.19, startAngle: .degrees(-78), endAngle: .degrees(100), clockwise: false); p.addArc(center: at(0.75, 0.43), radius: s * 0.1, startAngle: .degrees(100), endAngle: .degrees(-78), clockwise: true); p.closeSubpath()
                round(&p, box(0.05, 0.87, 0.7, 0.07), 0.03)
            case .server:
                p.move(to: at(0.34, 0.06)); p.addLine(to: at(0.66, 0.06)); p.addLine(to: at(0.64, 0.3)); p.addQuadCurve(to: at(0.92, 0.72), control: at(0.9, 0.44)); p.addQuadCurve(to: at(0.78, 0.94), control: at(0.93, 0.94))
                p.addLine(to: at(0.22, 0.94)); p.addQuadCurve(to: at(0.08, 0.72), control: at(0.07, 0.94)); p.addQuadCurve(to: at(0.36, 0.3), control: at(0.1, 0.44)); p.closeSubpath()
            case .other: p.addEllipse(in: box(0.06, 0.06, 0.88, 0.88)); p.addEllipse(in: box(0.3, 0.3, 0.4, 0.4))
            case .water:
                p.move(to: at(0.5, 0.02)); p.addCurve(to: at(0.84, 0.64), control1: at(0.6, 0.26), control2: at(0.84, 0.44))
                p.addArc(center: at(0.5, 0.64), radius: s * 0.34, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
                p.addCurve(to: at(0.5, 0.02), control1: at(0.16, 0.44), control2: at(0.4, 0.26)); p.closeSubpath()
            }
        }
    }
}

/// Which grinder, brewer or water. What isn't chosen is only an outline.
private struct EquipmentTile: View {
    let kind: ItemKind
    @Binding var selection: UUID?
    /// What belongs to it for this brew, such as the filter.
    var detail: String?
    /// Machines for espresso, brewers for the rest. Nil offers both.
    var isShot: Bool?
    var isWide = false
    @Environment(Library.self) private var library
    @State private var isAdding = false
    var body: some View {
        let items = library.parcel[kind].filter { i in !i.isArchived && (isShot == nil || (i as? Brewer).map { $0.use == .other || $0.isMachine == isShot } ?? true) || i.id == selection }, chosen = items.first { $0.id == selection }
        let word = kind == .brewer && isShot == true ? "machine" : kind.rawValue, shape = chosen.map { EquipmentShape($0) } ?? EquipmentShape(kind == .brewer && isShot == true ? .machine : EquipmentShape(kind: kind).thing)
        Menu {
            ForEach(items, id: \.id) { i in Button { selection = i.id } label: { if i.id == selection { Label(i.title, systemImage: "checkmark") } else { Text(i.title) } } }
            Divider()
            Button("add another", systemImage: "plus") { isAdding = true }
            if chosen != nil { Button("none") { selection = nil } }
        } label: {
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            layout {
                Group { if chosen != nil { shape.fill(.water, style: FillStyle(eoFill: true)) } else { shape.stroke(Theme.quiet, lineWidth: 1.5) } }.frame(width: 30, height: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(chosen?.title ?? word).font(.subheadline.weight(chosen == nil ? .regular : .semibold)).foregroundStyle(chosen == nil ? Theme.quiet : Theme.ink)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.quiet) }
                }
                .multilineTextAlignment(.leading)
                if isWide { Spacer(minLength: 0) }
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(chosen == nil ? .clear : Theme.block, in: .rect(cornerRadius: 20))
            .overlay { if chosen == nil { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1.5) } }
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(word).accessibilityValue([chosen?.title ?? "not chosen", detail].compactMap { $0 }.joined(separator: ", "))
        .sheet(isPresented: $isAdding) { AddEquipment(only: kind == .grinder ? .grinder : kind == .water ? .water : isShot == true ? .machine : isShot == false ? .brewer : nil) { selection = $0 } }
    }
}

/// What a brew is made with: three things to see at once, and their small print when it is wanted.
struct EquipmentBlock: View {
    let choices: SetupChoices
    @Environment(\.dynamicTypeSize) private var type
    @State private var isOpen = false
    var body: some View {
        let s = choices.setup.wrappedValue, g = choices.library.grinder(choices.grinder.wrappedValue)
        let ofGrinder = [g.map { $0.name.contains(s.burrs ?? "") } ?? false ? nil : s.burrs, s.speed.map { "\(Say.number($0, 0)) rpm" }, s.slowFeeding.map { ["slow feeding", $0.setting].compactMap { $0 }.joined(separator: " ") }].compactMap { $0 }.joined(separator: ", ")
        Block("made with") {
            VStack(alignment: .leading, spacing: 8) {
                DialRow { isLarge in
                    EquipmentTile(kind: .grinder, selection: choices.pickGrinder, detail: ofGrinder.isEmpty ? nil : ofGrinder, isWide: isLarge)
                    EquipmentTile(kind: .brewer, selection: choices.pickBrewer, detail: choices.isShot == true ? choices.library.brewer(choices.brewer.wrappedValue)?.basket : s.filter, isShot: choices.isShot, isWide: isLarge)
                    EquipmentTile(kind: .water, selection: choices.pickWater, isWide: isLarge)
                }
                if isOpen { SetupDetails(setup: choices.setup, grinder: g).transition(.opacity) }
            }
        } trailing: {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                HStack(spacing: 6) { Text("burrs, filter, feeding"); Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(isOpen ? 180 : 0)) }.font(.subheadline).foregroundStyle(.quiet).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? "open" : "closed")
        }
    }
}

private struct SetupDetails: View {
    @Binding var setup: Setup
    let grinder: Grinder?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FactFields(fields: [.text("burrs", $setup.burrs), .text("filter", $setup.filter)] + (grinder?.adjustableSpeed == true || setup.speed != nil ? [.number("speed", "rpm", $setup.speed)] : []))
            VStack(alignment: .leading, spacing: 12) {
                Toggle("slow feeding", isOn: Binding(get: { setup.slowFeeding != nil }, set: { on in withAnimation(.snappy) { setup.slowFeeding = on ? SlowFeeding(feeder: grinder?.slowFeeder) : nil } })).tint(.water)
                if setup.slowFeeding != nil {
                    FactFields(fields: [.text("feeder", Binding(get: { setup.slowFeeding?.feeder }, set: { setup.slowFeeding?.feeder = $0 })), .text("feeder setting", Binding(get: { setup.slowFeeding?.setting }, set: { setup.slowFeeding?.setting = $0 })),
                                        .number("beans", "g/s", Binding(get: { setup.slowFeeding?.rate }, set: { setup.slowFeeding?.rate = $0 }))])
                    if setup.slowFeeding?.rate != nil { Toggle("that rate was measured", isOn: Binding(get: { setup.slowFeeding?.rateIsMeasured ?? false }, set: { setup.slowFeeding?.rateIsMeasured = $0 })).tint(.water) }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

/// Choosing equipment also writes its name, its burrs and its filter into the settings.
struct SetupChoices {
    let setup: Binding<Setup>, grinder: Binding<UUID?>, brewer: Binding<UUID?>, water: Binding<UUID?>
    let library: Library
    /// Accessories that are always used come along. A recipe only names what is written into it.
    var isForBrew = false
    /// Only espresso machines are offered for espresso, and only brewers for the rest.
    var isShot: Bool?
    private func swap(_ old: UUID?, _ new: UUID?, in s: inout Setup) {
        guard isForBrew, old != new else { return }
        if let old { s.removeUsual(of: old, from: library.parcel.accessories) }
        if let new { s.addUsual([new], from: library.parcel.accessories) }
    }
    var pickGrinder: Binding<UUID?> { Binding(get: { grinder.wrappedValue }, set: { id in
        let g = library.grinder(id), old = grinder.wrappedValue; grinder.wrappedValue = id
        var s = setup.wrappedValue; swap(old, id, in: &s); s.grinder = g.map { Link(id: $0.id, name: $0.name) }; s.burrs = g?.burrs
        if g?.adjustableSpeed != true { s.speed = nil }
        setup.wrappedValue = s
    }) }
    var pickBrewer: Binding<UUID?> { Binding(get: { brewer.wrappedValue }, set: { id in
        let b = library.brewer(id), old = brewer.wrappedValue; brewer.wrappedValue = id
        var s = setup.wrappedValue; swap(old, id, in: &s); s.brewer = b.map { Link(id: $0.id, name: $0.name) }; if let f = b?.filter { s.filter = f }
        setup.wrappedValue = s
    }) }
    var pickWater: Binding<UUID?> { Binding(get: { water.wrappedValue }, set: { id in water.wrappedValue = id; setup.wrappedValue.water = library.water(id).map { Link(id: $0.id, name: $0.name) } }) }
}

/// Accessories of this brew, one touch each. What always goes with the grinder or the machine is on already.
struct AlsoUsed: View {
    @Binding var setup: Setup
    @Environment(Library.self) private var library
    @State private var isAdding = false
    var body: some View {
        let mine = library.parcel.accessories.filter { a in a.isForBrewing && (!a.isArchived && (a.goesWith.isEmpty || a.goesWith.contains { $0.id == setup.grinder?.id || $0.id == setup.brewer?.id }) || setup.uses(a)) }
        // Used once and deleted since.
        let gone = setup.accessories.filter { u in !mine.contains { $0.id == u.id } }
        if !library.parcel.accessories.filter({ $0.isForBrewing && !$0.isArchived }).isEmpty || !gone.isEmpty {
            Block("also used") {
                FlowRow {
                    ForEach(mine) { a in
                        let isOn = setup.uses(a), s = a.use == .slowFeeder ? setup.slowFeeding?.setting : a.setting
                        Button([a.name, isOn ? s : nil].compactMap { $0 }.joined(separator: ", ")) { withAnimation(.snappy) { if isOn { setup.remove(a) } else { setup.add(a) } } }
                            .buttonStyle(ChipButton(isOn: isOn, rest: Theme.block)).accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    ForEach(gone, id: \.self) { u in Button(u.words) { withAnimation(.snappy) { setup.accessories.removeAll { $0 == u } } }.buttonStyle(ChipButton(isOn: true, rest: Theme.block)) }
                    Button { isAdding = true } label: { Label("another", systemImage: "plus") }.buttonStyle(WaitingChip()).accessibilityLabel("add an accessory")
                }
            }
            .sheet(isPresented: $isAdding) { AddEquipment(only: .accessory) { id in if let a = library.accessory(id), a.isForBrewing { setup.add(a) } } }
        }
    }
}
