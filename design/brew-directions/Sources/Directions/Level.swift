import SwiftUI

/// 1. level: the screen is the water. The stream is as wide as you pour, the surface climbs to a line.
struct LevelView: View {
    let m: Moment; let c: Palette
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height, s = m.step, now = m.now
            let top = H * 0.27, base = H * 0.86
            switch s.phase {
            case .pour(let target, let flow):
                let y = base - (now.w - s.from) / (target - s.from) * (base - top)
                pour(W, H, y: y, top: top, target: target, flow: flow)
            case .hands(let how): hands(W, H, how: how, y: top)
            default: wait(W, H, top: top, base: base)
            }
        }
        .background(c.field)
    }

    func surface(_ W: Double, _ H: Double, y: Double, amp: Double, tilt: Double = 0) -> Path {
        Path { p in
            p.move(to: .init(x: 0, y: H))
            for i in 0...60 { let x = W * Double(i) / 60
                p.addLine(to: .init(x: x, y: y + sin(x / W * 5 + m.now.t * 5) * amp + (x / W - 0.5) * tilt)) }
            p.addLine(to: .init(x: W, y: H)); p.closeSubpath()
        }
    }

    func pour(_ W: Double, _ H: Double, y: Double, top: Double, target: Double, flow: Double) -> some View {
        let now = m.now, sx = W * 0.76, k = 11.0
        let water = surface(W, H, y: y, amp: 2 + now.f * 0.5)
        let u = min((now.t - m.step.start) / (m.step.end - m.step.start), 1), pace = H * 0.86 - u * (H * 0.86 - top)
        let state = now.f > flow * 1.2 ? 1 : now.f < flow * 0.8 ? -1 : 0
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(c.soft).frame(width: flow * k * 1.2, height: max(y, 0)).position(x: sx, y: y / 2)
            if state > 0 { Rectangle().fill(c.alert).frame(width: now.f * k, height: max(y, 0) + 8).position(x: sx, y: y / 2) }
            Rectangle().fill(c.deep).frame(width: max(min(now.f, flow * 1.2) * k, 0), height: max(y, 0) + 8).position(x: sx, y: y / 2)
            Path { p in for d in [-1.0, 1] { p.move(to: .init(x: sx + d * flow * k * 0.6, y: 0)); p.addLine(to: .init(x: sx + d * flow * k * 0.6, y: y)) } }
                .stroke(c.ink, lineWidth: 2.5)
            water.fill(c.deep)
            Path { p in p.move(to: .init(x: 0, y: top)); p.addLine(to: .init(x: sx - flow * k * 0.6 - 12, y: top)) }.stroke(c.ink, lineWidth: 4)
            Path { p in p.move(to: .init(x: 0, y: pace)); p.addLine(to: .init(x: 26, y: pace - 9)); p.addLine(to: .init(x: 26, y: pace + 9)); p.closeSubpath() }.fill(pace < y ? c.ink : c.paper)
            Text(String(format: "%.1f", now.f)).font(num(30)).foregroundStyle(c.ink).padding(.horizontal, 8).background(c.field).position(x: sx, y: 84)
            number(target, top: top).foregroundStyle(c.ink)
            big(now.w, H).foregroundStyle(c.ink)
            big(now.w, H).foregroundStyle(c.paper).mask(water)
            Text(clock(now.t)).font(num(30)).foregroundStyle(c.ink).position(x: 62, y: 84)
            if state != 0 { Text(state > 0 ? "slower" : "faster").font(num(40)).foregroundStyle(state > 0 ? c.alert : c.ink).position(x: 92, y: top + 52) }
            footer(H, c.paper)
        }
    }
    func number(_ v: Double, top: Double) -> some View { Text("\(Int(v))").font(num(64)).position(x: 78, y: top - 34) }
    func big(_ v: Double, _ H: Double) -> some View { Text("\(Int(v))").font(num(168)).tracking(-6).fixedSize().frame(width: 360, alignment: .leading).position(x: 200, y: H * 0.58) }
    func footer(_ H: Double, _ col: Color) -> some View {
        Group { if let n = m.next { Text("then \(n.name)").font(num(26)) } }.foregroundStyle(col).frame(width: 340, alignment: .leading).position(x: 194, y: H - 62)
    }
    func wait(_ W: Double, _ H: Double, top: Double, base: Double) -> some View {
        let left = (m.next?.start ?? 195) - m.now.t, whole = max((m.next?.start ?? 195) - m.step.start, 1)
        var goal = 240.0; if let n = m.next, case .pour(let g, _) = n.phase { goal = g }
        let down = top + (0 - top) * min(left / whole, 1)   // the next line comes down to its place
        let water = surface(W, H, y: base, amp: 1.5)
        return ZStack(alignment: .topLeading) {
            water.fill(c.deep)
            Path { p in p.move(to: .init(x: 0, y: down)); p.addLine(to: .init(x: W, y: down)) }.stroke(c.ink, lineWidth: 4)
            Rectangle().fill(c.soft).frame(width: W, height: down).position(x: W / 2, y: down / 2)
            Text("to \(Int(goal))").font(num(52)).foregroundStyle(c.ink).position(x: 92, y: down + 40)
            Text(clock(left + 0.99)).font(num(150)).tracking(-6).foregroundStyle(c.ink).fixedSize().frame(width: 360, alignment: .leading).position(x: 200, y: H * 0.58)
            Text("\(Int(m.now.w))").font(num(44)).foregroundStyle(c.paper).position(x: 56, y: base + 48)
        }
    }
    func hands(_ W: Double, _ H: Double, how: String, y: Double) -> some View {
        let left = m.step.end - m.now.t
        let water = surface(W, H, y: y + 40, amp: 5, tilt: sin(m.now.t * 4.4) * 46)
        return ZStack(alignment: .topLeading) {
            water.fill(c.deep)
            Swirl(loops: how == "gentle" ? 2 : 3.2, turn: m.now.t * 4.4).stroke(c.paper, style: .init(lineWidth: 13, lineCap: .round))
                .frame(width: 270, height: 170).position(x: W / 2, y: H * 0.5)
            Text("swirl").font(num(76)).foregroundStyle(c.paper).position(x: 110, y: H * 0.74)
            Text(how).font(num(30)).foregroundStyle(c.paper.opacity(0.85)).position(x: 90, y: H * 0.74 + 54)
            Text("\(Int(left.rounded(.up)))").font(num(130)).foregroundStyle(c.paper).position(x: W - 74, y: H * 0.76)
            Text(clock(m.now.t)).font(num(30)).foregroundStyle(c.ink).position(x: 62, y: 84)
        }
    }
}

/// Espresso in the same language: the block is your pressure, and it meets the target that is coming.
struct LevelShot: View {
    let trace: [Sample]; let i: Int; let c: Palette
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height, now = trace[i], tgt = shotTarget(now.t)
            let floor = H * 0.80, unit = (floor - H * 0.20) / 9, x0 = W * 0.56, sx = 11.0
            let Y = { (p: Double) in floor - p * unit }
            let block = Path(CGRect(x: 0, y: Y(now.p), width: x0, height: floor - Y(now.p)))
            let state = now.p > tgt + 0.6 ? 1 : now.p < tgt - 0.6 ? -1 : 0
            ZStack(alignment: .topLeading) {
                Path { p in p.move(to: .init(x: x0, y: floor)); for t in stride(from: now.t, through: now.t + 20, by: 0.1) { p.addLine(to: .init(x: x0 + (t - now.t) * sx, y: Y(shotTarget(t)))) }; p.addLine(to: .init(x: W + 40, y: floor)) }.fill(c.soft)
                if state > 0 { Path(CGRect(x: 0, y: Y(now.p), width: x0, height: Y(tgt) - Y(now.p))).fill(c.alert) }
                Path(CGRect(x: 0, y: Y(min(now.p, state > 0 ? tgt : 99)), width: x0, height: floor - Y(min(now.p, state > 0 ? tgt : 99)))).fill(c.deep)
                Path { p in p.move(to: .init(x: 0, y: Y(tgt))); p.addLine(to: .init(x: x0, y: Y(tgt))); for t in stride(from: now.t, through: now.t + 20, by: 0.1) { p.addLine(to: .init(x: x0 + (t - now.t) * sx, y: Y(shotTarget(t)))) } }.stroke(c.ink, lineWidth: 4)
                Text(String(format: "%.1f", tgt)).font(num(48)).foregroundStyle(c.ink).position(x: x0 + 56, y: Y(tgt) - 34)
                big(now.p, H).foregroundStyle(c.ink)
                big(now.p, H).foregroundStyle(c.paper).mask(block)
                Text(clock(now.t)).font(num(44)).foregroundStyle(c.ink).position(x: 76, y: 92)
                if state != 0 { Text(state > 0 ? "ease off" : "press").font(num(40)).foregroundStyle(state > 0 ? c.alert : c.ink).position(x: W - 100, y: 92) }
                Rectangle().fill(c.field).frame(width: W, height: H - floor).position(x: W / 2, y: (H + floor) / 2)
                Rectangle().fill(c.soft).frame(width: W - 56, height: 30).position(x: W / 2, y: floor + 104)
                Rectangle().fill(c.ink).frame(width: (W - 56) * now.w / 45, height: 30).position(x: 28 + (W - 56) * now.w / 90, y: floor + 104)
                Text("\(Int(now.w))").font(num(64)).foregroundStyle(c.ink).position(x: 62, y: floor + 48)
                Text("45").font(num(40)).foregroundStyle(c.ink).position(x: W - 54, y: floor + 56)
            }
        }.background(c.field)
    }
    func big(_ v: Double, _ H: Double) -> some View { Text(String(format: "%.1f", v)).font(num(136)).tracking(-6).fixedSize().position(x: 114, y: H * 0.56) }
}
