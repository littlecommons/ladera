import AVFoundation
import Brewing
import CoreHaptics
import Model
import SwiftUI

/// Turns what the brew engine says into short sounds, taps and, when wanted, words.
final class Cues: NSObject {
    private let preferences: Preferences
    private let drain: Brewer.Drain?
    private var players: [String: AVAudioPlayer] = [:]
    private var haptics: CHHapticEngine?
    private lazy var voice = AVSpeechSynthesizer()

    init(_ preferences: Preferences, drain: Brewer.Drain? = nil) {
        self.preferences = preferences; self.drain = drain
        super.init()
        if preferences.sounds || preferences.voice {
            // Heard over music, and with the phone on silent: these are part of the brew and can be turned off.
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers, .duckOthers])
        }
        if preferences.taps, CHHapticEngine.capabilitiesForHardware().supportsHaptics { haptics = try? CHHapticEngine(); haptics?.isAutoShutdownEnabled = true; try? haptics?.start() }
    }

    func silence() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

    func play(_ cue: Cue) {
        if let s = Self.sound(cue), preferences.sounds { ring(s) }
        if preferences.taps { tap(Self.pattern(cue)) }
        guard let words = Self.words(cue, on: drain) else { return }
        if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: words) }
        else if preferences.voice {
            voice.stopSpeaking(at: .immediate)
            let u = AVSpeechUtterance(string: words); u.prefersAssistiveTechnologySettings = true
            // Someone can have ladera in another language than the phone. An English voice can't read Spanish.
            if Tongue.isSpanish != AVSpeechSynthesisVoice.currentLanguageCode().hasPrefix("es") { u.voice = AVSpeechSynthesisVoice(language: Tongue.isSpanish ? "es-MX" : "en-US") }
            voice.speak(u)
        }
    }

    static func words(_ cue: Cue, on drain: Brewer.Drain? = nil) -> String? {
        switch cue {
        case .ready: tr("pour when you're ready")
        case .pour(let g): g.map { tr("pour to \(Say.number($0))") } ?? tr("pour")
        case .stopPouring, .yieldReached: tr("stop")
        case .soon(3): tr("get ready")
        case .handsOn(let a, _): a.words(on: drain)
        case .handsOff: tr("let go")
        case .drawdown: tr("let it drain")
        case .stage(let name): name
        case .tooFast: tr("slower")
        case .tooSlow: tr("faster")
        case .scaleLost: tr("the scale is gone")
        case .pressureLost: tr("the pressure sensor is gone")
        case .arriving: tr("tap start")
        case .due(.wait), .due(.stage): tr("next")
        case .due(.handsOn): tr("let go")
        case .seemsOver: tr("is it over?")
        case .longer: tr("longer than planned. stop when you like")
        case .finished: tr("done")
        default: nil
        }
    }

    // MARK: Sounds, made here from a few notes

    private struct Note { var pitch: Double, at: Double, length: Double, loud = 0.5 }

    private static func sound(_ cue: Cue) -> (String, [Note])? {
        switch cue {
        case .pour, .stage, .due(.wait), .due(.stage), .arriving: ("up", [Note(pitch: 523, at: 0, length: 0.5), Note(pitch: 784, at: 0.12, length: 0.9)])
        case .stopPouring, .yieldReached: ("down", [Note(pitch: 784, at: 0, length: 0.4), Note(pitch: 392, at: 0.12, length: 1.0, loud: 0.6)])
        case .soon, .almost: ("tick", [Note(pitch: 1047, at: 0, length: 0.12, loud: 0.28)])
        case .handsOn: ("swirl", [523, 659, 784, 659, 523].enumerated().map { Note(pitch: $1, at: Double($0) * 0.09, length: 0.4, loud: 0.36) })
        case .handsOff, .wait, .drawdown, .due(.handsOn), .seemsOver, .longer: ("rest", [Note(pitch: 392, at: 0, length: 0.8, loud: 0.3)])
        case .tooFast: ("high", [Note(pitch: 988, at: 0, length: 0.16, loud: 0.4), Note(pitch: 988, at: 0.16, length: 0.2, loud: 0.4)])
        case .tooSlow: ("low", [Note(pitch: 262, at: 0, length: 0.2, loud: 0.5), Note(pitch: 262, at: 0.16, length: 0.24, loud: 0.5)])
        case .finished: ("done", [523, 659, 784, 1047].enumerated().map { Note(pitch: $1, at: Double($0) * 0.13, length: 1.2, loud: 0.38) })
        case .scaleLost, .pressureLost: ("lost", [Note(pitch: 330, at: 0, length: 0.3), Note(pitch: 247, at: 0.2, length: 0.6)])
        case .ready, .lifted, .returned, .scaleBack, .pressureBack, .due: nil
        }
    }

    private func ring(_ s: (String, [Note])) {
        if players[s.0] == nil { players[s.0] = try? AVAudioPlayer(data: Self.wave(s.1)); players[s.0]?.prepareToPlay() }
        players[s.0]?.currentTime = 0; players[s.0]?.play()
    }

    /// Soft struck notes, like a small wooden bar.
    private static func wave(_ notes: [Note]) -> Data {
        let rate = 44_100.0, length = (notes.map { $0.at + $0.length }.max() ?? 0) + 0.05
        var samples = [Double](repeating: 0, count: Int(length * rate))
        for n in notes {
            for i in Int(n.at * rate)..<min(Int((n.at + n.length) * rate), samples.count) {
                let t = Double(i) / rate - n.at, fade = exp(-t * 5.5 / n.length) * min(t / 0.004, 1) * min((n.length - t) / 0.02, 1)
                samples[i] += n.loud * fade * (sin(2 * .pi * n.pitch * t) + 0.22 * exp(-t * 30) * sin(2 * .pi * n.pitch * 3.9 * t))
            }
        }
        var d = Data("RIFF".utf8)
        func put(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func put(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        put(36 + bytes); d += Data("WAVEfmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16)); d += Data("data".utf8); put(bytes)
        for s in samples { put(UInt16(bitPattern: Int16(max(min(s, 1), -1) * 32_000))) }
        return d
    }

    // MARK: Taps

    /// Strength and length of each tap, in seconds from the first.
    private static func pattern(_ cue: Cue) -> [(at: Double, strength: Float, length: Double)] {
        switch cue {
        case .pour, .stage, .due(.wait), .due(.stage), .arriving: [(0, 1, 0.35)]
        case .stopPouring, .yieldReached: [(0, 1, 0), (0.12, 1, 0), (0.24, 1, 0)]
        case .soon, .almost: [(0, 0.5, 0)]
        case .handsOn: [(0, 0.5, 0.2), (0.25, 0.8, 0.2), (0.5, 0.5, 0.2)]
        case .handsOff, .wait, .drawdown, .due(.handsOn), .seemsOver, .longer: [(0, 0.6, 0)]
        case .tooFast: [(0, 0.9, 0), (0.09, 0.9, 0)]
        case .tooSlow: [(0, 0.6, 0.25)]
        case .finished: [(0, 0.8, 0), (0.15, 0.8, 0), (0.3, 1, 0.4)]
        case .scaleLost, .pressureLost: [(0, 1, 0.6)]
        default: []
        }
    }

    private func tap(_ taps: [(at: Double, strength: Float, length: Double)]) {
        guard let haptics, !taps.isEmpty else { return }
        let events = taps.map { t in
            CHHapticEvent(eventType: t.length > 0 ? .hapticContinuous : .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: t.strength), .init(parameterID: .hapticSharpness, value: 0.5)], relativeTime: t.at, duration: t.length)
        }
        try? haptics.start()
        try? haptics.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: 0)
    }
}
