import Brewing
import Model
import SwiftUI

/// The brew screen. The whole screen is the water: it climbs to a line, and the stream above it is as wide as you pour.
/// It is read from an arm away, so nothing here needs a touch and there are only a few very large numbers.
struct LiveView: View {
    let session: Session
    /// Room at the bottom for a large button.
    var lift: CGFloat = 0
    /// Whether the picture itself says what comes next.
    var saysNext = true
    var isPaused = false
    @State private var motion = Motion()
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        GeometryReader { g in
            let whole = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            TimelineView(.animation(paused: isPaused)) { frame in
                let now = motion.step(session.guide, method: session.plan.method, at: frame.date)
                let place = { var p = Place(size: whole, insets: g.safeAreaInsets, lift: lift); p.saysNext = saysNext; return p }()
                ZStack(alignment: .topLeading) {
                    Theme.field
                    if session.showsCup {
                        CupPicture(now: now, session: session, place: place)
                    } else if session.plan.method.weighsBeverage {
                        ShotPicture(now: now, session: session, place: place)
                    } else {
                        PourPicture(now: now, place: place, isStill: isStill, startsByHand: session.startsByHand, hasScale: session.hasScale, ice: session.isTakingIce ? session.iceWanted : nil, stage: LiveWords.stage(session.guide, session.run.plan.map(\.step)))
                    }
                }
                .frame(width: whole.width, height: whole.height)
            }
            .ignoresSafeArea()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(session.isTakingIce ? tr("put \(Say.number(session.iceWanted ?? 0)) grams of ice in. \(session.guide.total.map { tr("\(Say.weight($0)) grams are on the scale") } ?? tr("no weight yet"))") : LiveWords.sentence(session.guide, method: session.plan.method))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityAction(named: "swirl") { session.guide.moment == .handsOn ? session.swirlDone() : session.swirl() }
        .accessibilityAction(named: "next step") { session.next() }
        .accessibilityAction(named: "step before") { session.back() }
    }
}

/// Sizes and places, from the space there is. The same picture works on a phone, on its side and beside a graph on an iPad.
struct Place {
    var W, H, u: CGFloat
    var top, bottom, left: CGFloat
    var isWide: Bool
    var saysNext = true
    /// The time above the name of the pour. Only a whole wide screen has room for them in one line.
    var isStacked: Bool { !isWide || W < H * 1.6 }
    init(size: CGSize, insets: EdgeInsets, lift: CGFloat = 0) {
        W = size.width; H = size.height; isWide = W > H * 1.1
        u = min(isWide ? min(W / 720, H / 380) * 0.8 : min(W / 402, (H - lift) / 720), 2)
        top = max(insets.top, 12); bottom = max(insets.bottom, 12) + lift; left = max(insets.leading, 0) + 24 * u
    }
    var line: CGFloat { isWide ? max(H * 0.3, top + 70 * u) : max(H * 0.27, top + 138 * u) }
    var floor: CGFloat { isWide ? H - bottom - 78 : H - bottom - 74 - 66 * u }
    var stream: CGFloat { isWide ? W * 0.86 : W * 0.79 }
    /// Where words go beside the big number on a wide screen.
    var side: CGFloat { left + 292 * u }
    /// The space for words there, under a first line and above the water's lowest place.
    var sideTop: CGFloat { number - 11 * u }
    var sideHeight: CGFloat { max(floor - sideTop - 4, 90 * u) }
    /// Words that are read, not only seen, never get tiny when the picture shares the screen with a graph.
    func small(_ size: CGFloat) -> CGFloat { max(size * u, min(size, 15)) }
    /// Points for each gram a second.
    var width: CGFloat { 11 * u }
    /// Room at the bottom of a tall screen for two lines about how to pour and one about what comes next.
    var footerHeight: CGFloat { max(small(19) * 2.5 + small(24) * 1.25 + 6 * u, 90 * u) }
    /// Middle of the big number. On a short screen it moves up, so the words under it keep their room.
    /// Where the shot's block stands, with the cup's weight below it.
    var shotFloor: CGFloat { isWide ? H - bottom - 74 - 78 * u : min(H * 0.76, H - bottom - 74 - 106 * u) }
    func tareLeft(shot: Bool) -> CGFloat { shot ? left + 176 * u : isWide ? side : left }
    func tareMiddle(shot: Bool) -> CGFloat { shot ? shotFloor + (isWide ? 28 : 44) * u : isWide ? number : number + max(92 * u, 52 * u + 32) }
    /// Where words beside the button have to end.
    func tareRight(shot: Bool) -> CGFloat { shot ? W - left : stream - 62 * u }
    var number: CGFloat { isWide ? H * 0.57 : min(H * 0.58, H - bottom - 80 - footerHeight - 112 * u) }
}

/// Readings arrive about ten times a second and frames sixty or more, so the picture glides between them.
final class Motion {
    struct Frame {
        var guide = BrewRun.Guide()
        var t = 0.0, grams = 0.0, flow = 0.0, bar = 0.0, level = 0.0
        /// Seconds since the moment changed.
        var since = 0.0
    }
    private var frame = Frame(), last: Date?, began = Date()

    func step(_ g: BrewRun.Guide, method: BrewMethod, at date: Date) -> Frame {
        let dt = min(max(last.map { date.timeIntervalSince($0) } ?? 0, 0), 0.1), isFirst = last == nil
        last = date
        func glide(_ from: Double, _ to: Double, _ tau: Double) -> Double { isFirst ? to : from + (to - from) * (1 - exp(-dt / tau)) }
        if g.moment != frame.guide.moment || g.index != frame.guide.index { began = date }
        frame.guide = g; frame.since = isFirst ? 10 : date.timeIntervalSince(began)
        frame.t += dt
        frame.grams = glide(frame.grams, g.total ?? g.planned ?? frame.grams, 0.11)
        frame.flow = glide(frame.flow, max(g.flow ?? 0, 0), 0.12)
        frame.bar = glide(frame.bar, g.pressure ?? 0, 0.1)
        let goal: Double = switch g.moment {
        case .pour:
            if let to = g.target, to > g.from { min(max(((g.total ?? g.planned ?? g.from) - g.from) / (to - g.from), 0), 1.12) } else { 0.5 }
        case _ where method.weighsBeverage: min(max(g.total ?? 0, 0) / (g.target.flatMap { $0 > 0 ? $0 : nil } ?? max(50, (g.total ?? 0) * 1.25)), 1.12)
        case .free: g.target.map { min(max(g.total ?? 0, 0) / max($0, 1), 1.12) } ?? min((g.total ?? 0) / max(300, (g.total ?? 0) * 1.25), 1)
        case .handsOn: 0.9
        case .drawdown, .finished: 0.52
        default: 0
        }
        frame.level = glide(frame.level, goal, g.moment == .pour && frame.since > 1 ? 0.13 : 0.32)
        return frame
    }
}

// MARK: - Pour-over

private struct PourPicture: View {
    let now: Motion.Frame, place: Place, isStill: Bool, startsByHand: Bool, hasScale: Bool
    /// Grams of ice to put in first.
    let ice: Double?, stage: String?
    private var g: BrewRun.Guide { now.guide }
    private var surfaceY: CGFloat { place.floor - now.level * (place.floor - place.line) }

    var body: some View {
        switch g.moment {
        case .handsOn: HandsPicture(now: now, place: place, isStill: isStill, water: water(tilt: isStill ? 0 : sin(now.t * 4.4) * 44 * place.u, wave: 5))
        case .wait: wait
        case .drawdown, .finished: drain
        default: pour
        }
    }

    private func water(tilt: CGFloat = 0, wave: CGFloat? = nil) -> WaterShape {
        let height = isStill ? 0 : (wave ?? 1.6 + min(now.flow, 9) * 0.45) * place.u
        return WaterShape(y: surfaceY, wave: height, phase: now.t * 5, tilt: tilt)
    }

    // MARK: Pouring

    private var pour: some View {
        let u = place.u, y = surfaceY, sx = place.stream, w = place.width, flow = ice == nil ? g.flowTarget : nil, water = water()
        let wide = (flow?.accepted.high ?? 6) * w, target = ice ?? g.target
        let isBlind = g.total == nil || !g.scaleIsFresh
        return ZStack(alignment: .topLeading) {
            if ice == nil, flow != nil || !isBlind {
                // Between the posts is right. Past them it spills over in red.
                Rectangle().fill(.soft).frame(width: wide, height: max(y, 0)).position(x: sx, y: y / 2)
                if g.pace == .fast { Rectangle().fill(.alert).frame(width: now.flow * w, height: y + 10).position(x: sx, y: y / 2) }
                Rectangle().fill(.water).frame(width: flow == nil ? now.flow * w : min(now.flow * w, wide), height: y + 10).position(x: sx, y: y / 2)
            }
            if let flow {
                Path { p in for x in [sx - wide / 2, sx + wide / 2] { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: y)) } }.stroke(.ink, lineWidth: 2.5 * u)
                let least = flow.accepted.low * w
                if g.pace == .slow { Path { p in for x in [sx - least / 2, sx + least / 2] { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: y)) } }.stroke(.ink, style: StrokeStyle(lineWidth: 2 * u, dash: [5 * u, 6 * u])) }
            }
            if isBlind, g.planned != nil {
                // Without a scale this is where the water should be, not where it is, so it is only an outline.
                water.fill(.soft); water.stroke(.water, style: StrokeStyle(lineWidth: 4 * u, dash: [14 * u, 10 * u]))
            } else { water.fill(.water) }
            if target != nil { Rectangle().fill(.ink).frame(width: max(sx - wide / 2 - 12 * u, 60), height: 4 * u).position(x: max(sx - wide / 2 - 12 * u, 60) / 2, y: place.line) }
            if !isBlind, g.moment == .pour, let planned = g.planned, let target, target > g.from {
                let at = place.floor - (planned - g.from) / (target - g.from) * (place.floor - place.line)
                Notch().fill(at < y ? Theme.ink : Theme.onWater).frame(width: 15 * u, height: 20 * u).position(x: 7.5 * u, y: at)
            }
            if ice == nil, !isBlind || flow != nil {
                VStack(spacing: 0) {
                    if !isBlind { Text(Say.flow(now.flow)).font(.number(30 * u)) }
                    if let flow { Text(LiveWords.flow(flow)).font(.number(place.small(18))) }
                }
                .padding(.horizontal, 6 * u).background(.field).fixedSize().position(x: sx, y: place.top + (flow == nil || isBlind ? 26 : 36) * u)
            }
            if let target { Text(Say.number(target)).font(.number(64 * u)).at(place.left, place.line - 36 * u, u) }
            if !isBlind, g.moment != .ready { big(now.grams).foregroundStyle(.ink) }
            else if g.moment == .ready, hasScale { onScale }
            // Without a scale the number is what the recipe wants by now. Whole grams, so it doesn't pass for a reading.
            else if g.moment != .ready, let planned = g.planned { Text(Say.number(planned.rounded())).font(.number((planned >= 99.5 ? 180 : 220) * place.u)).foregroundStyle(.ink).at(place.left - 6 * place.u, place.number, place.u) }
            else { Text(hasScale ? tr("the scale is gone") : tr("no scale")).font(.number(40 * place.u)).at(place.left - 2 * place.u, place.number + 14 * place.u, place.u) }
            if !isBlind, g.moment != .ready { big(now.grams).foregroundStyle(.onWater).mask(water) }
            clock
            if !isBlind, g.moment == .pour || g.moment == .free, !g.isDue, !g.hasReached, let rest = g.remaining, rest >= 1 {
                toGo(rest).foregroundStyle(.ink)
                toGo(rest).foregroundStyle(.onWater).mask(water)
            }
            if g.moment == .ready { ready } else if let t = g.ended { word(tr("over at \(Say.clock(t))?"), .ink, small: true) } else if g.isDue || g.hasReached { there } else if g.isOff { word(tr("put it back"), .alert) } else if isBlind { word(tr("by the clock"), .ink, small: true) }
            else if g.pace == .fast { word(tr("slower"), .alert) } else if g.pace == .slow { word(tr("faster"), .ink) }
            if ice == nil, g.moment != .ready || !place.isWide {
                Footer(guide: g, place: place).foregroundStyle(.ink)
                if !isBlind || now.level <= 0 { Footer(guide: g, place: place).foregroundStyle(.onWater).mask(water) }
            }
        }
        .foregroundStyle(.ink)
    }

    private func toGo(_ rest: Double) -> some View { Text(tr("\(Say.weight(rest)) to go")).font(.number(place.small(30))).at(place.isWide ? place.side : place.left, place.isWide ? place.number - 34 * place.u : place.number + 92 * place.u, place.u) }
    /// The time, and which pour this is.
    private var clock: some View {
        ZStack(alignment: .topLeading) {
            Text(Say.clock(g.clock)).font(.number(30 * place.u)).at(place.left, place.top + 26 * place.u, place.u)
            if let stage { Text(stage).font(.number(place.small(21))).at(place.left + (place.isStacked ? 0 : 84 * place.u), place.top + (place.isStacked ? 54 : 28) * place.u, place.u) }
        }
    }

    private func big(_ v: Double) -> some View { Grams(v: v, size: (v >= 99.95 ? 140 : 160) * place.u).padding(.trailing, 12 * place.u).at(place.left - 6 * place.u, place.number, place.u) }
    /// What the scale says before the brew, below nothing too. Never a zero it didn't reach.
    private var onScale: some View { Text(g.scaleIsFresh && g.total != nil ? "\(Say.flow(now.grams)) g" : tr("no weight yet")).font(.number((g.scaleIsFresh ? 68 : 40) * place.u)).at(place.left - 2 * place.u, place.number + 14 * place.u, place.u) }
    private func word(_ text: String, _ color: Color, small: Bool = false) -> some View { Text(text).font(.number((small ? 26 : 40) * place.u)).foregroundStyle(color).at(place.left, place.line + (small ? 28 : 38) * place.u, place.u) }
    /// The weight of this pour is reached. What comes next is on the button.
    private var there: some View {
        ZStack(alignment: .topLeading) {
            if let t = g.target { word(tr("\(Say.number(t)) is there"), .ink, small: true) }
            Text(tr("put the kettle down")).font(.number(place.small(20))).at(place.left, place.line + 58 * place.u, place.u)
        }
    }
    private var ready: some View {
        ZStack(alignment: .topLeading) {
            readyWords
            if ice == nil, let notes = LiveWords.before(g) { Text(notes).font(.number(place.small(21))).at(place.isWide ? place.side : place.left, place.line + (place.isWide ? 54 : 118) * place.u, place.u) }
        }
    }
    private var readyWords: some View { Text(ice.map { (g.total ?? 0) > $0 * 1.7 ? tr("tare with the\nempty server") : tr("now put the ice\nin the server") } ?? (g.isArriving ? tr("water is\narriving") : startsByHand ? tr("tap start\nand pour") : tr("pour when\nyou're ready"))).font(.number(32 * place.u)).at(place.left, place.line + 54 * place.u, place.u) }

    // MARK: Waiting: the next line comes down to its place

    private var wait: some View {
        let u = place.u, left = g.left ?? 0, water = water(wave: 1.4)
        let down = place.line * (1 - min(max((1 - (g.progress ?? 0)), 0), 1))
        return ZStack(alignment: .topLeading) {
            water.fill(.water)
            Rectangle().fill(.soft).frame(width: place.W, height: down).position(x: place.W / 2, y: down / 2)
            Rectangle().fill(.ink).frame(width: place.W, height: 4 * u).position(x: place.W / 2, y: down)
            if let goal = g.next?.step.target { Text(tr("to \(Say.number(goal))")).font(.number(50 * u)).at(place.left, max(down + 42 * u, place.top + (place.isStacked ? 104 : 80) * u), u) }
            else if let next = g.next?.step, next.kind == .handsOn, let words = LiveWords.short(next, on: g.drain) { Text(tr("then\n\(words)")).font(.number(30 * u)).at(place.left, max(down + 50 * u, place.top + (place.isStacked ? 112 : 88) * u), u) }
            Text(g.isDue ? g.step?.kind == .handsOn && g.step?.action?.movesValve != true ? tr("let go", "now") : g.next?.step.kind == .pour ? tr("pour") : tr("now") : Say.clock(left.rounded(.up))).font(.number((g.isDue ? 112 : 150) * u)).at(place.left - 5 * u, place.number, u)
            if g.total != nil, g.scaleIsFresh { Text("\(Say.weight(max(now.grams, 0))) g").font(.number(40 * u)).foregroundStyle(place.isWide ? .ink : .onWater).at(place.isWide ? place.side : place.left, place.isWide ? place.number - 36 * u : place.floor + 36 * u, u) }
            if abs(down - place.top - 54 * u) > 24 * u || !place.isStacked { clock } else { Text(Say.clock(g.clock)).font(.number(30 * u)).at(place.left, place.top + 26 * u, u) }
            if let next = g.next?.step, next.kind == .pour, let words = LiveWords.waiting(g, before: next) {
                let width = place.isWide ? place.W - place.side - 20 : place.W - place.left * 2
                Text(words).font(.number(place.small(20))).lineLimit(4).minimumScaleFactor(0.8).frame(width: width, height: place.isWide ? place.sideHeight : max(place.floor - place.number - 84 * u, 20), alignment: .topLeading)
                    .position(x: place.isWide ? place.side + width / 2 : place.W / 2, y: place.isWide ? place.sideTop + place.sideHeight / 2 : (place.number + 80 * u + place.floor - 4 * u) / 2)
            }
        }
        .foregroundStyle(.ink)
    }

    // MARK: Draining: the time it should take comes down towards the surface

    private var drain: some View {
        let u = place.u, water = water(wave: 1.2), window = g.window
        let y = surfaceY, rate = 1.7 * u
        return ZStack(alignment: .topLeading) {
            if let window {
                let near = y - (window.low - g.clock) * rate, far = y - (window.high - g.clock) * rate
                Rectangle().fill(.soft).frame(width: place.W, height: max(near - far, 0)).position(x: place.W / 2, y: (near + far) / 2)
                ForEach([window.low, window.high], id: \.self) { t in
                    let at = y - (t - g.clock) * rate
                    if at > place.top + 60 * u, at < y - 6 * u {
                        Rectangle().fill(.ink).frame(width: place.W, height: 4 * u).position(x: place.W / 2, y: at)
                        Text(Say.clock(t)).font(.number(38 * u)).fixedSize().position(x: place.W - 66 * u, y: at - 28 * u)
                    }
                }
            }
            water.fill(.water)
            let room = place.floor - y, size = place.isWide ? min(150 * u, room * 1.05) : 150 * u
            Text(Say.clock(g.clock)).font(.number(size)).foregroundStyle(.onWater).at(place.left - 5 * u, place.isWide ? y + room / 2 : y + 92 * u, u)
            if g.moment != .finished { Text(g.ended.map { tr("it looked over at \(Say.clock($0))") } ?? (g.drain == .onCup ? tr("take it off the cup when it's empty") : tr("lift the dripper when it's empty"))).font(.number(24 * u)).foregroundStyle(.onWater).at(place.isWide ? place.W * 0.48 : place.left, place.isWide ? y + room / 2 : min(y + 190 * u, place.H - place.bottom - 100), u, to: place.W - place.left) }
        }
        .foregroundStyle(.ink)
    }
}

/// Hands on the dripper: one line that turns, a word and the seconds left. The numbers are gone because they mean nothing now.
private struct HandsPicture: View {
    let now: Motion.Frame, place: Place, isStill: Bool, water: WaterShape
    var body: some View {
        let u = place.u, g = now.guide, action = g.action ?? .swirl
        // On a short screen, beside a graph, the words move up so that the buttons never cover them, and the picture with them.
        let word = place.isWide ? place.H * 0.58 : min(place.H * 0.7, place.H - place.bottom - 80 - 80 * u), isTool = action.movesValve || action == .press
        let middle = place.isWide ? CGPoint(x: place.W * 0.62, y: place.H * 0.62) : CGPoint(x: place.W / 2, y: min(place.H * 0.48, word - (isTool ? 168 : 134) * u))
        ZStack(alignment: .topLeading) {
            water.fill(.water)
            if isTool { tool(action, place.isWide ? u * 0.66 : u).position(x: middle.x, y: place.isWide ? place.H * 0.55 : middle.y) } else {
            Swirl(loops: g.strength == .gentle ? 2 : g.strength == .strong ? 4.2 : 3.2, turn: isStill ? 0 : now.t * 4.4, isStir: action == .stir)
                .stroke(.onWater, style: StrokeStyle(lineWidth: 13 * u, lineCap: .round, lineJoin: .round))
                .frame(width: (action == .stir ? 200 : 270) * u, height: 160 * u).position(middle)
            }
            let words = action.words(on: g.drain), isLong = words.count > 9
            Text(isLong ? Self.broken(words) : words).font(.number((isLong ? 54 : 76) * u)).foregroundStyle(.onWater).at(place.left, word, u)
            if let s = g.strength { Text(tr(choice: s.rawValue)).font(.number(30 * u)).foregroundStyle(.onWater).at(place.left, word + 54 * u, u) }
            if let left = g.left { Text("\(Int(left.rounded(.up)))").font(.number((left > 9 ? 100 : 130) * u)).foregroundStyle(.onWater).fixedSize().position(x: place.W - 74 * u, y: word + (place.isWide ? 0 : 14 * u)) }
            Text(Say.clock(g.clock)).font(.number(30 * u)).foregroundStyle(.ink).at(place.left, place.top + 26 * u, u)
        }
    }
    /// The valve turns to where it has to be, the plunger goes down as slowly as it should, and a brewer moves on or off its cup.
    @ViewBuilder private func tool(_ action: Step.Action, _ u: CGFloat) -> some View {
        let done = isStill ? 1 : min(max((now.since - 0.4) / 0.7, 0), 1), line = StrokeStyle(lineWidth: 13 * u, lineCap: .round, lineJoin: .round)
        if action == .press { PlungerShape(down: now.guide.progress ?? 0).stroke(.onWater, style: line).frame(width: 150 * u, height: 200 * u) }
        else if now.guide.drain == .onCup { OnCupShape(gap: action == .openValve ? 1 - done : done).stroke(.onWater, style: line).frame(width: 170 * u, height: 200 * u) }
        else { ValveShape(turn: action == .openValve ? 1 - done : done).stroke(.onWater, style: line).frame(width: 130 * u, height: 210 * u) }
    }
    /// "open the valve" in two lines, broken before its last two words. The seconds stand beside it.
    private static func broken(_ s: String) -> String { let w = s.split(separator: " "); return w.count < 3 ? s : w.dropLast(2).joined(separator: " ") + "\n" + w.suffix(2).joined(separator: " ") }
}

/// Small words: how to pour, and what comes after. At the bottom, or beside the number when the screen is wide.
private struct Footer: View {
    let guide: BrewRun.Guide, place: Place
    var body: some View {
        let wide = place.isWide ? max(place.stream - 80 * place.u - place.side, 80) : place.W - place.left * 2
        VStack(alignment: .leading, spacing: 3 * place.u) {
            if let how = LiveWords.joined([guide.moment == .ready ? nil : LiveWords.ahead(guide), guide.moment == .ready ? nil : LiveWords.valve(guide), guide.step.flatMap { LiveWords.how($0) }]) { Text(how).font(.number(place.small(19))).lineLimit(place.isWide ? 3 : 2) }
            if place.saysNext, guide.moment != .ready, let next { Text(tr("then \(next)")).font(.number(place.small(24))).lineLimit(1) }
        }
        .minimumScaleFactor(0.7)
        .frame(width: wide, alignment: .leading)
        .frame(height: place.isWide ? place.sideHeight : place.footerHeight, alignment: place.isWide ? .topLeading : .bottomLeading)
        .position(x: place.isWide ? place.side + wide / 2 : place.W / 2, y: place.isWide ? place.sideTop + place.sideHeight / 2 : place.H - place.bottom - 80 - place.footerHeight / 2)
    }
    private var next: String? { guide.next.flatMap { LiveWords.short($0.step, on: guide.drain) } }
}

// MARK: - Shapes

struct WaterShape: Shape {
    var y: CGFloat, wave: CGFloat, phase: Double, tilt: CGFloat = 0
    nonisolated func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: r.height))
            for i in 0...48 {
                let u = Double(i) / 48
                p.addLine(to: CGPoint(x: r.width * u, y: y + sin(u * 5 + phase) * wave + (u - 0.5) * tilt))
            }
            p.addLine(to: CGPoint(x: r.width, y: r.height)); p.closeSubpath()
        }
    }
}

/// A swirl drawn in one line, or a stir that goes to and fro.
struct Swirl: Shape {
    var loops = 3.0, turn = 0.0, isStir = false
    nonisolated func path(in r: CGRect) -> Path {
        Path { p in
            for i in 0...220 {
                let u = Double(i) / 220
                let at: CGPoint
                if isStir { at = CGPoint(x: r.midX + sin(u * loops * 2 * .pi + turn) * r.width / 2, y: r.minY + u * r.height) }
                else { let a = u * loops * 2 * .pi + turn, far = 0.28 + 0.72 * u; at = CGPoint(x: r.midX + cos(a) * far * r.width / 2, y: r.midY + sin(a) * far * r.height / 2) }
                if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
        }
    }
}

/// A ball in a pipe with a way through it. 0 is open, 1 is closed.
struct ValveShape: Shape {
    var turn: Double
    var animatableData: Double { get { turn } set { turn = newValue } }
    nonisolated func path(in r: CGRect) -> Path {
        let ball = min(r.width, r.height * 0.62) / 2, c = CGPoint(x: r.midX, y: r.midY), half = ball * 0.42, a = turn * .pi / 2
        return Path { p in
            for x in [-half, half] {
                p.move(to: CGPoint(x: c.x + x, y: r.minY)); p.addLine(to: CGPoint(x: c.x + x, y: c.y - ball))
                p.move(to: CGPoint(x: c.x + x, y: c.y + ball)); p.addLine(to: CGPoint(x: c.x + x, y: r.maxY))
                let long = ball * 0.6
                func at(_ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * cos(a) - y * sin(a), y: c.y + x * sin(a) + y * cos(a)) }
                p.move(to: at(-long)); p.addLine(to: at(long))
            }
            p.addEllipse(in: CGRect(x: c.x - ball, y: c.y - ball, width: ball * 2, height: ball * 2))
        }
    }
}

/// A plunger in its tube, from the top to the bottom.
struct PlungerShape: Shape {
    var down: Double
    nonisolated func path(in r: CGRect) -> Path {
        let top = r.minY + r.height * 0.22, y = top + (r.maxY - top) * (0.14 + 0.66 * min(max(down, 0), 1)), rise = r.height * 0.36
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: top)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: top))
            let edge = r.width * 0.2
            p.move(to: CGPoint(x: r.minX + edge, y: y)); p.addLine(to: CGPoint(x: r.maxX - edge, y: y))
            p.move(to: CGPoint(x: r.midX, y: y)); p.addLine(to: CGPoint(x: r.midX, y: y - rise))
            p.move(to: CGPoint(x: r.midX - edge, y: y - rise)); p.addLine(to: CGPoint(x: r.midX + edge, y: y - rise))
        }
    }
}

/// A brewer above a cup, or standing on it.
private struct OnCupShape: Shape {
    var gap: Double
    nonisolated func path(in r: CGRect) -> Path {
        let h = r.height * 0.4, y = r.maxY - h - r.height * 0.2 * gap - r.height * 0.05
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: y - h)); p.addLine(to: CGPoint(x: r.midX - r.width * 0.14, y: y)); p.addLine(to: CGPoint(x: r.midX + r.width * 0.14, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y - h)); p.closeSubpath()
            let x = r.width * 0.2
            p.move(to: CGPoint(x: r.minX + x, y: r.maxY - h)); p.addLine(to: CGPoint(x: r.minX + x, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - x, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - x, y: r.maxY - h))
        }
    }
}

private struct Notch: Shape {
    nonisolated func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: 0)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath() } }
}

extension View {
    /// Starts at x and is centered on y, whatever its width.
    func at(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat) -> some View { fixedSize().frame(width: 1, height: 1, alignment: .leading).position(x: x, y: y) }
    /// The same for a sentence, which goes on in a second line instead of running off the screen.
    func at(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, to edge: CGFloat) -> some View {
        fixedSize(horizontal: false, vertical: true).frame(width: max(edge - x, 60), alignment: .leading).frame(width: 1, height: 1, alignment: .leading).position(x: x, y: y)
    }
}

// MARK: - Espresso

/// What to do with the lever or the machine during this stage, in two small lines under its name.
private struct StageHow: View {
    let step: Step, place: Place, width: CGFloat
    /// Its left edge and its middle, where the name leaves no room below.
    var x: CGFloat?, y: CGFloat?
    var body: some View {
        if let words = LiveWords.how(step) {
            let u = place.u, x = x ?? place.left + (place.isWide ? 118 * u : 0)
            Text(words).font(.number(place.small(17))).lineLimit(2).minimumScaleFactor(0.7).frame(width: max(width, 40), height: 46 * u, alignment: y == nil ? .topLeading : .leading).position(x: x + max(width, 40) / 2, y: y ?? place.top + (place.isWide ? 78 : 111) * u)
        }
    }
}

/// How the weight came to zero, on a line of its own.
private struct TareNote: View {
    let note: String, place: Place
    var y: CGFloat = 78
    var body: some View { Text(note).font(.number(place.small(18))).lineLimit(1).minimumScaleFactor(0.5).frame(width: place.W - place.left * 2, height: 30 * place.u, alignment: .leading).position(x: place.W / 2, y: place.top + y * place.u) }
}

/// The name of a stage. A new one stands out for a moment, so the change is seen from an arm away.
private struct StageName: View {
    let name: String, isNew: Bool, size: CGFloat
    var body: some View {
        Text(name).font(.number(size)).foregroundStyle(isNew ? Theme.onWater : Theme.ink)
            .background { if isNew { RoundedRectangle(cornerRadius: size * 0.35).fill(.ink).padding(.horizontal, -size * 0.35).padding(.vertical, -size * 0.05) } }
    }
}

/// The same language with pressure: the block is what you press, and it meets the target that is coming.
private struct ShotPicture: View {
    let now: Motion.Frame, session: Session, place: Place
    var body: some View {
        let g = now.guide, u = place.u, run = session.run
        let floor = place.shotFloor, ceiling = place.top + (place.isWide ? 90 : 130) * u
        let highest = max(run.plan.flatMap { ($0.step.pressure?.points.map(\.value) ?? []) + $0.step.endings.filter { $0.when.needsPressure }.compactMap(\.value) }.max() ?? 9, 6) + 0.8
        let unit = (floor - ceiling) / highest, x0 = place.W * 0.56, perSecond = 11 * u
        func y(_ bar: Double) -> CGFloat { floor - max(min(bar, highest + 1.5), 0) * unit }
        let has = g.pressureIsFresh || g.moment == .ready && session.sensor != nil || session.isSimulated && session.hasSensor
        // The room of the large number, from the floor up.
        let band = 136 * u
        let target = g.pressureTarget, isHigh = g.pressurePace == .fast
        let block = Path(CGRect(x: 0, y: y(now.bar), width: x0, height: floor - y(now.bar)))
        let ahead: [(CGFloat, CGFloat)] = target == nil ? [] : stride(from: 0.0, through: Double((place.W - x0) / perSecond) + 1, by: 0.25).compactMap { s in run.pressureTarget(ahead: s).map { (x0 + s * perSecond, y($0)) } }
        return ZStack(alignment: .topLeading) {
            if !ahead.isEmpty {
                Path { p in p.move(to: CGPoint(x: x0, y: floor)); for a in ahead { p.addLine(to: CGPoint(x: a.0, y: a.1)) }; p.addLine(to: CGPoint(x: ahead.last!.0, y: floor)); p.closeSubpath() }.fill(.soft)
            }
            if has {
                block.fill(.water)
                if isHigh, let target { Path(CGRect(x: 0, y: y(now.bar), width: x0, height: max(y(target) - y(now.bar), 0))).fill(.alert) }
            }
            if let target {
                // The line stops at the large number. What is wanted stands under a high line, and above the number when the line is low.
                let crosses = has && y(target) > floor - band, isUnder = y(target) < floor - (place.isWide ? 84 * u : band + 66 * u)
                let wanted = Text(tr("to \(Say.flow(target))")).font(.number(46 * u)).at(place.left + (place.isWide ? 214 * u : 0), isUnder ? y(target) + 36 * u : min(y(target), has && !place.isWide ? floor - band : floor) - 32 * u, u)
                Path { p in p.move(to: CGPoint(x: crosses ? min(place.left + 196 * u, x0) : 0, y: y(target))); p.addLine(to: CGPoint(x: x0, y: y(target))); for a in ahead { p.addLine(to: CGPoint(x: a.0, y: a.1)) } }.stroke(.ink, style: StrokeStyle(lineWidth: 4 * u, lineJoin: .round))
                wanted
                if has { wanted.foregroundStyle(.onWater).mask(block) }
            }
            if has {
                big(now.bar, floor).foregroundStyle(.ink)
                big(now.bar, floor).foregroundStyle(.onWater).mask(block)
            } else { Text(session.sensor == nil ? place.isWide ? tr("no pressure sensor") : tr("no pressure\nsensor") : tr("sensor lost")).font(.number((place.isWide ? 22 : 34) * u)).at(place.left, floor - (place.isWide ? 18 : 52) * u, u) }
            // The pressure the next stage waits for.
            if g.moment == .stage, let on = g.endings.first(where: { $0.when.needsPressure })?.value {
                let line = Path { p in p.move(to: CGPoint(x: 0, y: y(on))); p.addLine(to: CGPoint(x: x0, y: y(on))) }.stroke(style: StrokeStyle(lineWidth: 3 * u, dash: [9 * u, 7 * u]))
                line.foregroundStyle(.ink); line.foregroundStyle(.onWater).mask(block)
            }
            Text(Say.clock(g.clock)).font(.number(44 * u)).at(place.left, place.top + 34 * u, u)
            if g.moment == .stage, let name = g.step?.name { StageName(name: name, isNew: now.since < 1.6, size: place.small(24)).at(place.left + (place.isWide ? 118 * u : 0), place.top + (place.isWide ? 38 : 72) * u, u) }
            if g.moment == .ready, let note = session.tareNote { TareNote(note: note, place: place, y: place.isWide ? 68 : 132) }
            if g.moment == .stage, let s = g.step { StageHow(step: s, place: place, width: place.isWide ? x0 - place.left - 118 * u : place.W * 0.62) }
            if place.saysNext, g.moment == .stage, let name = g.next?.step.name { Text(tr("then \(name)")).font(.number(place.small(20))).fixedSize().frame(width: 1, height: 1, alignment: .trailing).position(x: place.W - place.left, y: place.top + (place.isWide ? 72 : 36) * u) }
            if let n = LiveWords.countdown(g) { Text(n).font(.number((place.isWide ? 64 : 110) * u)).contentTransition(.identity).fixedSize().frame(width: 1, height: 1, alignment: .trailing).position(x: place.W - place.left, y: place.top + (place.isWide ? max(40 * u, 52) : 104 * u)) }
            else if let word { Text(word.0).font(.number(40 * u)).foregroundStyle(word.1).fixedSize().frame(width: 1, height: 1, alignment: .trailing).position(x: place.W - place.left, y: place.top + (place.isWide ? max(34 * u, 46) : 88 * u)) }
            Rectangle().fill(.field).frame(width: place.W, height: place.H - floor).position(x: place.W / 2, y: (place.H + floor) / 2)
            yield(floor)
        }
        .foregroundStyle(.ink)
    }

    private var word: (String, Color)? {
        let g = now.guide
        if g.moment == .stop { return (tr("stop"), .alert) }
        if g.ended != nil { return (tr("over?"), .ink) }
        if g.moment == .ready { return (g.isArriving ? tr("pressure is rising") : session.startsByHand ? tr("tap start, then press") : tr("press when ready"), .ink) }
        if g.hasReached { return (tr("stop"), .alert) }
        if g.isDue { return (g.next == nil ? tr("tap end") : tr("go on"), .ink) }
        if g.awaitsPressure { return (tr("press"), .ink) }
        if (g.pressurePace ?? g.pace) == .fast { return (tr("ease off"), .alert) }
        if (g.pressurePace ?? g.pace) == .slow { return (tr("press"), .ink) }
        return nil
    }
    private func big(_ v: Double, _ floor: CGFloat) -> some View { Text(Say.flow(v)).font(.number(132 * place.u)).at(place.left - 5 * place.u, floor - 78 * place.u, place.u) }

    /// What is in the cup, of what should be.
    private func yield(_ floor: CGFloat) -> some View {
        let u = place.u, g = now.guide, goal = session.recipe?.yield ?? session.plan.aim, wide = place.W - place.left * 2
        let bar = floor + (place.isWide ? 62 : 82) * u
        return ZStack(alignment: .topLeading) {
            if g.total != nil {
                HStack(alignment: .firstTextBaseline, spacing: 18 * u) {
                    Text(g.moment == .ready ? g.scaleIsFresh ? "\(Say.flow(now.grams)) g" : tr("no weight") : "\(Say.weight(max(now.grams, 0))) g").font(.number((g.moment == .ready ? 36 : place.isWide ? 40 : 50) * u))
                    if g.scaleIsFresh, g.moment != .ready { Text(g.flowTarget.map { tr("\(Say.flow(now.flow)) of \(Say.flow($0.target)) g/s") } ?? "\(Say.flow(now.flow)) g/s").font(.number(26 * u)) }
                }
                .at(place.left, floor + (place.isWide ? 24 : 38) * u, u)
                if let goal {
                    Text(Say.number(goal)).font(.number(36 * u)).fixedSize().frame(width: 1, height: 1, alignment: .trailing).position(x: place.W - place.left, y: floor + (place.isWide ? 28 : 44) * u)
                    Rectangle().fill(.soft).frame(width: wide, height: 24 * u).position(x: place.W / 2, y: bar)
                    let part = wide * min(max(now.grams, 0) / goal, 1)
                    Rectangle().fill(.water).frame(width: part, height: 24 * u).position(x: place.left + part / 2, y: bar)
                    // The weight the next stage waits for.
                    if g.moment == .stage, let on = g.endings.first(where: { $0.when == .weight })?.value, on < goal - 0.5 { Rectangle().fill(.ink).frame(width: 4 * u, height: 36 * u).position(x: place.left + wide * on / goal, y: bar) }
                }
            } else { Text(tr("no scale")).font(.number(30 * u)).at(place.left, floor + 38 * u, u) }
        }
    }
}

/// A weight with its tenth, which is smaller, so the grams can still be read from an arm away.
private struct Grams: View {
    let v: Double, size: CGFloat
    var body: some View {
        let parts = Say.weight(max(v, 0)).split(whereSeparator: { !$0.isNumber }).map(String.init)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(parts.first ?? "0").font(.number(size))
            Text((Locale.current.decimalSeparator ?? ".") + (parts.count > 1 ? parts[1] : "0")).font(.number(size * 0.44))
        }
    }
}

/// A shot without a pressure sensor: the coffee itself is the picture, climbing to what is wanted in the cup.
private struct CupPicture: View {
    let now: Motion.Frame, session: Session, place: Place
    private var g: BrewRun.Guide { now.guide }
    var body: some View {
        let u = place.u, sx = place.stream, y = place.floor - now.level * (place.floor - place.line), hasWeight = g.total != nil && g.scaleIsFresh
        let coffee = WaterShape(y: y, wave: (0.8 + min(now.flow, 5) * 0.4) * u, phase: now.t * 4)
        let goal = session.recipe?.yield ?? session.plan.aim ?? g.target
        ZStack(alignment: .topLeading) {
            if hasWeight, g.moment != .ready {
                Rectangle().fill(.water).frame(width: min(now.flow * 12 * u, 90 * u), height: y + 8).position(x: sx, y: y / 2)
                coffee.fill(.water)
                Text(g.flowTarget.map { tr("\(Say.flow(now.flow)) of \(Say.flow($0.target)) g/s") } ?? "\(Say.flow(now.flow)) g/s").font(.number(place.small(22))).padding(.horizontal, 6 * u).background(.field).fixedSize().position(x: min(sx, place.W - 74 * u), y: place.top + 26 * u)
            }
            if let goal {
                Rectangle().fill(.ink).frame(width: sx - 40 * u, height: 4 * u).position(x: (sx - 40 * u) / 2, y: place.line)
                Text(Say.number(goal)).font(.number(56 * u)).at(place.left, place.line - 33 * u, u)
            }
            Group {
                Text(Say.clock(g.clock)).font(.number(56 * u)).at(place.left, place.top + 34 * u, u)
                if g.moment == .stage, let s = g.step { StageHow(step: s, place: place, width: sx - 40 * u - place.left - 92 * u, x: place.left + 92 * u, y: place.line - 33 * u) }
                if g.moment == .stage, let name = g.step?.name { StageName(name: name, isNew: now.since < 1.6, size: place.small(21)).at(place.left + (place.isWide ? 128 * u : 0), place.top + (place.isWide ? 38 : 74) * u, u) }
            }
            if g.moment == .ready {
                Text(g.scaleIsFresh && g.total != nil ? "\(Say.weight(now.grams)) g" : tr("no weight yet")).font(.number((g.scaleIsFresh ? 68 : 40) * u)).at(place.left - 2 * u, place.number + 14 * u, u)
                if let note = session.tareNote { TareNote(note: note, place: place) }
                Text(session.startsByHand ? tr("tap start with\nthe pump") : tr("press when\nyou're ready")).font(.number(32 * u)).at(place.left, place.line + 54 * u, u)
            } else if hasWeight {
                figures(goal).foregroundStyle(.ink); figures(goal).foregroundStyle(.onWater).mask(coffee)
                if let word { Text(word.0).font(.number((LiveWords.countdown(g) == nil ? 40 : 84) * u)).foregroundStyle(word.1).at(place.left, place.line + (LiveWords.countdown(g) == nil ? 38 : 56) * u, u) }
            } else {
                Text(Say.clock(g.clock)).font(.number(150 * u)).at(place.left - 5 * u, place.number, u)
                Text(session.hasScale ? tr("the scale is gone") : tr("no scale, so watch the cup")).font(.number(place.small(22))).at(place.left, place.number + 96 * u, u)
            }
        }
        .foregroundStyle(.ink)
    }
    private func figures(_ goal: Double?) -> some View {
        ZStack(alignment: .topLeading) {
            Grams(v: now.grams, size: (now.grams >= 99.95 ? 140 : 160) * place.u).padding(.trailing, 12 * place.u).at(place.left - 6 * place.u, place.number, place.u)
            if let goal, goal - now.grams >= 1 { Text(tr("\(Say.weight(goal - now.grams)) to go")).font(.number(place.small(30))).at(place.isWide ? place.side : place.left, place.isWide ? place.number - 34 * place.u : place.number + 92 * place.u, place.u) }
            if place.saysNext, g.moment == .stage, let next = g.next?.step.name { Text(tr("then \(next)")).font(.number(place.small(22))).at(place.isWide ? place.side : place.left, place.isWide ? place.number + 4 * place.u : place.number + 128 * place.u, place.u) }
        }
    }
    private var word: (String, Color)? {
        if let t = g.ended { return (tr("over at \(Say.clock(t))?"), .ink) }
        if g.moment == .stop || g.hasReached { return (tr("stop"), .alert) }
        if g.isDue { return (tr("go on"), .ink) }
        if let n = LiveWords.countdown(g) { return (n, .ink) }
        return switch g.pace { case .fast: (tr("too fast"), .alert); case .slow: (tr("too slow"), .ink); default: nil }
    }
}

/// The moment in one sentence, for VoiceOver.
enum LiveWords {
    /// The name of what is going on, and which pour of how many it is.
    static func stage(_ g: BrewRun.Guide, _ steps: [Step]) -> String? {
        guard let step = g.step, g.moment != .ready else { return nil }
        switch step.kind {
        case .pour:
            let pours = steps.indices.filter { steps[$0].kind == .pour }
            guard let i = g.index, let n = pours.firstIndex(of: i), pours.count > 1 else { return step.name ?? tr("pour") }
            return tr("\(step.name ?? tr("pour")), \(n + 1) of \(pours.count)")
        case .wait: return step.name ?? tr("wait")
        default: return step.name
        }
    }
    static func joined(_ parts: [String?]) -> String? { let all = parts.compactMap { $0 }; return all.isEmpty ? nil : all.joined(separator: ", ") }
    /// Whether the water is held back right now. Silent about a brewer that always runs.
    static func valve(_ g: BrewRun.Guide) -> String? { g.isClosed.flatMap { c in g.drain == .onCup ? (c ? nil : tr("it's running into the cup")) : c ? tr("valve closed") : tr("valve open") } }
    /// What has to be right before the first water.
    static func before(_ g: BrewRun.Guide) -> String? {
        let valve = g.isClosed.map { c in g.drain == .onCup ? (c ? tr("not on the cup yet") : tr("on the cup")) : c ? tr("close the valve") : tr("open the valve") }
        let all = [valve, g.heat.map { tr("water at \(Say.number($0)) °C") }].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: "\n")
    }
    /// Water takes a while to change its temperature, so it is said one pour early. Short, so it stays in one line with how to pour.
    static func ahead(_ g: BrewRun.Guide) -> String? { g.moment == .pour ? g.heatAfter.map { tr("next pour at \(Say.number($0)) °C") } : nil }
    /// A step in a few words, for what comes next.
    static func short(_ step: Step, on drain: Brewer.Drain? = nil) -> String? {
        switch step.kind {
        case .pour: step.target.map { tr("to \(Say.number($0))") } ?? tr("pour")
        case .handsOn: step.action == nil ? tr("swirl") : step.handsWords(on: drain)
        case .wait: (step.until.isEmpty ? step.duration : step.limit).map { tr("wait \(Say.clock($0))") } ?? tr("wait")
        case .drawdown: tr("let it drain")
        case .stage: step.name ?? tr("the next stage")
        }
    }
    /// What a step waits for before the next one comes by itself, in a few words.
    static func when(_ g: BrewRun.Guide, measures: Bool) -> String? {
        guard let step = g.step else { return nil }
        let time = g.left.map { Int($0.rounded(.up)) }.flatMap { $0 > 0 ? tr("in \($0) s") : nil }, weight = measures && g.scaleIsFresh ? step.target.map { tr("at \(Say.number($0)) g") } : nil
        if step.kind == .stage, g.isLong { return tr("longer than planned. stop when you like") }
        if g.next == nil, step.kind == .stage { return g.missed.map(missed) ?? either(g.endings.map { ending($0, left: g.left, isLast: true) }) }
        if g.next == nil { return step.kind == .drawdown ? nil : (weight == nil ? nil : step.target.map { tr("until \(Say.number($0)) g") }) ?? time.map { tr("over \($0)") } }
        switch step.kind {
        case .pour: return weight ?? time
        case .wait where poursWhenReady(g): return either([tr("when you pour"), time].compactMap { $0 })
        case .wait, .handsOn, .drawdown: return time
        case .stage:
            if g.awaitsPressure { return tr("counts from the first pressure") }
            if let m = g.missed { return missed(m) }
            return either(g.endings.map { ending($0, left: g.left) })
        }
    }
    /// The person watches the bed, and the scale notices when they pour.
    static func poursWhenReady(_ g: BrewRun.Guide) -> Bool { g.moment == .wait && !g.isDue && g.endings.contains { $0.when == .pour } && g.next?.step.kind == .pour }
    /// One thing that ends a stage, as it stands behind "then ease off".
    private static func ending(_ e: Ending, left: Double?, isLast: Bool = false) -> String {
        let n = e.value.map { Say.number($0) } ?? ""
        return switch e.when {
        case .time: tr("in \(Int((left ?? e.value ?? 0).rounded(.up))) s")
        case .weight: isLast ? tr("until \(n) g") : tr("at \(n) g")
        case .pressureOver: isLast ? tr("until \(n) bar") : tr("at \(n) bar")
        case .pressureUnder: tr("under \(n) bar")
        case .firstDrip: isLast ? tr("until the first drops") : tr("at the first drops")
        case .flowOver: isLast ? tr("until \(Say.flow(e.value ?? 0)) g/s") : tr("at \(Say.flow(e.value ?? 0)) g/s")
        case .flowUnder: tr("under \(Say.flow(e.value ?? 0)) g/s")
        case .pour: tr("when you pour")
        }
    }
    private static func either(_ all: [String]) -> String? {
        guard let last = all.last else { return nil }
        return all.count == 1 ? last : all.dropLast().joined(separator: ", ") + (all.count > 2 ? tr(", or ") : tr(" or ")) + last
    }
    /// What the stage before waited for, and why this one began all the same.
    static func missed(_ e: Ending) -> String {
        let n = e.value.map { Say.number($0) } ?? ""
        return switch e.when {
        case .time: tr("its time is over")
        case .weight: tr("\(n) g didn't come in time")
        case .pressureOver: tr("\(n) bar didn't come in time")
        case .pressureUnder: tr("it didn't fall under \(n) bar in time")
        case .firstDrip: tr("no drops in time")
        case .flowOver: tr("\(Say.flow(e.value ?? 0)) g/s didn't come in time")
        case .flowUnder: tr("it didn't fall under \(Say.flow(e.value ?? 0)) g/s in time")
        case .pour: tr("its time is over")
        }
    }
    /// The last three seconds of a stage, large enough for the corner of an eye.
    static func countdown(_ g: BrewRun.Guide) -> String? {
        guard g.moment == .stage, !g.isDue, !g.awaitsPressure, g.next != nil, let whole = g.endings.first(where: { $0.when == .time })?.value, whole > 5, let left = g.left, left > 0, left <= 3 else { return nil }
        return "\(Int(left.rounded(.up)))"
    }
    static func flow(_ f: FlowTarget) -> String {
        f.accepted.high - f.accepted.low < 0.05 ? "\(Say.flow(f.target)) g/s" : "\(Say.number(f.accepted.low))–\(Say.number(f.accepted.high)) g/s"
    }
    /// What to look for while waiting, and how the next pour goes.
    static func waiting(_ g: BrewRun.Guide, before next: Step) -> String? {
        let look = poursWhenReady(g) ? Say.kept(tr("pour when you see it") + (g.step?.note.map { ": \($0)" } ?? "")) : g.step?.note
        let all = [look, joined([g.heat.map { tr("water at \(Say.number($0)) °C") }, valve(g), how(next, withFlow: true)])].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: "\n")
    }
    /// How to pour it.
    static func how(_ s: Step, withFlow: Bool = false) -> String? {
        let parts = [withFlow ? s.flow.map(flow) : nil, s.style, s.height.map { tr("\(Say.number($0.low))–\(Say.number($0.high)) cm high") }, s.lever, s.machineNote].compactMap { $0 }
        return parts.isEmpty ? nil : Say.kept(parts.joined(separator: ", "))
    }

    static func sentence(_ g: BrewRun.Guide, method: BrewMethod) -> String {
        var parts = [Say.clock(g.clock)]
        switch g.moment {
        case .ready: parts.append(method.weighsBeverage ? tr("press when you're ready") : tr("pour when you're ready")); if let b = before(g) { parts.append(b.replacing("\n", with: ", ")) }
        case .pour: parts.append(g.target.map { tr("pour to \(Say.number($0)) grams") } ?? tr("pour")); if let r = g.remaining, g.total != nil { parts.append(tr("\(Say.weight(r)) to go")) }
        case .wait: parts.append(poursWhenReady(g) ? tr("pour when you see it, or in \(Int(g.left ?? 0)) seconds") : tr("wait \(Int(g.left ?? 0)) seconds")); if let n = g.step?.note { parts.append(n) }
        case .handsOn: parts.append("\((g.action ?? .swirl).words(on: g.drain))\(g.left.map { tr(", \(Int($0.rounded(.up))) seconds left") } ?? "")")
        case .drawdown: parts.append(tr("draining"))
        case .stage: parts.append(g.step?.name ?? tr("stage")); if let b = g.pressure { parts.append("\(Say.flow(b)) bar") }; if let t = g.pressureTarget { parts.append(tr("target \(Say.flow(t))")) }
            if let w = when(g, measures: true) { parts.append(g.next.flatMap { short($0.step, on: g.drain) }.map { tr("then \($0), \(w)") } ?? w) }
        case .stop: parts.append(tr("stop"))
        case .free: break
        case .finished: parts.append(tr("finished"))
        }
        if let a = ahead(g) { parts.append(a) }
        if g.moment == .pour || g.moment == .wait, let v = valve(g) { parts.append(v) }
        if g.isDue { parts.append(tr("that's done, go on when you're ready")) }
        if g.hasReached { parts.append(tr("the weight you wanted is there")) }
        if let t = g.ended { parts.append(tr("it looked over at \(Say.clock(t))")) }
        if g.moment != .handsOn, let w = g.total { parts.append(tr("\(Say.weight(w)) grams")) }
        if g.pace == .fast { parts.append(tr("pour slower")) } else if g.pace == .slow { parts.append(tr("pour faster")) }
        if g.pressurePace == .fast { parts.append(tr("ease off")) } else if g.pressurePace == .slow { parts.append(tr("press more")) }
        return parts.joined(separator: ", ")
    }
}
