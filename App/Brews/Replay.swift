import Brewing
import Charts
import Model
import SwiftUI

/// Plays a finished brew once more on its own graph. It only looks at what was recorded: it starts no brew, saves nothing,
/// takes no coffee and talks to no scale.
@Observable final class Player {
    let playback: Playback
    private(set) var at = 0.0
    private(set) var isPlaying = false
    var speed = 1.0
    @ObservationIgnored private var loop: Task<Void, Never>?
    init(_ playback: Playback) { self.playback = playback }

    var moment: Playback.Moment { playback.moment(at: at) }
    var isOver: Bool { at >= playback.length }

    func play() {
        loop?.cancel(); if isOver { at = 0 }
        isPlaying = true
        loop = Task { [weak self] in
            var last = steadyNow()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self, isPlaying else { return }
                let now = steadyNow()
                at = min(at + (now - last) * speed, playback.length); last = now
                if isOver { pause() }
            }
        }
    }
    func pause() { loop?.cancel(); loop = nil; isPlaying = false }
    /// A finger on the graph or the slider. It stays there until someone plays on.
    func drag(to t: Double) { pause(); at = min(max(t, 0), playback.length) }
}

/// What lies ahead is still pale, and a line stands where the brew is.
struct PlayedVeil: View {
    let player: Player, chart: ChartProxy
    var body: some View {
        GeometryReader { g in
            if let anchor = chart.plotFrame, let x = chart.position(forX: player.at) {
                let r = g[anchor], ahead = max(r.width - x, 0)
                Rectangle().fill(Theme.paper.opacity(0.72)).frame(width: ahead, height: r.height).offset(x: r.minX + min(x, r.width), y: r.minY)
                Rectangle().fill(.ink).frame(width: 2, height: r.height).offset(x: r.minX + min(x, r.width) - 1, y: r.minY)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The value of one line where the brew is.
struct Played: View {
    let player: Player, line: BrewGraph.Line
    var body: some View {
        let m = player.moment, v: String? = switch line { case .pressure: m.bar.map(Say.flow); case .flow: m.flow.map(Say.flow); case .weight: m.grams.map(Say.weight) }
        Text(v.map { "\($0) \(BrewGraph.unit(line))" } ?? tr("no reading")).fontWeight(.semibold).foregroundStyle(.ink)
    }
}

/// Play, pause, drag, faster, and away again.
struct PlayerBar: View {
    @Bindable var player: Player
    let brew: Brew
    let close: () -> Void
    private static let speeds = [1.0, 2, 4, 8]
    var body: some View {
        let m = player.moment, step = m.isHandsOn ? tr("hands on the brewer") : m.step.flatMap { i in brew.recipe.flatMap { $0.steps.indices.contains(i) ? $0.steps[i] : nil } }.map { WhatHappened.words($0, brew) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Say.clock(player.at)).font(.serif(.title2))
                Text(tr("of \(Say.clock(player.playback.length))")).font(.subheadline.monospacedDigit()).foregroundStyle(.quiet)
                Spacer(minLength: 8)
                if let step { Text(step).font(.subheadline).lineLimit(2).multilineTextAlignment(.trailing) }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                Button { player.isPlaying ? player.pause() : player.play() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).contentTransition(.symbolEffect(.replace)).foregroundStyle(.onWater).frame(width: 50, height: 50).background(.water, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).accessibilityLabel(player.isPlaying ? tr("pause") : tr("play"))
                Slider(value: Binding(get: { player.at }, set: { player.drag(to: $0) }), in: 0...player.playback.length).tint(.water).accessibilityHidden(true)
                    // Read aloud as a moment with its numbers. A slider of its own says a percentage.
                    .overlay {
                        Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel(tr("moment of the brew")).accessibilityValue(spoken(m, step))
                            .accessibilityAdjustableAction { player.drag(to: player.at + ($0 == .increment ? 5 : -5)) }
                    }
                Button("\(Say.number(player.speed, 0))×") { player.speed = Self.speeds[((Self.speeds.firstIndex(of: player.speed) ?? 0) + 1) % Self.speeds.count] }
                    .font(.subheadline.weight(.semibold).monospacedDigit()).frame(width: 44, height: 44).contentShape(.rect).buttonStyle(.plain).accessibilityLabel(tr("speed")).accessibilityValue("\(Say.number(player.speed, 0))×")
                Button(tr("end the replay"), systemImage: "xmark") { player.pause(); close() }.labelStyle(.iconOnly).font(.footnote.weight(.semibold)).frame(width: 32, height: 44).contentShape(.rect).buttonStyle(.plain)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).block()
        .id(Self.place).preference(key: PlayerIsOut.self, value: true)
        .onDisappear { player.pause() }
    }
    static let place = "player"
    private func spoken(_ m: Playback.Moment, _ step: String?) -> String {
        [Say.clock(player.at), m.bar.map { "\(Say.flow($0)) bar" }, m.flow.map { "\(Say.flow($0)) g/s" }, m.grams.map { "\(Say.weight($0)) g" }, step].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct PlayerIsOut: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
extension View {
    /// Around a page that scrolls: the controls of a replay come out from behind the tabs when it starts.
    func bringsPlayerInSight() -> some View {
        ScrollViewReader { page in
            onPreferenceChange(PlayerIsOut.self) { isOut in
                guard isOut else { return }
                Task { @MainActor in try? await Task.sleep(for: .seconds(0.4)); withAnimation { page.scrollTo(PlayerBar.place) } }
            }
        }
    }
}

// MARK: - What the old replay left behind

extension Library {
    /// Until build 11 "replay" kept a brew of its own each time. These are the ones that certainly are such copies: every
    /// reading is the reading of an older brew. Nothing is taken away without a touch.
    func leftoverReplays() async -> [UUID: UUID] {
        var found: [UUID: UUID] = [:], known: [UUID: Recording] = [:]
        func readings(_ id: UUID) async -> Recording { if let r = known[id] { return r }; let r = await recording(id) ?? Recording(); known[id] = r; return r }
        for (copy, original) in Replays.likely(in: parcel.brews) where found[copy.id] == nil {
            let a = await readings(copy.id), b = await readings(original.id)
            if await Task.detached(operation: { Replays.isSame(a, as: b) }).value { found[copy.id] = original.id }
        }
        return found
    }
}

/// On the page of such a brew: what it is, and a way to take it away.
struct LeftoverNote: View {
    let brew: Brew
    let deleted: () -> Void
    @Environment(Library.self) private var library
    @State private var original: Brew?
    @State private var isAsking = false
    var body: some View {
        // Not a group: an empty one never appears, and then nothing would be looked for.
        VStack(spacing: 0) {
            if let original {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("this is only a replay of your brew, \(Say.day(original.started)). an older ladera kept it as a brew by mistake. your real brew stays.")).fixedSize(horizontal: false, vertical: true)
                    Button(tr("remove it")) { isAsking = true }.buttonStyle(ChipButton(rest: Theme.paper))
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block(.soft).padding(.bottom, 20)
            }
        }
        .task(id: brew.id) { if brew.simulated { original = library.brew(await library.leftoverReplays()[brew.id]) } }
        .askToDelete([brew], title: tr("remove this replay?"), isAsking: $isAsking, deleted: deleted)
    }
}

/// Above the list of brews, when there are some. One with something written on it is left out: that is for the person to look at.
struct LeftoverBlock: View {
    @Environment(Library.self) private var library
    @State private var found: [UUID] = []
    @State private var isAsking = false
    var body: some View {
        let brews = found.compactMap { library.brew($0) }
        // Not a group: an empty one never appears, and then nothing would be looked for.
        VStack(spacing: 0) {
            if !brews.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(brews.count == 1 ? tr("one entry here is only a replay of another brew. an older ladera kept it by mistake. the real one stays.") : tr("\(brews.count) entries here are only replays of other brews. an older ladera kept them by mistake. the real ones stay.")).fixedSize(horizontal: false, vertical: true)
                    Button(brews.count == 1 ? tr("remove it") : tr("remove them")) { isAsking = true }.buttonStyle(ChipButton(rest: Theme.paper))
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).block(.soft).padding(.top, 10)
            }
        }
        .task(id: library.parcel.brews.count) {
            let all = await library.leftoverReplays()
            found = library.parcel.brews.filter { b in all[b.id] != nil && b.tasting?.isEmpty != false && b.notes == nil && b.pictures.isEmpty }.map(\.id)
        }
        .askToDelete(brews, title: brews.count == 1 ? tr("remove this replay?") : tr("remove \(brews.count) replays?"), isAsking: $isAsking)
    }
}
