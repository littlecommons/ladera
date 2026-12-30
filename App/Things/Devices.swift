import Devices
import Model
import SwiftUI

struct DevicesScreen: View {
    @Environment(Library.self) private var library
    @Environment(Radio.self) private var radio
    @Environment(Preferences.self) private var preferences

    var body: some View {
        let known = library.parcel.devices.filter { !$0.isArchived }
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if let t = radio.trouble { Text(t).foregroundStyle(.alert) }
                if known.isEmpty { Text("the app can read a Timemore DOT, a BOOKOO Themis Ultra or Mini, a BOOKOO Espresso Monitor and a DiFluid R2 Extract. a scale and a pressure sensor can work together.").foregroundStyle(.quiet) }
                VStack(spacing: 8) {
                    ForEach(known) { d in NavigationLink(value: SettingsScreen.Place.device(d.id)) { HStack(spacing: 14) { ThingPicture(item: d, size: DrawingStyle.row); DeviceLine(name: d.name, connection: radio.connection(d.peripheral), absent: "not connected") }.padding(18).frame(minHeight: 72).block().contentShape(.rect(cornerRadius: 22)) }.buttonStyle(.plain).itemMenu(d) }
                }
                let scales = known.filter { $0.model.weighs }
                if scales.count > 1 {
                    @Bindable var preferences = preferences
                    VStack(alignment: .leading, spacing: 8) { ChipChoice("which scale to use", selection: $preferences.activeScale, options: [(nil, "whichever is on")] + scales.compactMap { d in d.peripheral.map { ($0, d.name) } }); Text("when it isn't connected, another one that is will be used.").font(.footnote).foregroundStyle(.quiet) }
                }
                Block("add one") {
                    VStack(alignment: .leading, spacing: 12) {
                        if radio.isLooking {
                            HStack(spacing: 12) { ProgressView(); Text("turn it on and keep it close").font(.serif(.title3)); Spacer(minLength: 0) }.padding(18).frame(minHeight: 72).block()
                            ForEach(radio.nearby.filter { n in !library.parcel.devices.contains { $0.peripheral == n.id && !$0.isArchived } }) { n in Button("add \(n.name)") { add(n) }.buttonStyle(BigButton()) }
                            Button("stop looking") { radio.look(false) }.buttonStyle(ChipButton(rest: Theme.block))
                        } else { Button("look for scales, sensors and meters") { radio.look(true) }.buttonStyle(BigButton()) }
                    }
                }
                let gone = library.parcel.devices.filter(\.isArchived)
                if !gone.isEmpty { Block("archived") { VStack(alignment: .leading) { ForEach(gone) { d in Text(d.name).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect).itemMenu(d) } } } }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle("devices").onDisappear { radio.look(false) }
    }

    private func add(_ n: Radio.Nearby) {
        // One that was archived comes back with what was known about it.
        var d = library.parcel.devices.first { $0.peripheral == n.id } ?? Device(name: n.name, model: Device.Model(rawValue: n.model.rawValue) ?? .bookooUltra)
        d.peripheral = n.id; d.archived = nil; d.lastSeen = .now
        radio.look(false); let new = d; Task { await library.save(new) }
    }
}

/// One device. It is only listened to until the person has compared its readings.
struct DevicePage: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(Radio.self) private var radio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let d = library.parcel.devices.first(where: { $0.id == id }) {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    VStack(alignment: .leading, spacing: 30) {
                        let c = radio.connection(d.peripheral)
                        reading(d, c)
                        check(d, c)
                        Block("about it") {
                            VStack(alignment: .leading, spacing: 10) {
                                FactFields(fields: [.text("name", Binding(get: { d.name }, set: { new in guard let new, new != d.name else { return }; var x = d; x.name = new; let y = x; Task { await library.save(y) } }))])
                                let facts: [(String, String?)] = [("version", c?.firmware ?? d.firmware), ("battery", c?.battery.map { "\($0) %" }), ("messages each second", c?.isLive == true ? radio.log.rate(of: c?.name ?? "").map { Say.number($0) } : nil),
                                    ("its automatic mode", c?.automatic.map { "\(Self.words($0.state)) at \(Say.clock($0.deviceTime)), \(Say.grams($0.grams))" }), ("damaged messages ignored", c.flatMap { $0.rejected > 0 ? "\($0.rejected)" : nil })]
                                if facts.contains(where: { $0.1 != nil }) { FactSheet(facts) }
                            }
                        }
                        Block("for finding problems") {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("the last messages exactly as they arrived, kept only until the app closes.").font(.footnote).foregroundStyle(.quiet)
                                let last = radio.log.entries.suffix(400).filter { $0.device == (c?.name ?? d.name) }.suffix(6)
                                ForEach(Array(last.enumerated()), id: \.offset) { _, e in Text("\(e.sent ? "→" : "←") \(e.bytes.map { String(format: "%02X", $0) }.joined(separator: " "))").font(.caption.monospaced()).foregroundStyle(.quiet).textSelection(.enabled) }
                                ShareLink(item: radio.log.csv, preview: SharePreview("messages")) { Text("share \(radio.log.entries.count) messages") }.buttonStyle(ChipButton(rest: Theme.block)).disabled(radio.log.entries.isEmpty)
                            }
                        }
                    }
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(d.name).navigationBarTitleDisplayMode(.inline).itemMenu(d, isRow: false) { dismiss() }
        } else { EmptyState(title: "this device is gone", text: "").column().page() }
    }

    private static func words(_ s: AutomaticEvent.State) -> String { switch s { case .stopped: "stopped"; case .started: "started"; case .ready: "ready"; case .exitReady: "about to leave"; case .exitDone: "off" } }

    private func reading(_ d: Device, _ c: Connection?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let c, c.model.measuresStrength { if let s = c.strengths.last { Text("\(Say.number(s.percent, 2)) %").font(.system(size: 84, weight: .medium, design: .serif).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5); Text("measured at \(s.at.formatted(date: .omitted, time: .shortened).lowercased())") } else { Text("nothing measured yet").font(.serif(.largeTitle)) } }
            else if let c, c.isFresh(), let v = c.model.measuresPressure ? c.bar : c.grams { Text(c.model.measuresPressure ? "\(Say.flow(v)) bar" : Say.grams(v)).font(.system(size: 84, weight: .medium, design: .serif).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5) }
            else { Text("no reading").font(.serif(.largeTitle)) }
            Text(c?.status ?? "off")
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 150, alignment: .bottomLeading).block(c?.isFresh() == true ? .water : .plain, corner: 24)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func check(_ d: Device, _ c: Connection?) -> some View {
        if d.model.measuresStrength {
            Block("how it works") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("measure as you always do, with the button on the meter. the result shows up on the page of a brew, and you decide if it belongs there. the app only listens and never tells the meter anything.")
                    if let t = c?.strengthTrouble { Text(BrewWords.trouble(t)).foregroundStyle(.alert) }
                    Text("it can talk to one app at a time, so close DiFluid's own app first. it needs version 2.1.2 or later. nobody has tried it with ladera yet.").font(.footnote).foregroundStyle(.quiet)
                }
            }
        } else if d.readingChecked == nil {
            Block("does it match?") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(d.model.measuresPressure ? "press a little and compare this number with the one you expect. until you say it matches, the app only listens." : "put something on it and compare this number with the one on the scale. until you say it matches, the app only listens and never sends it anything to do.").foregroundStyle(.quiet)
                    if c?.isFresh() != true { Text("waiting for a reading").font(.subheadline.weight(.medium)) }
                    Button("yes, it matches") { var x = d; x.readingChecked = .now; x.firmware = c?.firmware; x.lastSeen = .now; let y = x; Task { await library.save(y) } }.buttonStyle(ChipButton(isOn: true)).disabled(c?.isFresh() != true)
                }
            }
        } else if let c {
            Block("try its buttons from here") {
                VStack(alignment: .leading, spacing: 10) {
                    if d.model.measuresPressure { FlowRow { Button("start a shot") { radio.send(.startExtraction, to: c) }; Button("stop the shot") { radio.send(.stopExtraction, to: c) } }.buttonStyle(ChipButton(rest: Theme.block)).disabled(!c.isLive) }
                    else { FlowRow { Button("tare") { radio.send(.tare, to: c) }; Button("start timer") { radio.send(.startTimer, to: c) }; Button("pause timer") { radio.send(.pauseTimer, to: c) }; Button("reset timer") { radio.send(.resetTimer, to: c) } }.buttonStyle(ChipButton(rest: Theme.block)).disabled(!c.isLive) }
                    if let r = c.reply { Text(r).foregroundStyle(.quiet) }
                }
            }
        }
    }
}
