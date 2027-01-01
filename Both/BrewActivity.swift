import Model
import ActivityKit
import Model
import AppIntents
import Foundation
import Glance

/// A running brew on the lock screen and in the Dynamic Island. What never changes during a brew is here, the rest is in `BrewNow`.
nonisolated struct BrewActivity: ActivityAttributes {
    typealias ContentState = BrewNow
    var brew: UUID
    var name: String
    var isShot: Bool
    var isSimulated: Bool
    var hasScale: Bool
    var hasSensor: Bool
}

/// The one button on the lock screen. It only does what the person would be asked for in the app, and the phone has to be unlocked for it.
struct GoOnIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "go on with the brew"
    static let isDiscoverable = false
    @Parameter(title: "brew") var brew: String
    /// The step that is done, or nothing to end the brew.
    @Parameter(title: "step") var step: Int?

    init() {}
    init(brew: UUID, ask: BrewNow.Ask) {
        self.brew = brew.uuidString
        if case .next(let i) = ask { step = i }
    }

    func perform() async throws -> some IntentResult {
        await Hands.reach(for: brew, step: step)
        return .result()
    }
}

/// The way from that button to the brew. The system runs it inside the app, where the brew is.
enum Hands {
    static var act: ((_ brew: UUID, _ step: Int?) -> Void)?
    static func reach(for brew: String, step: Int?) async {
        if let act, let id = UUID(uuidString: brew) { act(id, step) }
        // The app was closed and only started for this. There is no brew any more, so nothing may look like one.
        else { await LockScreen.clear() }
    }
}

nonisolated enum LockScreen {
    /// Takes away every brew that is still on the lock screen.
    @concurrent static func clear(_ which: Set<String>? = nil) async { for a in Activity<BrewActivity>.activities where which?.contains(a.id) ?? true { await a.end(nil, dismissalPolicy: .immediate) } }

    /// False when the person took it away.
    @concurrent static func update(_ id: String, _ now: BrewNow, until old: Date, alert: AlertConfiguration?) async -> Bool {
        guard let a = Activity<BrewActivity>.activities.first(where: { $0.id == id }), a.activityState == .active || a.activityState == .stale else { return false }
        await a.update(ActivityContent(state: now, staleDate: old), alertConfiguration: alert)
        return true
    }
    @concurrent static func end(_ id: String, _ now: BrewNow, showing: TimeInterval) async {
        guard let a = Activity<BrewActivity>.activities.first(where: { $0.id == id }) else { return }
        await a.end(ActivityContent(state: now, staleDate: nil), dismissalPolicy: .after(.now + showing))
    }
}

nonisolated enum GlanceGroup {
    /// Where the app leaves the small copy for the widgets. Nil when the group isn't set up, and then the widgets say so.
    static var url: URL? { (Bundle.main.object(forInfoDictionaryKey: "GlanceGroup") as? String).flatMap(GlanceFile.url(group:)) }
}
