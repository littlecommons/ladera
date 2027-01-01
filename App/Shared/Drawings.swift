import Model
import SwiftUI

/// The outlines. Drawn for this app from written descriptions of what gives each thing away; no logos, and nothing traced.
/// Things that look the same from a distance share one. A plain one of each kind stands for everything else.
nonisolated extension Drawing {
    // MARK: Brewers

    private mutating func handle(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat, _ reach: CGFloat, to end: CGFloat, _ tone: Tone = .light) {
        bar(tone, 3.5) { $0.move(to: CGPoint(x: x, y: y)); $0.addCurve(to: CGPoint(x: end, y: y + height), control1: CGPoint(x: x + reach, y: y - 3), control2: CGPoint(x: x + reach - 3, y: y + height + 2)) }
    }
    /// A cone with its opening, and ribs that turn when it has them.
    private mutating func cone(top y: CGFloat, half w: CGFloat, to bottom: CGFloat, half n: CGFloat, ribs: Bool = true) {
        shape(.light) { $0.addLines([CGPoint(x: 32 - w, y: y), CGPoint(x: 32 - n, y: bottom), CGPoint(x: 32 + n, y: bottom), CGPoint(x: 32 + w, y: y)]) }
        if ribs {
            for (from, to, bend) in [(-0.62, -0.5, 0.0), (-0.12, 0.15, 0.3), (0.42, 0.7, 0.75)] as [(CGFloat, CGFloat, CGFloat)] {
                shape(nil) { $0.move(to: CGPoint(x: 32 + from * w, y: y + 9)); $0.addQuadCurve(to: CGPoint(x: 32 + to * n, y: bottom - 3), control: CGPoint(x: 32 + bend * w * 0.62, y: (y + bottom) / 2 + 2)) }
            }
        }
        oval(.warm, 32, y, w, w * 0.27)
    }
    static let v60 = Drawing { d in d.handle(47, 23, 18, 19, to: 41); d.oval(.light, 32, 51, 20, 5.5); d.cone(top: 14, half: 25, to: 50, half: 7) }
    static let dripper = Drawing { d in d.handle(47, 23, 18, 19, to: 41); d.oval(.light, 32, 51, 20, 5.5); d.cone(top: 14, half: 25, to: 50, half: 7, ribs: false) }
    static let valve = Drawing { d in
        d.bar(.light, 4, (44, 47), (58, 43)); d.oval(.dark, 32, 54, 20, 5); d.tub(.dark, 32, 40, 14, to: 52, 14, inside: .dark); d.cone(top: 12, half: 24, to: 41, half: 8)
    }
    static let wave = Drawing { d in
        d.handle(49, 23, 17, 17, to: 45); d.oval(.light, 32, 51, 21, 5.5); d.tub(.light, 32, 17, 24, to: 46, 15)
        for (y, w) in [(29, 19.5), (37, 16.8)] as [(CGFloat, CGFloat)] { d.shape(nil) { $0.move(to: CGPoint(x: 32 - w, y: y)); $0.addQuadCurve(to: CGPoint(x: 32 + w, y: y), control: CGPoint(x: 32, y: y + 9)) } }
        d.oval(.warm, 32, 17, 24, 6.5)
    }
    static let hourglass = Drawing { d in
        d.shape(.light) { p in
            p.move(to: CGPoint(x: 13, y: 9)); p.addLine(to: CGPoint(x: 27, y: 30)); p.addCurve(to: CGPoint(x: 11, y: 52), control1: CGPoint(x: 27, y: 36), control2: CGPoint(x: 13, y: 42)); p.addQuadCurve(to: CGPoint(x: 18, y: 60), control: CGPoint(x: 10, y: 60))
            p.addLine(to: CGPoint(x: 46, y: 60)); p.addQuadCurve(to: CGPoint(x: 53, y: 52), control: CGPoint(x: 54, y: 60)); p.addCurve(to: CGPoint(x: 37, y: 30), control1: CGPoint(x: 51, y: 42), control2: CGPoint(x: 37, y: 36)); p.addLine(to: CGPoint(x: 51, y: 9))
        }
        d.shape(.warm) { p in
            p.move(to: CGPoint(x: 12, y: 49)); p.addLine(to: CGPoint(x: 52, y: 49)); p.addQuadCurve(to: CGPoint(x: 46, y: 60), control: CGPoint(x: 55, y: 60)); p.addLine(to: CGPoint(x: 18, y: 60)); p.addQuadCurve(to: CGPoint(x: 12, y: 49), control: CGPoint(x: 9, y: 60))
        }
        d.box(.warm, 23, 25, 18, 10, 3); d.oval(.dark, 32, 30, 2, 2); d.oval(.light, 32, 9, 19, 5)
    }
    static let folded = Drawing { d in
        let n = 24, rim = (0..<n).map { i -> CGPoint in let a = Double(i) / Double(n) * 2 * .pi, r = i.isMultiple(of: 2) ? 1 : 0.84; return CGPoint(x: 32 + 26 * r * cos(a), y: 15 + 7.5 * r * sin(a)) }
        d.oval(.light, 32, 53, 14, 4.5)
        d.shape(.light) { $0.addLines([CGPoint(x: 6, y: 15), CGPoint(x: 24, y: 53), CGPoint(x: 40, y: 53), CGPoint(x: 58, y: 15)]) }
        for (i, x) in [(10, 27), (8, 29.6), (6, 32), (4, 34.4), (2, 37)] as [(Int, CGFloat)] { d.shape(nil) { $0.addLines([rim[i], CGPoint(x: x, y: 51)]) } }
        d.shape(.warm) { $0.addLines(rim); $0.closeSubpath() }
    }
    static let wedge = Drawing { d in
        d.handle(50, 23, 17, 16, to: 46); d.oval(.light, 32, 52, 22, 5.5); d.poly(.light, (8, 15), (19, 50), (45, 50), (56, 15))
        for (a, b) in [(20, 25), (32, 32), (44, 39)] as [(CGFloat, CGFloat)] { d.line((a, 26), (b, 39)) }
        d.box(.dark, 25, 43, 14, 6, 2.5); d.oval(.warm, 32, 15, 24, 6.5)
    }
    static let soaker = Drawing { d in
        d.handle(50, 23, 17, 16, to: 47); d.tub(.dark, 32, 47, 18, to: 55, 18); d.tub(.light, 32, 15, 22, to: 47, 15)
        d.shape(.warm) { $0.move(to: CGPoint(x: 14.5, y: 32)); $0.addLine(to: CGPoint(x: 17, y: 47)); $0.addQuadCurve(to: CGPoint(x: 47, y: 47), control: CGPoint(x: 32, y: 53.5)); $0.addLine(to: CGPoint(x: 49.5, y: 32)); $0.closeSubpath() }
        d.oval(.dark, 32, 15, 23, 6); d.oval(.light, 32, 11, 4, 2.5)
    }
    static let plunger = Drawing { d in
        d.handle(43, 48, 7, 12, to: 42); d.tub(.light, 32, 44, 13, to: 57, 12)
        d.box(.dark, 25, 6, 14, 24, 1); d.box(.dark, 20, 3.5, 24, 5, 2); d.box(.light, 22, 17, 20, 25, 1); d.box(.warm, 22, 31, 20, 11, 1); d.box(.dark, 22, 26, 20, 5, 1); d.box(.dark, 14, 41, 36, 5, 2.5)
    }
    static let flatCup = Drawing { d in
        d.tub(.light, 32, 38, 16, to: 54, 13); d.oval(.dark, 32, 38, 27, 6.5); d.tub(.light, 32, 16, 20, to: 38, 16.5)
        for (a, b) in [(20, 22.5), (28, 29), (36, 35), (44, 41.5)] as [(CGFloat, CGFloat)] { d.line((a, 27), (b, 38)) }
        d.oval(.warm, 32, 16, 20, 5.5)
    }

    // MARK: Espresso machines

    private mutating func cup(_ x: CGFloat, _ y: CGFloat, to bottom: CGFloat) { tub(.light, x, y, 6.5, to: bottom, 4.5) }
    static let bigLever = Drawing { d in
        d.bar(.dark, 4, (43, 22), (53, 6)); d.bar(.warm, 4.5, (47.5, 3.5), (58.5, 9.5))
        d.bar(.dark, 6) { $0.move(to: CGPoint(x: 44, y: 54)); $0.addLine(to: CGPoint(x: 44, y: 26)); $0.addQuadCurve(to: CGPoint(x: 38, y: 21), control: CGPoint(x: 44, y: 21)); $0.addLine(to: CGPoint(x: 23, y: 21)) }
        d.box(.dark, 7, 53, 48, 7, 3.5); d.box(.light, 15, 21, 18, 13); d.bar(.warm, 5, (14, 37), (4, 40)); d.box(.dark, 13, 34, 22, 5)
        d.oval(.light, 24, 13, 7, 7); d.line((24, 13), (27, 10)); d.cup(24, 44, to: 52)
    }
    static let archLever = Drawing { d in
        d.oval(.dark, 30, 55, 24, 5.5); d.oval(.light, 30, 54.5, 15, 2.6)
        d.bar(.dark, 5, (42, 53), (42, 22)); d.box(.light, 17, 20, 15, 15); d.bar(.dark, 4, (24.5, 20), (24.5, 12)); d.box(.dark, 14.5, 34, 20, 5); d.bar(.warm, 4.5, (13, 37), (5, 39))
        d.bar(.dark, 5) { $0.move(to: CGPoint(x: 42, y: 22)); $0.addCurve(to: CGPoint(x: 14, y: 9), control1: CGPoint(x: 42, y: 4), control2: CGPoint(x: 26, y: 2)) }
        d.bar(.warm, 5.5, (13, 9.5), (5, 15)); d.cup(24.5, 44, to: 52)
    }
    /// A box with an opening for the cup. What is on its front makes the difference.
    private mutating func machine(_ x: CGFloat, _ w: CGFloat, top: CGFloat = 12, corner r: CGFloat = 4, group: CGFloat? = nil, pipe: Bool = true) {
        let m = group ?? x + w / 2
        if pipe { bar(.light, 2.6) { $0.move(to: CGPoint(x: x + w - 2, y: 30)); $0.addQuadCurve(to: CGPoint(x: x + w + 5, y: 35), control: CGPoint(x: x + w + 5, y: 30)); $0.addLine(to: CGPoint(x: x + w + 4, y: 47)) } }
        box(.light, x, top, w, 60 - top, r); box(.dark, x + 4, 30, w - 8, 23)
        box(.light, m - 5, 28, 10, 6, 1.5); bar(.warm, 4.5, (m, 38), (m, 41)); box(.light, m - 8, 34, 16, 4.5, 1.5); cup(m, 45, to: 52)
    }
    private mutating func beans(_ x: CGFloat, _ y: CGFloat) { poly(.light, (x - 9, y - 11), (x - 6.5, y), (x + 6.5, y), (x + 9, y - 11)); poly(.warm, (x - 8, y - 6), (x - 6.5, y), (x + 6.5, y), (x + 8, y - 6)); box(.dark, x - 10, y - 14, 20, 4, 1.5) }
    static let slimBox = Drawing { d in d.machine(17, 28, top: 11, corner: 8); for x in [24, 31, 38] as [CGFloat] { d.oval(.dark, x, 21, 1.4, 1.4) } }
    static let plainBox = Drawing { d in d.machine(13, 36, top: 12); d.oval(.dark, 23, 21, 1.5, 1.5); d.oval(.light, 39, 21, 4, 4) }
    static let gaugeBox = Drawing { d in d.beans(19, 17); d.machine(7, 46, top: 17, group: 34); d.oval(.light, 21, 23.5, 4.2, 4.2); d.line((21, 23.5), (22.8, 21.7)); for x in [38, 44] as [CGFloat] { d.oval(.dark, x, 23.5, 1.4, 1.4) } }
    static let screenBox = Drawing { d in d.beans(19, 17); d.machine(7, 46, top: 17, group: 34); d.box(.dark, 20, 20, 20, 7); d.pale((25, 23.5), (35, 23.5)) }
    static let wideBox = Drawing { d in
        d.bar(.light, 2.6) { $0.move(to: CGPoint(x: 10, y: 30)); $0.addQuadCurve(to: CGPoint(x: 4, y: 35), control: CGPoint(x: 4, y: 30)); $0.addLine(to: CGPoint(x: 5, y: 47)) }
        d.machine(9, 46, top: 13); d.box(.dark, 13, 17, 14, 8); d.pale((17, 21), (23, 21)); for x in [34, 41, 48] as [CGFloat] { d.oval(.light, x, 21, 2.4, 2.4) }
    }
    static let rockerBox = Drawing { d in d.machine(15, 33, top: 9, corner: 2); for x in [21, 28.5, 36] as [CGFloat] { d.box(.dark, x, 13, 5.5, 7, 1) }; for x in [23.7, 31.2, 38.7] as [CGFloat] { d.oval(.warm, x, 25, 0.8, 0.8) } }
    static let knobBox = Drawing { d in d.machine(12, 38, top: 9, corner: 2); d.box(.dark, 17, 12.5, 9, 4.5, 1); d.box(.dark, 17, 20, 9, 4.5, 1); d.oval(.dark, 41, 19, 5.5, 5.5); d.pale((41, 19), (41, 16.5)) }
    static let paddle = Drawing { d in
        d.box(.light, 11, 14, 42, 46, 3); d.box(.dark, 15, 32, 34, 21); d.bar(.warm, 4.5, (10, 22), (6, 22)); d.bar(.warm, 4.5, (54, 22), (58, 22))
        d.oval(.light, 19, 24, 3.4, 3.4); d.oval(.light, 45, 24, 3.4, 3.4); d.bar(.warm, 4, (32, 14), (40, 6)); d.box(.light, 25, 16, 14, 18, 3); d.oval(.light, 32, 24, 5, 5)
        d.bar(.warm, 4.5, (32, 40), (32, 43)); d.box(.light, 23, 34, 18, 5, 1.5); d.cup(32, 46, to: 52)
    }
    static let tablet = Drawing { d in
        d.box(.dark, 10, 5, 42, 23, 3); d.box(.light, 14, 9, 34, 15, 1); d.shape(nil) { $0.move(to: CGPoint(x: 18, y: 20)); $0.addCurve(to: CGPoint(x: 44, y: 17), control1: CGPoint(x: 26, y: 20), control2: CGPoint(x: 25, y: 7)) }
        d.box(.dark, 16, 28, 30, 11, 2); d.box(.dark, 34, 39, 12, 15, 1); d.box(.dark, 12, 54, 38, 6, 2); d.bar(.warm, 4.5, (15, 43), (7, 44)); d.box(.light, 15, 39, 16, 5, 1.5); d.cup(23, 47, to: 53)
    }
    static let robot = Drawing { d in
        for s in [-1, 1] as [CGFloat] {
            d.bar(.dark, 4, (32 + s * 8, 38), (32 + s * 14, 56)); d.bar(.light, 4.5, (32 + s * 9, 22), (32 + s * 22, 17), (32 + s * 24, 31))
            d.bar(.warm, 4, (32 + s * 24, 32), (32 + s * 24, 37))
        }
        d.box(.dark, 11, 55, 42, 5, 2.5); d.shape(.light) { $0.move(to: CGPoint(x: 21, y: 38)); $0.addLine(to: CGPoint(x: 21, y: 18)); $0.addCurve(to: CGPoint(x: 43, y: 18), control1: CGPoint(x: 21, y: 3), control2: CGPoint(x: 43, y: 3)); $0.addLine(to: CGPoint(x: 43, y: 38)); $0.closeSubpath() }
        d.oval(.dark, 32, 19, 5, 5); d.pale((32, 19), (34, 17)); d.bar(.warm, 4.5, (32, 40), (32, 43)); d.box(.dark, 20, 35, 24, 5); d.cup(32, 47, to: 54)
    }

    // MARK: Grinders

    private mutating func bellows(_ x: CGFloat, _ y: CGFloat, _ n: Int, half w: CGFloat = 9) {
        for i in 0..<n { let inset: CGFloat = i.isMultiple(of: 2) ? 0 : 1; box(.dark, x - w + inset, y - CGFloat(i + 1) * 4.5, (w - inset) * 2, 5.5, 2.5) }
        box(.warm, x - w - 1, y - CGFloat(n) * 4.5 - 4.5, w * 2 + 2, 5, 2)
    }
    private mutating func lying(neck: CGFloat, dial: CGFloat) {
        box(.dark, 36, 38, neck, 17, 1); box(.dark, 11, 54, 42, 6, 3)
        shape(.dark) { $0.move(to: CGPoint(x: 18, y: 21)); $0.addLine(to: CGPoint(x: 46, y: 21)); $0.addCurve(to: CGPoint(x: 46, y: 43), control1: CGPoint(x: 55.5, y: 21), control2: CGPoint(x: 55.5, y: 43)); $0.addLine(to: CGPoint(x: 18, y: 43)); $0.closeSubpath() }
        oval(.light, 18, 32, 7, 11); oval(.warm, 18, 32, dial, dial * 1.6); cup(24.5, 47, to: 53)
    }
    static let drum = Drawing { d in d.bellows(36, 21.5, 3); d.lying(neck: 10, dial: 2.5) }
    static let dialDrum = Drawing { d in d.box(.warm, 28, 14, 16, 8, 2); d.lying(neck: 6, dial: 4.5) }
    /// A thick tube that leans over its cup.
    private mutating func leaning(_ top: (inout Drawing) -> Void) {
        box(.dark, 9, 54, 46, 6, 3); bar(.light, 5, (28, 31), (18, 37)); top(&self)
        poly(.dark, (22.5, 20), (43.5, 14.5), (52, 54), (31, 54)); poly(.light, (25, 31.5), (46, 26), (47.2, 31.5), (26.2, 37)); cup(17.5, 45, to: 53)
    }
    static let leaningTube = Drawing { d in d.leaning { $0.poly(.warm, (22, 14.5), (41, 9.5), (43.5, 14.5), (22.5, 20)) } }
    static let leaningBellows = Drawing { d in d.leaning { $0.poly(.dark, (21, 11.5), (39, 7), (41.5, 14.8), (24, 19.5)); $0.line((22.5, 15.5), (40, 11)); $0.poly(.warm, (19, 7.5), (38, 2.5), (39.5, 7), (20.5, 12)) } }
    static let egg = Drawing { d in
        d.box(.warm, 10, 54, 44, 6, 2); d.bar(.dark, 5, (27, 33), (19, 38))
        d.shape(.dark) { $0.move(to: CGPoint(x: 33, y: 54)); $0.addCurve(to: CGPoint(x: 23, y: 21), control1: CGPoint(x: 26, y: 44), control2: CGPoint(x: 22, y: 32)); $0.addLine(to: CGPoint(x: 45, y: 16)); $0.addCurve(to: CGPoint(x: 51, y: 54), control1: CGPoint(x: 52, y: 28), control2: CGPoint(x: 54, y: 42)); $0.closeSubpath() }
        d.shape(.light) { $0.move(to: CGPoint(x: 22, y: 21.5)); $0.addCurve(to: CGPoint(x: 46, y: 15.5), control1: CGPoint(x: 18, y: 5), control2: CGPoint(x: 38, y: 0)); $0.closeSubpath() }
        d.cup(18.5, 45, to: 53)
    }
    static let funnel = Drawing { d in
        d.poly(.light, (14, 9), (21, 27), (43, 27), (50, 9)); d.poly(.warm, (17, 16.5), (21, 27), (43, 27), (47, 16.5)); d.box(.dark, 12, 5, 40, 5, 2.5)
        d.box(.dark, 17, 26, 30, 34, 4); d.box(.light, 22, 40, 20, 16, 2); d.box(.warm, 22, 49, 20, 7, 1); d.bar(.light, 3.5, (47, 34), (51, 34))
    }
    static let block = Drawing { d in d.box(.dark, 33, 36, 17, 19, 1); d.box(.dark, 10, 54, 44, 6, 2); d.box(.warm, 21, 9, 22, 5, 2); d.box(.dark, 10, 13, 44, 25, 3); d.oval(.light, 32, 25.5, 8.5, 8.5); d.line((32, 25.5), (32, 19.5)); d.cup(21.5, 44, to: 53) }
    static let slimHopper = Drawing { d in
        d.box(.light, 21, 5, 23, 17, 1); d.box(.warm, 21, 14, 23, 8, 1); d.box(.dark, 19, 3, 27, 4, 1.5); d.poly(.light, (17, 22), (48, 22), (48, 55), (27, 55), (27, 38), (17, 31)); d.poly(.dark, (19, 24.5), (27, 24.5), (27, 34), (19, 29.5))
        d.bar(.dark, 3.5, (26, 43), (13, 43)); d.box(.dark, 14, 54, 38, 6, 2)
    }
    private mutating func crank(from y: CGFloat) { bar(.light, 3.5, (32, y), (32, y - 5), (50, y - 7)); oval(.warm, 53.5, y - 9.5, 4, 5.5) }
    static let handTube = Drawing { d in d.crank(from: 19); d.tub(.dark, 32, 19, 9, to: 57, 9, inside: .dark); d.line((23, 43), (41, 43)) }
    static let handRing = Drawing { d in d.crank(from: 18); d.tub(.dark, 32, 24, 9, to: 57, 9); d.box(.light, 22, 17, 20, 7.5, 2); for x in [27, 32, 37] as [CGFloat] { d.line((x, 20), (x, 21.5)) }; d.line((23, 45), (41, 45)) }
    static let handBand = Drawing { d in d.crank(from: 18); d.tub(.dark, 32, 24, 9, to: 57, 9); d.box(.light, 22, 17, 20, 7.5, 2); for x in [27, 32, 37] as [CGFloat] { d.line((x, 20), (x, 21.5)) }; d.box(.warm, 22, 33, 20, 12, 2) }
    static let handJar = Drawing { d in
        d.crank(from: 18); d.tub(.light, 32, 41, 11, to: 56, 12); d.shape(.warm) { $0.move(to: CGPoint(x: 20.4, y: 50)); $0.addLine(to: CGPoint(x: 20, y: 56)); $0.addQuadCurve(to: CGPoint(x: 44, y: 56), control: CGPoint(x: 32, y: 61.5)); $0.addLine(to: CGPoint(x: 43.6, y: 50)); $0.closeSubpath() }
        d.tub(.dark, 32, 18, 12, to: 41, 12, inside: .light)
    }

    // MARK: Everything else

    static let kettle = Drawing { d in
        d.bar(.warm, 4.5) { $0.move(to: CGPoint(x: 46, y: 28)); $0.addLine(to: CGPoint(x: 55, y: 28)); $0.addQuadCurve(to: CGPoint(x: 59, y: 33), control: CGPoint(x: 60, y: 28)); $0.addLine(to: CGPoint(x: 56, y: 47)) }
        d.bar(.dark, 4) { $0.move(to: CGPoint(x: 22, y: 51)); $0.addCurve(to: CGPoint(x: 11, y: 32), control1: CGPoint(x: 10, y: 52), control2: CGPoint(x: 14, y: 42)); $0.addQuadCurve(to: CGPoint(x: 3, y: 23), control: CGPoint(x: 9, y: 23)) }
        d.tub(.dark, 34, 23, 12, to: 54, 17); d.oval(.light, 34, 23, 12, 4); d.oval(.warm, 34, 15.5, 3.5, 3.5)
    }
    static let feeder = Drawing { d in
        d.tub(.dark, 32, 38, 17, to: 55, 16); d.tub(.light, 32, 13, 15, to: 38, 15)
        d.shape(.warm) { $0.addEllipse(in: CGRect(x: -13, y: -4, width: 26, height: 8), transform: CGAffineTransform(translationX: 32, y: 32).rotated(by: -0.26)) }
        for (x, y) in [(26, 25), (34, 22), (38, 27)] as [(CGFloat, CGFloat)] { d.oval(.warm, x, y, 2.4, 1.8) }
        d.oval(nil, 32, 13, 15, 4); d.oval(.light, 32, 50, 3.6, 3.6)
    }
    static let meter = Drawing { d in d.box(.dark, 18, 5, 28, 55, 7); d.oval(.light, 32, 17, 8, 6.5); d.oval(.warm, 32, 17, 4, 3); d.box(.light, 23, 30, 18, 13); d.line((27, 36.5), (37, 36.5)); d.oval(.light, 32, 51.5, 2.6, 2.6) }
    static let colorMeter = Drawing { d in d.box(.dark, 8, 28, 48, 32, 6); d.tub(.light, 32, 15, 15, to: 28, 15); d.oval(.warm, 32, 15, 15, 4.5); d.box(.light, 14, 36, 22, 14); for x in [19, 25, 31] as [CGFloat] { d.line((x, 45), (x, 41)) }; d.oval(.light, 46, 43, 3.6, 3.6) }
    static let mesh = Drawing { d in
        d.oval(.light, 32, 37, 27, 11); d.oval(.light, 32, 32, 27, 11)
        for (n, a, b) in [(5, 9, 3.6), (10, 19, 7.4)] as [(Int, CGFloat, CGFloat)] { for i in 0..<n { let t = (Double(i) + 0.5) / Double(n) * 2 * .pi; d.oval(.dark, 32 + a * cos(t), 32 + b * sin(t), 0.9, 0.5) } }
    }
    /// The rim, the wall and the holes at the bottom, a little from above.
    static let basket = Drawing { d in
        d.tub(.light, 32, 22, 23, to: 49, 20, inside: .dark); d.oval(nil, 32, 22, 26, 7.4)
        for x in [22, 28.5, 35.5, 42] as [CGFloat] { d.line((x, 45), (x, 47)) }
    }
    static let stepBasket = Drawing { d in
        d.tub(.light, 32, 34, 14.5, to: 53, 13); d.tub(.light, 32, 17, 23, to: 31, 21, inside: .dark); d.oval(nil, 32, 17, 26, 7.4)
        for x in [26, 32, 38] as [CGFloat] { d.line((x, 49), (x, 51)) }
    }
    static let paper = Drawing { d in d.oval(.light, 32, 40, 26, 10.5); d.oval(.light, 32, 35, 26, 10.5); d.shape(.warm) { $0.move(to: CGPoint(x: 45, y: 25.9)); $0.addQuadCurve(to: CGPoint(x: 57.6, y: 33), control: CGPoint(x: 55.5, y: 28)); $0.addQuadCurve(to: CGPoint(x: 45, y: 25.9), control: CGPoint(x: 46.5, y: 32.5)); $0.closeSubpath() } }
    /// Six-sided holes, flattened like the disc they are in.
    static let honeycomb = Drawing { d in
        d.oval(.light, 32, 38, 27, 12); d.oval(.light, 32, 33, 27, 12)
        for (row, count) in [(-1, 4), (0, 5), (1, 4)] as [(Int, Int)] {
            for i in 0..<count {
                let x = 32 + (CGFloat(i) - CGFloat(count - 1) / 2) * 9.4, y = 33 + CGFloat(row) * 5.6
                d.shape(.dark) { p in p.addLines((0..<6).map { k in let a = (Double(k) + 0.5) / 6 * 2 * .pi; return CGPoint(x: x + 3.7 * cos(a), y: y + 2.3 * sin(a)) }); p.closeSubpath() }
            }
        }
    }
    static let distributor = Drawing { d in d.tub(.light, 32, 43, 22, to: 52, 22); d.tub(.dark, 32, 24, 22, to: 42, 22, inside: .dark); for a in [0.5, 1.1667, 1.8333] as [Double] { d.pale((32, 24), (32 + 14 * cos(a * .pi), 24 + 3.6 * sin(a * .pi))) } }
    static let tamper = Drawing { d in d.tub(.light, 32, 48, 19, to: 55, 19, inside: .light); d.bar(.light, 5, (32, 46), (32, 36)); d.shape(.warm) { $0.move(to: CGPoint(x: 27, y: 38)); $0.addCurve(to: CGPoint(x: 32, y: 8), control1: CGPoint(x: 25, y: 26), control2: CGPoint(x: 15, y: 8)); $0.addCurve(to: CGPoint(x: 37, y: 38), control1: CGPoint(x: 49, y: 8), control2: CGPoint(x: 39, y: 26)); $0.closeSubpath() } }
    static let carton = Drawing { d in d.poly(.warm, (8, 26), (32, 34), (32, 59), (8, 50)); d.poly(.warm, (56, 26), (32, 34), (32, 59), (56, 50)); d.poly(.dark, (8, 26), (32, 18), (56, 26), (32, 34)); d.poly(.light, (8, 26), (32, 34), (26, 42), (3, 33)); d.poly(.light, (56, 26), (32, 34), (38, 42), (61, 33)) }
    static let server = Drawing { d in
        d.bar(.dark, 4) { $0.move(to: CGPoint(x: 42, y: 22)); $0.addCurve(to: CGPoint(x: 47, y: 47), control1: CGPoint(x: 62, y: 18), control2: CGPoint(x: 62, y: 44)) }
        d.shape(.light) { p in p.move(to: CGPoint(x: 17, y: 13)); p.addLine(to: CGPoint(x: 19, y: 23)); p.addCurve(to: CGPoint(x: 9, y: 50), control1: CGPoint(x: 19, y: 30), control2: CGPoint(x: 9, y: 36)); p.addQuadCurve(to: CGPoint(x: 17, y: 60), control: CGPoint(x: 9, y: 60)); p.addLine(to: CGPoint(x: 43, y: 60)); p.addQuadCurve(to: CGPoint(x: 51, y: 50), control: CGPoint(x: 51, y: 60)); p.addCurve(to: CGPoint(x: 41, y: 23), control1: CGPoint(x: 51, y: 36), control2: CGPoint(x: 41, y: 30)); p.addLine(to: CGPoint(x: 43, y: 13)) }
        d.shape(.warm) { p in p.move(to: CGPoint(x: 10, y: 43)); p.addLine(to: CGPoint(x: 50, y: 43)); p.addCurve(to: CGPoint(x: 43, y: 60), control1: CGPoint(x: 52, y: 52), control2: CGPoint(x: 51, y: 60)); p.addLine(to: CGPoint(x: 17, y: 60)); p.addCurve(to: CGPoint(x: 10, y: 43), control1: CGPoint(x: 9, y: 60), control2: CGPoint(x: 8, y: 52)) }
        d.oval(.dark, 30, 13, 14, 4.5)
    }
    static let mug = Drawing { d in d.handle(46, 27, 17, 19, to: 43); d.oval(.light, 29, 54, 24, 5.5); d.tub(.light, 29, 20, 19, to: 48, 12); d.oval(.warm, 29, 20, 19, 5.5) }
    static let portafilter = Drawing { d in d.bar(.warm, 8, (40, 30), (59, 25)); d.bar(.light, 4, (34, 32), (40, 30.4)); d.bar(.light, 4.5, (16, 46), (13, 53)); d.bar(.light, 4.5, (26, 46), (29, 53)); d.tub(.light, 21, 27, 17, to: 42, 13, inside: .warm); d.line((3.5, 27), (1.8, 27)) }
    static let bowl = Drawing { d in d.tub(.light, 32, 26, 25, to: 50, 13); d.oval(.warm, 32, 26, 25, 7.5) }
    static let water = Drawing { d in
        d.shape(.dark) { p in p.move(to: CGPoint(x: 32, y: 4)); p.addCurve(to: CGPoint(x: 51, y: 40), control1: CGPoint(x: 38, y: 17), control2: CGPoint(x: 51, y: 27)); p.addArc(center: CGPoint(x: 32, y: 40), radius: 19, startAngle: .zero, endAngle: .degrees(180), clockwise: false); p.addCurve(to: CGPoint(x: 32, y: 4), control1: CGPoint(x: 13, y: 27), control2: CGPoint(x: 26, y: 17)); p.closeSubpath() }
        var shine = Path(); shine.addArc(center: CGPoint(x: 32, y: 40), radius: 11.5, startAngle: .degrees(95), endAngle: .degrees(165), clockwise: false); d.pale(shine)
    }
    static let scale = Drawing { d in
        d.box(.dark, 5, 41, 54, 13, 4)
        d.shape(.light) { $0.move(to: CGPoint(x: 16, y: 21)); $0.addLine(to: CGPoint(x: 48, y: 21)); $0.addQuadCurve(to: CGPoint(x: 52, y: 24), control: CGPoint(x: 51, y: 21)); $0.addLine(to: CGPoint(x: 59, y: 42)); $0.addQuadCurve(to: CGPoint(x: 56, y: 46), control: CGPoint(x: 60, y: 46)); $0.addLine(to: CGPoint(x: 8, y: 46)); $0.addQuadCurve(to: CGPoint(x: 5, y: 42), control: CGPoint(x: 4, y: 46)); $0.addLine(to: CGPoint(x: 12, y: 24)); $0.addQuadCurve(to: CGPoint(x: 16, y: 21), control: CGPoint(x: 13, y: 21)) }
        d.poly(.dark, (16, 33), (48, 33), (50.5, 42), (13.5, 42)); for x in [24, 32, 40] as [CGFloat] { d.pale((x, 36), (x, 39)) }
    }
    static let pressure = Drawing { d in d.box(.light, 25, 45, 14, 8, 1); d.box(.light, 28, 53, 8, 7, 1); d.oval(.dark, 32, 27, 21, 21); d.oval(.light, 32, 27, 14.5, 14.5); d.line((32, 27), (39, 20)); d.oval(.dark, 32, 27, 1.5, 1.5) }
}

nonisolated extension Drawing {
    /// Which words in a name or model mean which drawing. The first that fits counts, so the longer ones come first.
    private static let brewers: [(String, Drawing)] = [("switch", valve), ("v60", v60), ("chemex", hourglass), ("origami", folded), ("melitta", wedge), ("clever", soaker), ("aeropress", plunger), ("kalita", wave), ("wave", wave), ("orea", flatCup)]
    private static let machines: [(String, Drawing)] = [("flair 58", bigLever), ("flair", archLever), ("robot", robot), ("bambino", slimBox), ("barista express", gaugeBox), ("barista pro", screenBox), ("dual boiler", wideBox), ("gaggia", rockerBox), ("silvia", knobBox), ("bianca", paddle), ("decent", tablet)]
    private static let grinders: [(String, Drawing)] = [("df83", drum), ("df64v", leaningBellows), ("df54", leaningBellows), ("df64", leaningTube), ("niche", egg), ("encore", funnel), ("fellow ode", block), ("eureka", slimHopper), ("mignon", slimHopper), ("sculptor", dialDrum), ("j-ultra", handRing), ("zp6", handBand), ("1zpresso", handTube), ("comandante", handJar)]

    static func of(_ item: any Item) -> Drawing {
        func known(_ list: [(String, Drawing)], _ words: String?...) -> Drawing? { let all = words.compactMap { $0?.lowercased() }.joined(separator: " "); return list.first { all.contains($0.0) }?.1 }
        switch item {
        case let b as Brewer where b.isMachine: return known(machines, b.model, b.name) ?? (b.abilities?.isLever == true ? archLever : plainBox)
        case let b as Brewer: 
            if let d = known(brewers, b.model, b.name) { return d }
            return switch b.drains { case .valve: valve; case .onCup: soaker; case .plunger: plunger; default: dripper }
        case let g as Grinder: return known(grinders, g.model, g.name) ?? funnel
        case let a as Accessory: return switch a.use { case .slowFeeder: feeder; case .tdsMeter: meter; case .colorMeter: colorMeter; case .puckScreen: ["honeycomb", "panal"].contains(where: "\(a.name) \(a.model ?? "") \(a.notes ?? "")".lowercased().contains) ? honeycomb : mesh; case .basket: a.innerDiameter == nil ? basket : stepBasket; case .paperFilter: paper; case .distributor: distributor; case .tamper: tamper; case .kettle: kettle; case .other: carton }
        case let v as Vessel: return switch v.use { case .server: server; case .cup: mug; case .brewer: dripper; case .portafilter: portafilter; case .other: bowl }
        case let d as Device: return d.model.weighs ? scale : d.model.measuresPressure ? pressure : meter
        default: return water
        }
    }
}

#if DEBUG
/// All of them beside one another, small and large, to judge them as a family.
struct DrawingSheet: View {
    let part: Int
    private static let all: [(String, Drawing)] = [
        ("v60", .v60), ("dripper", .dripper), ("switch", .valve), ("wave", .wave), ("chemex", .hourglass), ("origami", .folded), ("melitta", .wedge), ("clever", .soaker), ("aeropress", .plunger), ("orea", .flatCup),
        ("flair 58", .bigLever), ("flair", .archLever), ("robot", .robot), ("bambino", .slimBox), ("plain", .plainBox), ("express", .gaugeBox), ("pro", .screenBox), ("dual boiler", .wideBox), ("gaggia", .rockerBox), ("silvia", .knobBox), ("bianca", .paddle), ("decent", .tablet),
        ("df83", .drum), ("sculptor", .dialDrum), ("df64", .leaningTube), ("df64v", .leaningBellows), ("niche", .egg), ("encore", .funnel), ("ode", .block), ("eureka", .slimHopper), ("k-ultra", .handTube), ("j-ultra", .handRing), ("zp6", .handBand), ("comandante", .handJar),
        ("kettle", .kettle), ("feeder", .feeder), ("meter", .meter), ("color", .colorMeter), ("screen", .mesh), ("honeycomb", .honeycomb), ("basket", .basket), ("step-down", .stepBasket), ("paper", .paper), ("distributor", .distributor), ("tamper", .tamper), ("other", .carton), ("server", .server), ("cup", .mug), ("portafilter", .portafilter), ("bowl", .bowl), ("water", .water), ("scale", .scale), ("pressure", .pressure),
    ]
    var body: some View {
        let some = Array(Self.all.dropFirst(part * 20).prefix(20))
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: 4), spacing: 6) {
            ForEach(some, id: \.0) { n, d in VStack(spacing: 2) { DrawingView(drawing: d).frame(width: 78, height: 78); Text(n).font(.caption2) }.frame(maxWidth: .infinity).padding(.vertical, 6).block() }
        }
        .padding(10).frame(maxHeight: .infinity, alignment: .top).background(.paper)
    }
}
#endif
