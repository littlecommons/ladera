import SwiftUI

/// 3. from above: the bed as you see it while you pour. The path you draw is the water you add.
struct AboveView: View {
    let m: Moment; let c: Palette
    func spiral(_ r: Double, _ from: Double, _ to: Double, _ turns: Double, _ mid: CGPoint, spin: Double = 0) -> Path {
        Path { p in let n = 400; for i in 0...n { let u = from + (to - from) * Double(i) / Double(n); let a = u * turns * 2 * .pi - .pi / 2 + spin, rr = r * (0.1 + 0.9 * u.squareRoot())
            let q = CGPoint(x: mid.x + cos(a) * rr, y: mid.y + sin(a) * rr); i == 0 ? p.move(to: q) : p.addLine(to: q) } }
    }
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height, now = m.now, R = W * 0.46, mid = CGPoint(x: W / 2, y: H * 0.40)
            ZStack(alignment: .topLeading) {
                Circle().fill(c.soft).frame(width: R * 2).position(mid)
                switch m.step.phase {
                case .pour(let target, _):
                    let u = max((now.w - m.step.from) / (target - m.step.from), 0.001), e = min((now.t - m.step.start) / (m.step.end - m.step.start), 1)
                    let cover = target == 150 ? 0.75 : 0.5, turns = target == 150 ? 6.0 : 4.0
                    spiral(R * cover, 0, 1, turns, mid).stroke(c.field, style: .init(lineWidth: 15, lineCap: .round))
                    spiral(R * cover, 0, min(u, 1), turns, mid).stroke(c.deep, style: .init(lineWidth: 6 + now.f * 1.6, lineCap: .round))
                    spiral(R * cover, max(e - 0.004, 0), e, turns, mid).stroke(c.alert, style: .init(lineWidth: 26, lineCap: .round))
                    Text("\(Int(now.w))").font(num(150)).tracking(-6).foregroundStyle(c.ink).fixedSize().position(x: 150, y: H * 0.76)
                    Text("\(Int(target))").font(num(56)).foregroundStyle(c.ink).position(x: W - 66, y: H * 0.72)
                    Text(String(format: "%.1f", now.f)).font(num(40)).foregroundStyle(c.ink).position(x: W - 66, y: H * 0.79)
                case .hands(let how):
                    spiral(R * 0.9, 0.05, 1, 3, mid, spin: now.t * 4.4).stroke(c.deep, style: .init(lineWidth: 16, lineCap: .round))
                    Text("swirl").font(num(84)).foregroundStyle(c.ink).position(x: 120, y: H * 0.74)
                    Text(how).font(num(30)).foregroundStyle(c.ink).position(x: 90, y: H * 0.80)
                    Text("\(Int((m.step.end - now.t).rounded(.up)))").font(num(120)).foregroundStyle(c.ink).position(x: W - 66, y: H * 0.76)
                default:
                    let left = (m.next?.start ?? 195) - now.t, u = left / ((m.next?.start ?? 195) - m.step.start)
                    Circle().fill(c.deep).frame(width: R * 2 * max(u, 0)).position(mid)
                    Text(clock(left + 0.99)).font(num(140)).tracking(-6).foregroundStyle(c.ink).fixedSize().position(x: 170, y: H * 0.76)
                }
                Text(clock(now.t)).font(num(30)).foregroundStyle(c.ink).position(x: 62, y: 84)
                if let n = m.next { Text("then \(n.name)").font(num(26)).foregroundStyle(c.ink).frame(width: 340, alignment: .leading).position(x: 194, y: H - 62) }
            }
        }.background(c.field)
    }
}
