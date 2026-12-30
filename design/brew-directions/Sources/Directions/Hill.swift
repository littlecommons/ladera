import SwiftUI

/// 2. hillside: the recipe is a landscape that comes towards you. Stay on the ground.
struct HillView: View {
    let m: Moment; let c: Palette
    func plan(_ t: Double) -> Double {
        for s in threePours where t >= s.start && t < s.end { if case .pour(let g, _) = s.phase { return s.from + (g - s.from) * (t - s.start) / (s.end - s.start) }; return s.from }
        return t < 0 ? 0 : 240
    }
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height, now = m.now
            let sx = 15.0, sy = 3.4, x0 = W * 0.34, y0 = H * 0.66
            let X = { (t: Double) in x0 + (t - now.t) * sx }, Y = { (w: Double) in y0 - (w - plan(now.t)) * sy }
            let times = stride(from: now.t - 12, through: now.t + 20, by: 0.1)
            let left = { () -> Double in if case .pour(let g, _) = m.step.phase { return g }; return 0 }()
            ZStack(alignment: .topLeading) {
                Path { p in p.move(to: .init(x: X(now.t - 12), y: H)); for t in times { p.addLine(to: .init(x: X(t), y: Y(plan(t)))) }; p.addLine(to: .init(x: X(now.t + 20), y: H)) }.fill(c.soft)
                Path { p in p.move(to: .init(x: X(now.t - 12), y: H)); for t in times where t <= now.t { p.addLine(to: .init(x: X(t), y: Y(plan(t)))) }; p.addLine(to: .init(x: x0, y: H)) }.fill(c.deep)
                ForEach(0..<threePours.count, id: \.self) { i in let s = threePours[i]
                    if case .pour(let g, _) = s.phase, s.end > now.t { Text("\(Int(g))").font(num(40)).foregroundStyle(c.ink).position(x: X(s.end) + 34, y: Y(g) - 34) }
                    if case .hands = s.phase { Swirl(loops: 2.4).stroke(c.ink, style: .init(lineWidth: 5, lineCap: .round)).frame(width: 64, height: 40).position(x: X(s.start + 2.4), y: Y(s.from) - 86) }
                }
                Path { p in var first = true; for q in m.trace[0...m.i] where q.t > now.t - 12 { let pt = CGPoint(x: X(q.t), y: Y(q.w)); first ? p.move(to: pt) : p.addLine(to: pt); first = false } }
                    .stroke(c.ink, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Circle().fill(c.alert).frame(width: 34).position(x: x0, y: Y(now.w))
                Text("\(Int(now.w))").font(num(150)).tracking(-6).foregroundStyle(c.ink).fixedSize().position(x: 150, y: 190)
                if left > 0 { Text(String(format: "%.1f", now.f)).font(num(54)).foregroundStyle(c.ink).position(x: W - 72, y: 220) }
                else { Text(clock((m.next?.start ?? 195) - now.t)).font(num(54)).foregroundStyle(c.ink).position(x: W - 72, y: 220) }
                Text(clock(now.t)).font(num(30)).foregroundStyle(c.paper).position(x: 62, y: H - 62)
            }
        }.background(c.field)
    }
}

struct HillShot: View {
    let trace: [Sample]; let i: Int; let c: Palette
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height, now = trace[i]
            let sx = 15.0, sy = 62.0, x0 = W * 0.34, yb = H * 0.88
            let X = { (t: Double) in x0 + (t - now.t) * sx }, Y = { (p: Double) in yb - p * sy }
            let ts = stride(from: max(now.t - 12, 0), through: now.t + 20, by: 0.1)
            ZStack(alignment: .topLeading) {
                Path { p in p.move(to: .init(x: X(max(now.t - 12, 0)), y: H)); for t in ts { p.addLine(to: .init(x: X(t), y: Y(shotTarget(t)))) }; p.addLine(to: .init(x: X(now.t + 20), y: H)) }.fill(c.soft)
                Path { p in var f = true; for q in trace[0...i] where q.t > now.t - 12 { let pt = CGPoint(x: X(q.t), y: Y(q.p)); f ? p.move(to: pt) : p.addLine(to: pt); f = false } }.stroke(c.ink, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Circle().fill(c.alert).frame(width: 34).position(x: x0, y: Y(now.p))
                Text(String(format: "%.1f", now.p)).font(num(150)).tracking(-6).foregroundStyle(c.ink).fixedSize().position(x: 150, y: 190)
                Text("\(Int(now.w))/45").font(num(44)).foregroundStyle(c.ink).position(x: W - 78, y: 300)
                Text(clock(now.t)).font(num(44)).foregroundStyle(c.ink).position(x: W - 70, y: 90)
            }
        }.background(c.field)
    }
}
