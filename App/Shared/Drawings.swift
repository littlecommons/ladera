import Devices
import Model
import SwiftUI

/// The things people brew with, drawn as one family. Each is 64 by 64, seen from the side that tells most and a little from above.
/// The line is always 2 wide. Dark parts are the water's colour, glass, steel and porcelain are paper, wood and shade are the coffee's tone.
nonisolated struct Drawing: Sendable {
    enum Tone { case dark, light, warm }
    struct Part { var path: Path, fill: Tone?, line: CGFloat, isInk = true, cap = CGLineCap.round }
    var parts: [Part] = []
    static let weight: CGFloat = 2

    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    mutating func shape(_ fill: Tone?, _ make: (inout Path) -> Void) { var x = Path(); make(&x); parts.append(Part(path: x, fill: fill, line: Self.weight)) }
    mutating func box(_ fill: Tone?, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) { shape(fill) { $0.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r)) } }
    mutating func oval(_ fill: Tone?, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) { shape(fill) { $0.addEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) } }
    mutating func line(_ make: (inout Path) -> Void) { shape(nil, make) }
    /// A bent bar with an outline: a handle, a pipe, a lever.
    mutating func bar(_ fill: Tone, _ width: CGFloat, _ make: (inout Path) -> Void) {
        var x = Path(); make(&x)
        parts.append(Part(path: x.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)), fill: fill, line: Self.weight))
    }

    /// A cone with its opening, and ribs that turn.
    private mutating func cone(top y: CGFloat, half w: CGFloat, to bottom: CGFloat, half n: CGFloat) {
        shape(.light) { $0.move(to: Self.p(32 - w, y)); $0.addLine(to: Self.p(32 - n, bottom)); $0.addLine(to: Self.p(32 + n, bottom)); $0.addLine(to: Self.p(32 + w, y)) }
        for (from, to, bend) in [(-0.62, -0.5, 0.0), (-0.12, 0.15, 0.3), (0.42, 0.7, 0.75)] as [(CGFloat, CGFloat, CGFloat)] {
            line { $0.move(to: Self.p(32 + from * w, y + 9)); $0.addQuadCurve(to: Self.p(32 + to * n, bottom - 3), control: Self.p(32 + bend * w * 0.62, (y + bottom) / 2 + 2)) }
        }
        oval(.warm, 32, y, w, w * 0.27)
    }

    static let v60: Drawing = {
        var d = Drawing()
        d.bar(.light, 3.5) { $0.move(to: p(47, 23)); $0.addCurve(to: p(41, 41), control1: p(66, 19), control2: p(62, 42)) }
        d.oval(.light, 32, 50, 20, 5.5)
        d.cone(top: 14, half: 25, to: 49, half: 7)
        return d
    }()
    static let switched: Drawing = {
        var d = Drawing()
        d.bar(.light, 4) { $0.move(to: p(44, 44)); $0.addLine(to: p(58, 40)) }
        d.oval(.dark, 32, 54, 20, 5)
        d.shape(.dark) { $0.move(to: p(18, 38)); $0.addLine(to: p(18, 52)); $0.addQuadCurve(to: p(46, 52), control: p(32, 58)); $0.addLine(to: p(46, 38)); $0.addQuadCurve(to: p(18, 38), control: p(32, 43)) }
        d.cone(top: 12, half: 24, to: 40, half: 9)
        return d
    }()
    static let lever58: Drawing = {
        var d = Drawing()
        d.bar(.dark, 4) { $0.move(to: p(43, 22)); $0.addLine(to: p(53, 6)) }
        d.bar(.warm, 4.5) { $0.move(to: p(47.5, 3.5)); $0.addLine(to: p(58.5, 9.5)) }
        d.bar(.dark, 6) { $0.move(to: p(44, 54)); $0.addLine(to: p(44, 26)); $0.addQuadCurve(to: p(38, 21), control: p(44, 21)); $0.addLine(to: p(23, 21)) }
        d.box(.dark, 7, 53, 48, 7, 3.5)
        d.box(.light, 15, 21, 18, 13, 2)
        d.bar(.warm, 5) { $0.move(to: p(14, 37)); $0.addLine(to: p(4, 40)) }
        d.box(.dark, 13, 34, 22, 5, 2)
        d.oval(.light, 24, 13, 7, 7); d.line { $0.move(to: p(24, 13)); $0.addLine(to: p(27, 10)) }
        d.shape(.light) { $0.move(to: p(17, 44)); $0.addLine(to: p(31, 44)); $0.addLine(to: p(29, 53)); $0.addLine(to: p(19, 53)); $0.closeSubpath() }
        return d
    }()
    static let drum: Drawing = {
        var d = Drawing()
        d.box(.dark, 35, 38, 10, 17, 1)
        d.box(.dark, 11, 54, 42, 6, 3)
        for i in 0..<3 { d.box(.dark, 27 + CGFloat(i % 2), 17 - CGFloat(i) * 4.5, 18 - CGFloat(i % 2) * 2, 5, 2.5) }
        d.box(.warm, 26, 3.5, 20, 4.5, 2)
        d.shape(.dark) { $0.move(to: p(19, 21)); $0.addLine(to: p(49, 21)); $0.addQuadCurve(to: p(49, 43), control: p(57, 32)); $0.addLine(to: p(19, 43)); $0.closeSubpath() }
        d.oval(.light, 18, 32, 7, 11); d.oval(.warm, 18, 32, 2.5, 4)
        d.shape(.light) { $0.move(to: p(18, 47)); $0.addLine(to: p(31, 47)); $0.addLine(to: p(30, 54)); $0.addLine(to: p(19, 54)); $0.closeSubpath() }
        return d
    }()
    static let scale: Drawing = {
        var d = Drawing()
        d.box(.dark, 5, 41, 54, 11, 4)
        d.shape(.light) { $0.move(to: p(16, 21)); $0.addLine(to: p(48, 21)); $0.addQuadCurve(to: p(52, 24), control: p(51, 21)); $0.addLine(to: p(59, 42)); $0.addQuadCurve(to: p(56, 46), control: p(60, 46)); $0.addLine(to: p(8, 46)); $0.addQuadCurve(to: p(5, 42), control: p(4, 46)); $0.addLine(to: p(12, 24)); $0.addQuadCurve(to: p(16, 21), control: p(13, 21)) }
        d.shape(.dark) { $0.move(to: p(16, 34)); $0.addLine(to: p(48, 34)); $0.addLine(to: p(50, 42)); $0.addLine(to: p(14, 42)); $0.closeSubpath() }
        for x in [24, 32, 40] as [CGFloat] { d.parts.append(Part(path: Path { $0.move(to: p(x, 36.5)); $0.addLine(to: p(x, 39.5)) }, fill: nil, line: 2.4, isInk: false)) }
        return d
    }()
    static let kettle: Drawing = {
        var d = Drawing()
        d.bar(.warm, 4.5) { $0.move(to: p(46, 28)); $0.addLine(to: p(55, 28)); $0.addQuadCurve(to: p(59, 33), control: p(60, 28)); $0.addLine(to: p(56, 47)) }
        d.bar(.dark, 4) { $0.move(to: p(22, 51)); $0.addCurve(to: p(11, 32), control1: p(10, 52), control2: p(14, 42)); $0.addQuadCurve(to: p(3, 23), control: p(9, 23)) }
        d.shape(.dark) { $0.move(to: p(22, 23)); $0.addLine(to: p(17, 54)); $0.addQuadCurve(to: p(51, 54), control: p(34, 62)); $0.addLine(to: p(46, 23)) }
        d.oval(.light, 34, 23, 12, 4)
        d.oval(.warm, 34, 15.5, 3.5, 3.5)
        return d
    }()

    /// Nil while there is no drawing for it yet.
    static func of(_ item: any Item) -> Drawing? {
        if let d = item as? Device { return d.model.weighs ? scale : nil }
        if let a = item as? Accessory { return a.use == .kettle ? kettle : nil }
        let known = (item as? Brewer)?.model ?? (item as? Grinder)?.model ?? item.title
        if known.hasPrefix("Hario V60") { return v60 }
        if known.hasPrefix("Hario Switch") { return switched }
        if known.hasPrefix("Flair 58") { return lever58 }
        return known == "DF83V" ? drum : nil
    }
}

struct DrawingView: View {
    let drawing: Drawing
    var body: some View {
        Canvas { c, size in
            let s = min(size.width, size.height) / 64
            c.translateBy(x: (size.width - 64 * s) / 2, y: (size.height - 64 * s) / 2); c.scaleBy(x: s, y: s)
            for q in drawing.parts {
                if let f = q.fill { c.fill(q.path, with: .color(f == .dark ? Theme.water : f == .light ? Self.light : Self.warm)) }
                c.stroke(q.path, with: .color(q.isInk ? Theme.ink : Theme.onWater), style: StrokeStyle(lineWidth: q.line, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
    /// Porcelain and glass stay lighter than the block behind them, also in the dark.
    private static let light = Theme.pair(0xF9F3DC, 0x6E6B48)
    private static let warm = Theme.pair(0xC9A65A, 0xA8803F)
}

/// The drawing of a thing, or its plain sign.
struct ThingPicture: View {
    let item: any Item
    let size: CGFloat
    var body: some View {
        if let d = Drawing.of(item) { DrawingView(drawing: d).frame(width: size, height: size) }
        else { EquipmentShape(item).fill(.water, style: FillStyle(eoFill: true)).frame(width: size * 0.75, height: size * 0.75).frame(width: size, height: size).accessibilityHidden(true) }
    }
}
