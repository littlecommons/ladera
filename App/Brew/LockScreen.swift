import ActivityKit
import Brewing
import Glance
import Model
import SwiftUI

/// Keeps the lock screen and the Dynamic Island in step with one brew. It begins with the first water or pressure
/// and is gone when the brew was left or the app is closed.
final class BrewOnLockScreen {
    private let about: BrewActivity
    private let steps: [Step]
    private let sounds: Bool
    /// The system's name for it, once it is there.
    private var activity: String?
    private var pace = BrewPace()
    /// The newest moment not sent yet. Only one is on its way at a time, so they never overtake each other.
    private var waiting: (now: BrewNow, alert: AlertConfiguration?)?
    private var sending: Task<Void, Never>?
    private var lastStep: Int?
    private var hadScale = false, hadSensor = false
    private var wasAway = false
    private var looked = -1.0
    /// The person took it away, or the phone doesn't allow it.
    private var isUnwanted = false

    init?(_ session: Session, isWanted: Bool) {
        guard isWanted, ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        steps = session.recipe?.steps ?? []; sounds = session.sounds
        about = BrewActivity(brew: session.brew.id, name: session.recipe?.name ?? session.brew.title, isShot: session.plan.method.weighsBeverage, isSimulated: session.isSimulated, hasScale: session.hasScale, hasSensor: session.hasSensor)
    }

    func follow(_ session: Session, at time: Double) {
        // Many times a second is for the brew screen. Here a fifth of a second is plenty.
        guard session.phase == .running, !isUnwanted, time - looked >= 0.2 else { return }
        looked = time
        let g = session.guide, isAway = UIApplication.shared.applicationState != .active
        hadScale = hadScale || g.scaleIsFresh; hadSensor = hadSensor || g.pressureIsFresh
        // The system only lets it begin while ladera is in front.
        if activity == nil { guard !isAway else { return }; pace.forget() }
        // Leaving the app is the moment it is looked at, so it is brought up to date right then.
        if isAway != wasAway { wasAway = isAway; if isAway { pace.forget() } }
        guard var now = pace.send(moment(session), at: time, isAway: isAway) else { return }
        now.good = expiry(now, isAway: isAway)
        let content = ActivityContent(state: now, staleDate: now.good)
        if activity == nil {
            let old = Set(Activity<BrewActivity>.activities.map(\.id))
            activity = try? Activity.request(attributes: about, content: content).id
            if !old.isEmpty { Task { await LockScreen.clear(old) } }
            if activity == nil { isUnwanted = true }
        } else {
            let isNew = g.index != lastStep, calls = isAway && sounds && (isNew && needsHands(g) || now.ask != nil && isNew)
            waiting = (now, calls ? alert(now) : waiting?.alert); push()
        }
        lastStep = g.index
    }

    private func push() {
        guard sending == nil else { return }
        sending = Task { [weak self] in
            while let self, let activity, let (now, alert) = waiting {
                waiting = nil
                if await !LockScreen.update(activity, now, until: now.good ?? .now + 60, alert: alert) { if self.activity == activity { isUnwanted = true }; break }
            }
            self?.sending = nil
        }
    }

    /// The system is about to put the app to sleep, and no scale will wake it. Said in time, so nothing old stays there.
    func sleep(_ session: Session, then done: @escaping @MainActor () -> Void) {
        guard let activity, session.phase == .running, !session.guide.scaleIsFresh || about.isSimulated, !session.guide.pressureIsFresh || about.isSimulated else { return done() }
        var now = BrewNow(began: .now - session.guide.clock); now.clock = session.guide.clock; now.isAsleep = true
        waiting = nil; let last = sending
        Task { await last?.value; _ = await LockScreen.update(activity, now, until: .now + 3600, alert: nil); pace.forget(); done() }
    }

    /// The result stays for a quarter of an hour, or until the person has seen it in the app.
    func finish(_ session: Session) {
        guard let activity else { return }
        let b = session.brew
        var now = moment(session); now.ask = nil; now.good = nil; now.word = nil; now.next = nil; now.when = nil; now.until = nil; now.from = nil; now.missing = nil; now.bar = nil
        now.clock = b.duration; now.grams = b.finalWeight
        now.result = .init(dose: b.dose, output: b.finalWeight, seconds: b.shotTime ?? b.duration)
        waiting = nil; self.activity = nil; pace.forget()
        let last = sending
        Task { await last?.value; await LockScreen.end(activity, now, showing: 15 * 60) }
    }

    /// Nothing may stay behind when a brew was left, seen or lost.
    func clear() { waiting = nil; activity = nil; isUnwanted = true; Task { await LockScreen.clear() } }

    /// Old after a few seconds without a reading. By the clock there is nothing that could get old before the step is over.
    private func expiry(_ now: BrewNow, isAway: Bool) -> Date {
        let patience = BrewPace.patience(isAway: isAway)
        guard !about.hasScale, !about.hasSensor else { return .now + patience }
        return max(now.until ?? .now + 60, .now + patience)
    }

    /// A pour, a stage or something to turn: worth a sound when the person looks elsewhere. Waiting isn't.
    private func needsHands(_ g: BrewRun.Guide) -> Bool { switch g.step?.kind { case .pour, .stage, .handsOn: true; default: false } }
    private func alert(_ now: BrewNow) -> AlertConfiguration {
        let title = now.word ?? now.step ?? tr("the next step"), target = now.target.map { tr("to \(Say.number($0)) g") } ?? now.next.map { tr("then \($0)") } ?? ""
        return AlertConfiguration(title: "\(title)", body: "\(target)", sound: .default)
    }

    private func moment(_ s: Session) -> BrewNow {
        let g = s.guide
        var n = BrewNow(began: .now - g.clock)
        n.clock = g.clock
        n.step = LiveWords.stage(g, steps) ?? g.step.flatMap { LiveWords.short($0, on: g.drain) }
        n.grams = g.scaleIsFresh ? g.total : nil
        n.target = about.isShot ? s.recipe?.yield ?? s.plan.aim ?? g.target : g.target ?? s.plan.aim
        n.bar = g.pressureIsFresh ? g.pressure : nil
        n.barTarget = about.hasSensor ? g.pressureTarget : nil
        n.missing = hadScale && !g.scaleIsFresh ? tr("no weight from the scale") : hadSensor && !g.pressureIsFresh ? tr("no pressure from the sensor") : nil
        if let next = g.next, s.recipe != nil {
            n.next = LiveWords.short(next.step, on: g.drain)
            let time = !g.scaleIsFresh && !g.pressureIsFresh || g.endings.first?.when == .time || g.step?.kind == .wait || g.step?.kind == .handsOn || g.step?.kind == .drawdown
            if time, let left = g.left, left > 0, !g.isDue, !g.awaitsPressure { n.until = .now + left; n.from = .now - max((g.endings.first { $0.when == .time }?.value ?? g.step?.duration ?? left) - left, 0) } else { n.when = LiveWords.when(g, measures: s.hasScale) }
        }
        if g.isDue, let i = g.index, g.next != nil { n.ask = .next(i); n.word = tr("go on when you're ready") }
        else if g.ended != nil || g.isDue || g.hasReached || g.moment == .stop && g.next == nil { n.ask = .end }
        n.word = n.word ?? (g.ended.map { tr("over at \(Say.clock($0))?") } ?? (g.moment == .stop || g.hasReached ? tr("stop") : g.pace == .fast ? tr("slower") : g.pace == .slow ? tr("faster") : g.pressurePace == .fast ? tr("ease off") : g.pressurePace == .slow ? tr("press more") : nil))
        // Without anything to end it, a brew by hand ends by hand.
        if n.ask == nil, g.next == nil, !s.auto.ends, g.moment != .pour, g.moment != .stage { n.ask = .end }
        return n
    }
}

/// Notices when the person looks away from ladera, and when it is about to be closed.
final class Away {
    private var tokens: [any NSObjectProtocol] = []
    private var time = UIBackgroundTaskIdentifier.invalid

    private var asleep: ((@escaping @MainActor () -> Void) -> Void)?

    func watch(_ changed: @escaping @MainActor () -> Void, asleep: @escaping (@escaping @MainActor () -> Void) -> Void, closing: @escaping @MainActor () -> Void) {
        stop(); self.asleep = asleep
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ act: @escaping @MainActor () -> Void) { tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { act() } }) }
        on(UIApplication.didEnterBackgroundNotification) { [weak self] in self?.askForTime(); changed() }
        on(UIApplication.willResignActiveNotification, changed)
        on(UIApplication.didBecomeActiveNotification) { [weak self] in self?.giveBack(); changed() }
        on(UIApplication.willTerminateNotification) {
            closing()
            // The app is gone in a moment. Without waiting for it the brew would stay on the lock screen.
            let done = DispatchSemaphore(value: 0)
            Task.detached { await LockScreen.clear(); done.signal() }
            _ = done.wait(timeout: .now() + 2)
        }
    }
    func stop() { tokens.forEach(NotificationCenter.default.removeObserver); tokens = []; asleep = nil; giveBack() }

    /// A scale keeps the app going by itself. A brew by the clock has only the half minute the system gives.
    private func askForTime() {
        guard time == .invalid else { return }
        time = UIApplication.shared.beginBackgroundTask { [weak self] in
            guard let self, let asleep else { self?.giveBack(); return }
            asleep { [weak self] in self?.giveBack() }
        }
    }
    private func giveBack() { if time != .invalid { UIApplication.shared.endBackgroundTask(time); time = .invalid } }
}
