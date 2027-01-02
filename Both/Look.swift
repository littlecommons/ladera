import Model
import SwiftUI

// Everything in this folder belongs to the app and to its widgets.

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
    /// The lines of a graph. Weight is `water`.
    static let pressure = pair(0x95450F, 0xF0A868)
    static let flow = pair(0x2B5BA8, 0x93B8F5)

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
    static var block: Color { Theme.block }
}

extension Font {
    /// Fixed size, for the brew screen, where the size comes from the screen itself.
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif).monospacedDigit() }
    /// Grows with the person's text size.
    static func serif(_ style: Font.TextStyle) -> Font { .system(style, design: .serif, weight: .medium).monospacedDigit() }
}

// MARK: - Words for numbers

enum Say {
    /// Keeps a number and its unit on one line.
    static func kept(_ s: String) -> String { s.replacing(/(\d%?) (cm|mm|g|ml|bar|s|°C|clicks|clics)\b/) { "\($0.1)\u{00A0}\($0.2)" }.replacing(/(\d)–(\d)/) { "\($0.1)\u{2060}–\u{2060}\($0.2)" } }
    static func number(_ v: Double, _ digits: Int = 1) -> String { v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never)) }
    /// Always one decimal, everywhere.
    static func flow(_ v: Double) -> String { (abs(v) < 0.05 ? 0 : v).formatted(.number.precision(.fractionLength(1))) }
    /// What a scale said: always to a tenth of a gram.
    static func weight(_ v: Double) -> String { (abs(v) < 0.05 ? 0 : v).formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
    static func grams(_ v: Double) -> String { "\(number(v)) g" }
    static func clock(_ s: Double) -> String { let t = Int(max(s, 0).rounded(.down)); return "\(t / 60):\(t % 60 < 10 ? "0" : "")\(t % 60)" }
    /// A sentence with one part of it underlined, wherever that part stands in this language.
    static func underlined(_ part: String, in words: String) -> Text {
        var t = AttributedString(words)
        if let r = t.range(of: part, options: .backwards) { t[r].underlineStyle = .single }
        return Text(t)
    }
    /// A day has no hour, so it says none.
    static func day(_ d: Day) -> String { d == .today ? tr("today") : day(d.date) }
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return tr("today, \(d.formatted(date: .omitted, time: .shortened))").lowercased() }
        if Calendar.current.isDateInYesterday(d) { return tr("yesterday") }
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return (sameYear ? d.formatted(.dateTime.day().month(.abbreviated)) : d.formatted(.dateTime.day().month(.abbreviated).year())).lowercased()
    }
}
