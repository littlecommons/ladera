import Model
import ActivityKit
import Model
import Glance
import SwiftUI
import WidgetKit

/// The running brew on the lock screen, in the Dynamic Island, in StandBy and on a watch.
struct BrewLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BrewActivity.self) { c in
            LockScreenBrew(about: c.attributes, now: c.state, isOld: c.isStale)
                .activityBackgroundTint(Theme.field).activitySystemActionForegroundColor(Theme.ink)
                .widgetURL(link(c))
        } dynamicIsland: { c in
            let now = c.state, about = c.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { StepSide(about: about, now: now, isOld: c.isStale).padding(.leading, 6) }
                DynamicIslandExpandedRegion(.trailing) { Fresh(until: now.good, alignment: .trailing) { NumberSide(about: about, now: now, isOld: c.isStale) } old: { EmptyView() }.padding(.trailing, 6) }
                DynamicIslandExpandedRegion(.bottom) { FreshFoot(about: about, now: now, isOld: c.isStale).padding(.horizontal, 6).padding(.top, 4) }
            } compactLeading: {
                if now.result != nil { Image(systemName: "checkmark").foregroundStyle(Theme.water).accessibilityLabel(tr("the brew is done")) }
                else { Clock(now: now, isOld: c.isStale, alignment: .center).font(.number(15)).frame(width: 40) }
            } compactTrailing: {
                Fresh(until: now.good, alignment: .trailing) { Small(about: about, now: now, isOld: c.isStale) } old: { Small(about: about, now: now, isOld: true) }.font(.number(15)).foregroundStyle(Theme.water)
            } minimal: {
                Fresh(until: now.good, alignment: .center) { Small(about: about, now: now, isOld: c.isStale) } old: { Small(about: about, now: now, isOld: true) }.font(.number(12)).foregroundStyle(Theme.water)
            }
            .keylineTint(Theme.water).widgetURL(link(c))
        }
    }
    private func link(_ c: ActivityViewContext<BrewActivity>) -> URL { (c.state.result == nil ? GlanceLink.now : .taste(c.attributes.brew)).url }
}

/// Takes a reading away the moment it may no longer be believed, and shows something else in its place. The system does
/// this by itself, also when the app was closed or crashed: a bar that empties within a second is the stencil.
private struct Fresh<Live: View, Old: View>: View {
    let until: Date?
    var alignment = Alignment.leading
    @ViewBuilder let live: Live
    @ViewBuilder let old: Old
    var body: some View {
        if let until { ZStack(alignment: alignment) { stencil(live, until, stays: true); stencil(old, until, stays: false) } } else { live }
    }
    /// The empty part of the bar isn't quite empty. Laid over each other five times, nothing is left of it.
    private func stencil(_ v: some View, _ t: Date, stays: Bool) -> some View { v.mask { bar(t, stays) }.mask { bar(t, stays) }.mask { bar(t, stays) }.mask { bar(t, stays) }.mask { bar(t, stays) } }
    private func bar(_ t: Date, _ stays: Bool) -> some View {
        // First the one goes, then the other comes, so they are never on top of each other.
        ProgressView(timerInterval: stays ? t.addingTimeInterval(-1)...t : t...t.addingTimeInterval(1), countsDown: stays, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            .progressViewStyle(.linear).tint(.black).scaleEffect(x: 1.15, y: 60)
    }
}

/// The system counts by itself, so it is right without a single update. It stops when nobody has heard from the app for a while.
private struct Clock: View {
    let now: BrewNow, isOld: Bool
    var alignment = TextAlignment.leading
    var body: some View {
        Group {
            if isOld || now.result != nil { Text(Say.clock(now.result?.seconds ?? now.clock)) }
            else { Text(timerInterval: now.began...max(now.good ?? now.began.addingTimeInterval(3600), now.began.addingTimeInterval(1)), countsDown: false, showsHours: false) }
        }
        .monospacedDigit().multilineTextAlignment(alignment).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// One number in the least room: the weight, or without a scale the pressure, or the seconds until the next step.
private struct Small: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    var body: some View {
        if let r = now.result { Text(r.output.map { Say.weight($0) } ?? Say.clock(r.seconds)).minimumScaleFactor(0.6).accessibilityLabel(r.output.map { tr("\(Say.weight($0)) grams") } ?? tr("done")) }
        else if now.isAsleep { Image(systemName: "hand.tap.fill").accessibilityLabel(tr("touch to go on in ladera")) }
        else if isOld || now.missing != nil { Image(systemName: "exclamationmark").foregroundStyle(Theme.alert).accessibilityLabel(tr("no new readings")) }
        else if now.ask != nil, now.word != nil { Image(systemName: "hand.tap.fill").accessibilityLabel(tr("the brew waits for you")) }
        else if let g = now.grams { Text(Say.weight(g)).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel(tr("\(Say.weight(g)) grams")) }
        else if let b = now.bar { Text(Say.flow(b)).lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel("\(Say.flow(b)) bar") }
        else if let u = now.until, u > .now { Text(timerInterval: Date.now...u, countsDown: true, showsHours: false).multilineTextAlignment(.trailing).frame(width: 36).minimumScaleFactor(0.6) }
        else { Image(systemName: "drop.fill").accessibilityLabel(tr("a brew is running")) }
    }
}

/// How long it has been, and what is going on.
private struct StepSide: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Clock(now: now, isOld: isOld).font(.number(34)).frame(maxWidth: 130, alignment: .leading)
            Text(now.result != nil || now.isAsleep ? about.name : now.step ?? about.name).font(.system(.headline, design: .serif, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            if about.isSimulated { Label(tr("simulated"), systemImage: "theatermasks").font(.caption2) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The readings, only as long as they are fresh.
private struct NumberSide: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    private var isFresh: Bool { !isOld && now.missing == nil || now.result != nil }
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            if isFresh, now.result == nil, let b = now.bar { number(Say.flow(b), "bar", now.barTarget.map { tr("to \(Say.flow($0))") }, "\(Say.flow(b)) bar") }
            if isFresh, let g = now.grams { number(Say.weight(g), "g", now.result != nil ? (about.isShot ? tr("in the cup") : tr("of water")) : now.target.map { tr("to \(Say.number($0))") }, tr("\(Say.weight(g)) grams")) }
        }
    }
    private func number(_ v: String, _ unit: String, _ below: String?, _ words: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) { Text(v).font(.number(34)).contentTransition(.numericText()); Text(unit).font(.footnote.weight(.medium)) }
            if let below { Text(below).font(.system(.headline, design: .serif, weight: .medium)) }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore).accessibilityLabel([words, below, now.result == nil ? tr("at \(Say.clock(now.clock))") : nil].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The button is left out: a cover would take its touches, and an old one does nothing.
private struct FreshFoot: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    var body: some View {
        Fresh(until: now.ask == nil ? now.good : nil) { Foot(about: about, now: now, isOld: isOld) } old: { Foot(about: about, now: now, isOld: true) }
    }
}

/// What comes next, over how far along it is. Or what is wrong, or the one button.
private struct Foot: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let r = now.result {
            line(r.dose.map { tr("\(Say.kept(Say.grams($0))) of coffee. how was it?") } ?? tr("how was it?"))
        } else if isOld || now.isAsleep {
            // By the clock there is no reading that could be old. The app just couldn't go on by itself.
            line(!now.isAsleep && (about.hasScale || about.hasSensor) ? tr("nothing new since \(Say.clock(now.clock)). touch to open ladera") : tr("touch to go on in ladera"))
        } else if let ask = now.ask {
            HStack(spacing: 12) {
                Text(now.word ?? now.next.map { tr("then \($0)") } ?? tr("touch when it's done")).font(.system(.headline, design: .serif, weight: .medium)).lineLimit(2).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                Button(intent: GoOnIntent(brew: about.brew, ask: ask)) { Text(ask == .end ? tr("end") : tr("next")).font(.system(.title3, design: .serif, weight: .medium)).padding(.horizontal, 14).frame(minHeight: 32) }
                    .buttonStyle(.borderedProminent).tint(Theme.water).foregroundStyle(Theme.onWater)
            }
            .frame(minHeight: 44)
        } else {
            ZStack(alignment: .leading) {
                bar
                HStack(spacing: 6) {
                    Text(now.missing ?? now.word ?? now.next.map { tr("then \($0)") } ?? tr("the last step")).font(.system(.headline, design: .serif, weight: .medium)).foregroundStyle(now.missing != nil ? Theme.alert : Theme.ink)
                    Spacer(minLength: 4)
                    if now.word == nil, now.missing == nil {
                        if let u = now.until, u > .now { Text(timerInterval: Date.now...u, countsDown: true, showsHours: false).font(.number(17)).multilineTextAlignment(.trailing).frame(width: 56) }
                        else if let w = now.when { Text(w).font(.subheadline) }
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14)
            }
            .frame(height: 44).clipShape(.rect(cornerRadius: 14)).accessibilityElement(children: .combine)
        }
    }

    /// Time fills it by itself while a step has a length. Otherwise it is as full as the pour or the cup.
    @ViewBuilder private var bar: some View {
        Rectangle().fill(Theme.soft.opacity(0.55))
        if now.missing != nil { EmptyView() }
        else if let f = now.from, let u = now.until, u > f {
            ProgressView(timerInterval: f...u, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }).progressViewStyle(.linear).tint(Theme.soft).scaleEffect(x: 1, y: 14, anchor: .center).accessibilityHidden(true)
        } else if let p = now.part { GeometryReader { g in Rectangle().fill(Theme.water.opacity(scheme == .dark ? 0.45 : 0.35)).frame(width: g.size.width * p) } }
    }
    private func line(_ words: String) -> some View { Text(words).font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading) }
}

private struct LockScreenBrew: View {
    let about: BrewActivity, now: BrewNow, isOld: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) { StepSide(about: about, now: now, isOld: isOld); Spacer(minLength: 8); Fresh(until: now.good, alignment: .trailing) { NumberSide(about: about, now: now, isOld: isOld) } old: { EmptyView() } }
            FreshFoot(about: about, now: now, isOld: isOld)
        }
        // The system may pick its own background for light and the words for dark. Painted here, they always go together.
        .padding(14).foregroundStyle(Theme.ink).background(Theme.field)
        // The system cuts off everything taller than 160 points.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
