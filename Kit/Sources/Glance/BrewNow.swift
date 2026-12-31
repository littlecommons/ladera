import Foundation

/// A brew as the lock screen shows it: the few things that matter from an arm away.
public struct BrewNow: Codable, Hashable, Sendable {
    /// What only the person can say. The number is the step it is about, so a late touch can't skip the wrong one.
    public enum Ask: Codable, Hashable, Sendable { case next(Int), end }
    public struct Result: Codable, Hashable, Sendable {
        public var dose, output: Double?
        public var seconds: Double
        public init(dose: Double?, output: Double?, seconds: Double) { self.dose = dose; self.output = output; self.seconds = seconds }
    }

    /// The moment on the phone's own clock that counts as zero. The system counts on from it by itself.
    public var began: Date
    /// Seconds since then, when this was written.
    public var clock = 0.0
    public var step: String?
    /// One short thing to do right now: "stop", "press more", "open the valve".
    public var word: String?
    public var next: String?
    /// What the next step waits for, when it isn't a time: "at 150 g".
    public var when: String?
    /// The next step comes at this time, counted from the start of this one.
    public var from, until: Date?
    /// Water poured, or beverage in the cup. Only ever a fresh reading.
    public var grams: Double?
    public var target: Double?
    public var bar: Double?
    public var barTarget: Double?
    /// What was there and has gone: "the scale is gone".
    public var missing: String?
    public var ask: Ask?
    /// Until when this may be believed without another word from the app. The system calls something old after two
    /// minutes at the earliest, so the lock screen takes it away by itself at this moment. Nil when it stays true.
    public var good: Date?
    /// The app can't go on by itself any more, because the system puts it to sleep.
    public var isAsleep = false
    public var result: Result?
    public init(began: Date) { self.began = began }

    public var part: Double? { grams.flatMap { g in target.flatMap { $0 > 0 ? min(max(g / $0, 0), 1) : nil } } }

    /// The same without what changes all the time, to see whether something really happened.
    fileprivate var story: BrewNow {
        var s = self; s.clock = 0; s.grams = grams == nil ? nil : 0; s.bar = bar == nil ? nil : 0; s.barTarget = nil; s.from = nil; s.until = until == nil ? nil : .distantPast; s.good = nil; s.began = .distantPast
        return s
    }
}

/// Decides when the lock screen hears about the brew. Apple names no number for updates an app sends itself, so it
/// says what happens at once, readings about once a second, and otherwise only that it is still there.
public struct BrewPace: Sendable {
    /// Seconds between readings while the person looks at another app or at the lock screen, and while they look at ladera.
    public static let away = 1.0, here = 4.0
    /// After this long without a word the readings count as old.
    public static func patience(isAway: Bool) -> Double { isAway ? 8 : 12 }

    private var sent: BrewNow?
    private var at = -Double.infinity
    public init() {}

    /// What to send now, if anything. `time` is any clock in seconds that never jumps.
    public mutating func send(_ now: BrewNow, at time: Double, isAway: Bool) -> BrewNow? {
        var now = now
        // The end of a step wobbles by hundredths while nothing about it changes.
        if let a = sent?.until, let b = now.until, abs(a.timeIntervalSince(b)) < 0.7, sent?.step == now.step { now.until = a; now.from = sent?.from }
        if let a = sent?.began, abs(a.timeIntervalSince(now.began)) < 0.5 { now.began = a }
        let isNews = sent?.story != now.story || now.until != sent?.until, wait = time - at
        guard isNews ? wait >= 0.2 || sent == nil : wait >= (isAway ? now.grams != sent?.grams || now.bar != sent?.bar ? Self.away : Self.here : Self.here) else { return nil }
        sent = now; at = time
        return now
    }
    public mutating func forget() { sent = nil; at = -.infinity }
}
