import SwiftUI

/// How every drawing of equipment looks. To change the style of all of them, change it here; `Drawings.swift` only has the outlines.
nonisolated enum DrawingStyle {
    /// Of 64. The drawings are 64 by 64.
    static let line: CGFloat = 2
    static let ink = Theme.ink
    /// Dark plastic and painted metal.
    static let dark = Theme.water
    /// Porcelain, glass and steel. Lighter than the block behind them, also in the dark.
    static let light = Theme.pair(0xF9F3DC, 0x6E6B48)
    /// Wood, coffee, and the inside of a brewer.
    static let warm = Theme.pair(0xC9A65A, 0xA8803F)
    /// How large they are in a list, where something new is chosen, and on a thing's own page.
    static let row: CGFloat = 52, pick: CGFloat = 46, page: CGFloat = 104, tile: CGFloat = 40
}

/// One thing, seen from the side that tells most and a little from above, standing on 60.
nonisolated struct Drawing: Sendable {
    enum Tone { case dark, light, warm }
    struct Part { var path: Path, fill: Tone?, isPale = false }
    private(set) var parts: [Part] = []

    init(_ make: (inout Drawing) -> Void) { make(&self) }

    mutating func shape(_ fill: Tone?, _ make: (inout Path) -> Void) { var x = Path(); make(&x); parts.append(Part(path: x, fill: fill)) }
    mutating func box(_ fill: Tone?, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 2) { shape(fill) { $0.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r)) } }
    mutating func oval(_ fill: Tone?, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) { shape(fill) { $0.addEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) } }
    mutating func poly(_ fill: Tone?, _ points: (CGFloat, CGFloat)...) { shape(fill) { p in p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); p.closeSubpath() } }
    /// Points with straight lines between them.
    mutating func line(_ points: (CGFloat, CGFloat)...) { shape(nil) { p in p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) } }
    /// Short pale strokes on something dark, such as the numbers of a display.
    mutating func pale(_ points: (CGFloat, CGFloat)...) { var x = Path(); x.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); parts.append(Part(path: x, fill: nil, isPale: true)) }
    mutating func pale(_ path: Path) { parts.append(Part(path: path, fill: nil, isPale: true)) }
    /// A bent bar with an outline: a handle, a pipe, a lever.
    mutating func bar(_ fill: Tone, _ width: CGFloat, _ make: (inout Path) -> Void) {
        var x = Path(); make(&x)
        parts.append(Part(path: x.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)).normalized(eoFill: false), fill: fill))
    }
    mutating func bar(_ fill: Tone, _ width: CGFloat, _ points: (CGFloat, CGFloat)...) { bar(fill, width) { p in p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) } }
    /// Something round that stands: straight sides, a round bottom, and its opening when `inside` is given.
    mutating func tub(_ fill: Tone, _ x: CGFloat, _ top: CGFloat, _ half: CGFloat, to bottom: CGFloat, _ foot: CGFloat, inside: Tone? = nil) {
        shape(fill) { p in
            p.move(to: CGPoint(x: x - half, y: top)); p.addLine(to: CGPoint(x: x - foot, y: bottom))
            p.addQuadCurve(to: CGPoint(x: x + foot, y: bottom), control: CGPoint(x: x, y: bottom + foot * 0.45))
            p.addLine(to: CGPoint(x: x + half, y: top)); p.closeSubpath()
        }
        if let inside { oval(inside, x, top, half, half * 0.26) }
    }
}

struct DrawingView: View {
    let drawing: Drawing
    var body: some View {
        Canvas { c, size in
            let s = min(size.width, size.height) / 64
            c.translateBy(x: (size.width - 64 * s) / 2, y: (size.height - 64 * s) / 2); c.scaleBy(x: s, y: s)
            for q in drawing.parts {
                if let f = q.fill { c.fill(q.path, with: .color(f == .dark ? DrawingStyle.dark : f == .light ? DrawingStyle.light : DrawingStyle.warm)) }
                c.stroke(q.path, with: .color(q.isPale ? Theme.onWater : DrawingStyle.ink), style: StrokeStyle(lineWidth: DrawingStyle.line, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
