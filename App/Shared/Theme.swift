import Model
import SwiftUI

/// The app's colours. The brew screen is made of `field` and `water`; everything else sits on `paper`.
/// To give the app another character, change them here.
nonisolated enum Theme {
    static let field = pair(0xEBDD9C, 0x232413)
    /// The field on pages with a lot to read. In the dark it is lighter, so that blocks stay blocks.
    static let block = pair(0xEBDD9C, 0x35351F)
    static let water = pair(0x1E5C5A, 0x7CC3B4)
    static let ink = pair(0x1E2A26, 0xF3ECCF)
    static let quiet = pair(0x55604F, 0xB9B493)
    static let soft = pair(0xD8C67C, 0x4A4926)
    static let paper = pair(0xF9F3DC, 0x171810)
    /// Behind a cut-out that is too pale or too dark for the field.
    static let shelf = pair(0xC9B566, 0x7D784E)
    static let onWater = pair(0xF9F3DC, 0x12211E)
    static let alert = pair(0xB93428, 0xFF8A70)
    static let line = pair(0xDDD3AE, 0x3A3A24)
    /// Only to tell brews apart in a comparison.
    static let plum = pair(0x9A3F6E, 0xE39AC0)

    /// SwiftUI works colours out on whatever thread it draws on, so this must not belong to the main one.
    nonisolated static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { @Sendable in $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
    nonisolated private static func ui(_ v: UInt32) -> UIColor { UIColor(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1) }

    static let edge: CGFloat = 16
}

extension ShapeStyle where Self == Color {
    static var field: Color { Theme.field }
    static var water: Color { Theme.water }
    static var ink: Color { Theme.ink }
    static var quiet: Color { Theme.quiet }
    static var soft: Color { Theme.soft }
    static var paper: Color { Theme.paper }
    static var onWater: Color { Theme.onWater }
    static var alert: Color { Theme.alert }
    static var hair: Color { Theme.line }
    static var plum: Color { Theme.plum }
}

extension Font {
    /// Fixed size, for the brew screen, where the size comes from the screen itself.
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif).monospacedDigit() }
    /// Grows with the person's text size.
    static func serif(_ style: Font.TextStyle) -> Font { .system(style, design: .serif, weight: .medium).monospacedDigit() }
}

enum Titles {
    /// Page titles in the app's own type. SwiftUI has no setting for them.
    static func dress() {
        func serif(_ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont { UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withDesign(.serif)!, size: size)) }
        let ink = UIColor(Theme.ink)
        for (isEdge, a) in [(false, UINavigationBarAppearance()), (true, UINavigationBarAppearance())] {
            if isEdge { a.configureWithTransparentBackground() } else { a.configureWithDefaultBackground() }
            a.largeTitleTextAttributes = [.font: serif(36, .largeTitle), .foregroundColor: ink]
            a.titleTextAttributes = [.font: serif(18, .headline), .foregroundColor: ink]
            if isEdge { UINavigationBar.appearance().scrollEdgeAppearance = a } else { UINavigationBar.appearance().standardAppearance = a; UINavigationBar.appearance().compactAppearance = a }
        }
    }
}

/// The name, contact and page all come from Brand.xcconfig.
enum Brand {
    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    static let name = info("CFBundleDisplayName")
    static let contact = info("BrandContact") + "@littlecommons.org"
    static let site = URL(string: "https://littlecommons.org")!
    static let page = site.appending(path: info("BrandPage"))
    static let version = info("CFBundleShortVersionString")
}

// MARK: - Building blocks

/// A section on a page: a serif heading and what belongs to it.
struct Block<Content: View, Trailing: View>: View {
    let title: String
    let content: Content
    let trailing: Trailing
    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.title = title; self.content = content(); self.trailing = trailing() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.serif(.title3)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one important button of a screen.
struct BigButton: ButtonStyle {
    var isQuiet = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.serif(.title3))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .foregroundStyle(isQuiet ? Theme.ink : Theme.onWater)
            .background(isQuiet ? Theme.field : Theme.water, in: .rect(cornerRadius: 18))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Small round-ended button for choices and secondary actions.
struct ChipButton: ButtonStyle {
    var isOn = false
    /// What it's filled with when it isn't chosen.
    var rest = Theme.field
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? Theme.onWater : Theme.ink)
            .background(isOn ? Theme.water : rest, in: .rect(cornerRadius: 14))
            .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
            .contentShape(.rect)
    }
}

/// Says that no coffee was made. It goes with every simulated number and graph.
struct SimulatedTag: View {
    var body: some View {
        Label("simulated", systemImage: "theatermasks").font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(.paper).background(.ink, in: .capsule)
    }
}

struct EmptyState: View {
    let title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.serif(.title2))
            Text(text).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A page of the app: paper behind it, one column that doesn't get too wide.
    func page() -> some View { foregroundStyle(.ink).background(.paper).scrollContentBackground(.hidden) }
    func column(_ width: CGFloat = 680) -> some View { padding(.horizontal, Theme.edge).frame(maxWidth: width).frame(maxWidth: .infinity) }
}

// MARK: - Words for numbers

enum Say {
    /// Keeps a number and its unit on one line.
    static func kept(_ s: String) -> String { s.replacing(/(\d%?) (cm|mm|g|ml|bar|s|°C|clicks)\b/) { "\($0.1)\u{00A0}\($0.2)" }.replacing(/(\d)–(\d)/) { "\($0.1)\u{2060}–\u{2060}\($0.2)" } }
    static func number(_ v: Double, _ digits: Int = 1) -> String { v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never)) }
    /// Always one decimal, everywhere.
    static func flow(_ v: Double) -> String { (abs(v) < 0.05 ? 0 : v).formatted(.number.precision(.fractionLength(1))) }
    /// What a scale said: always to a tenth of a gram.
    static func weight(_ v: Double) -> String { (abs(v) < 0.05 ? 0 : v).formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
    static func grams(_ v: Double) -> String { "\(number(v)) g" }
    static func clock(_ s: Double) -> String { let t = Int(max(s, 0).rounded(.down)); return "\(t / 60):\(t % 60 < 10 ? "0" : "")\(t % 60)" }
    /// A day has no hour, so it says none.
    static func day(_ d: Day) -> String { d == .today ? "today" : day(d.date) }
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "today, \(d.formatted(date: .omitted, time: .shortened))".lowercased() }
        if Calendar.current.isDateInYesterday(d) { return "yesterday" }
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return (sameYear ? d.formatted(.dateTime.day().month(.abbreviated)) : d.formatted(.dateTime.day().month(.abbreviated).year())).lowercased()
    }
}
