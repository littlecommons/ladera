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
                if known.isEmpty { Text(tr("the app can read a Timemore DOT, a BOOKOO Themis Ultra or Mini, a BOOKOO Espresso Monitor and a DiFluid R2 Extract. a scale and a pressure sensor can work together.")).foregroundStyle(.quiet) }
                VStack(spacing: 8) {
                    ForEach(known) { d in NavigationLink(value: SettingsScreen.Place.device(d.id)) { HStack(spacing: 14) { ThingPicture(item: d, size: DrawingStyle.row); DeviceLine(name: d.name, connection: radio.connection(d.peripheral), absent: tr("not connected")) }.padding(18).frame(minHeight: 72).block().contentShape(.rect(cornerRadius: 22)) }.buttonStyle(.plain).itemMenu(d) }
                }
                let scales = known.filter { $0.model.weighs }
                if scales.count > 1 {
                    @Bindable var preferences = preferences
                    VStack(alignment: .leading, spacing: 8) { ChipChoice(tr("which scale to use"), selection: $preferences.activeScale, options: [(nil, tr("whichever is on"))] + scales.compactMap { d in d.peripheral.map { ($0, d.name) } }); Text(tr("when it isn't connected, another one that is will be used.")).font(.footnote).foregroundStyle(.quiet) }
                }
                Block(tr("add one")) {
                    VStack(alignment: .leading, spacing: 12) {
                        if radio.isLooking {
                            HStack(spacing: 12) { ProgressView(); Text(tr("turn it on and keep it close")).font(.serif(.title3)); Spacer(minLength: 0) }.padding(18).frame(minHeight: 72).block()
                            ForEach(radio.nearby.filter { n in !library.parcel.devices.contains { $0.peripheral == n.id && !$0.isArchived } }) { n in Button(tr("add \(n.name)")) { add(n) }.buttonStyle(BigButton()) }
                            Button(tr("stop looking")) { radio.look(false) }.buttonStyle(ChipButton(rest: Theme.block))
                        } else { Button(tr("look for scales, sensors and meters")) { radio.look(true) }.buttonStyle(BigButton()) }
                    }
                }
                let gone = library.parcel.devices.filter(\.isArchived)
                if !gone.isEmpty { Block(tr("archived")) { VStack(alignment: .leading) { ForEach(gone) { d in Text(d.name).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect).itemMenu(d) } } } }
            }
            .column().padding(.vertical, 8)
        }
        .page().navigationTitle(tr("devices")).onDisappear { radio.look(false) }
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
                        Block(tr("about it")) {
                            VStack(alignment: .leading, spacing: 10) {
                                FactFields(fields: [.text(tr("name"), Binding(get: { d.name }, set: { new in guard let new, new != d.name else { return }; var x = d; x.name = new; let y = x; Task { await library.save(y) } }))])
                                let facts: [(String, String?)] = [(tr("version"), c?.firmware ?? d.firmware), (tr("battery"), c?.battery.map { "\($0) %" }), (tr("messages each second"), c?.isLive == true ? radio.log.rate(of: c?.name ?? "").map { Say.number($0) } : nil),
                                    (tr("its automatic mode"), c?.automatic.map { tr("\(Self.words($0.state)) at \(Say.clock($0.deviceTime)), \(Say.grams($0.grams))") }), (tr("damaged messages ignored"), c.flatMap { $0.rejected > 0 ? "\($0.rejected)" : nil })]
                                if facts.contains(where: { $0.1 != nil }) { FactSheet(facts) }
                            }
                        }
                        Block(tr("for finding problems")) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(tr("the last messages exactly as they arrived, kept only until the app closes.")).font(.footnote).foregroundStyle(.quiet)
                                let last = radio.log.entries.suffix(400).filter { $0.device == (c?.name ?? d.name) }.suffix(6)
                                ForEach(Array(last.enumerated()), id: \.offset) { _, e in Text("\(e.sent ? "→" : "←") \(e.bytes.map { String(format: "%02X", $0) }.joined(separator: " "))").font(.caption.monospaced()).foregroundStyle(.quiet).textSelection(.enabled) }
                                ShareLink(item: radio.log.csv, preview: SharePreview(tr("messages"))) { Text(tr("share \(radio.log.entries.count) messages")) }.buttonStyle(ChipButton(rest: Theme.block)).disabled(radio.log.entries.isEmpty)
                            }
                        }
                    }
                }
                .column().padding(.vertical, 8)
            }
            .page().navigationTitle(d.name).navigationBarTitleDisplayMode(.inline).itemMenu(d, isRow: false) { dismiss() }
        } else { EmptyState(title: tr("this device is gone"), text: "").column().page() }
    }

    private static func words(_ s: AutomaticEvent.State) -> String { switch s { case .stopped: tr("stopped"); case .started: tr("started"); case .ready: tr("ready"); case .exitReady: tr("about to leave"); case .exitDone: tr("off") } }

    private func reading(_ d: Device, _ c: Connection?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let c, c.model.measuresStrength { if let s = c.strengths.last { Text("\(Say.number(s.percent, 2)) %").font(.system(size: 84, weight: .medium, design: .serif).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5); Text(tr("measured at \(s.at.formatted(date: .omitted, time: .shortened).lowercased())")) } else { Text(tr("nothing measured yet")).font(.serif(.largeTitle)) } }
            else if let c, c.isFresh(), let v = c.model.measuresPressure ? c.bar : c.grams { Text(c.model.measuresPressure ? "\(Say.flow(v)) bar" : Say.grams(v)).font(.system(size: 84, weight: .medium, design: .serif).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5) }
            else { Text(tr("no reading")).font(.serif(.largeTitle)) }
            Text(c?.status ?? tr("off"))
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 150, alignment: .bottomLeading).block(c?.isFresh() == true ? .water : .plain, corner: 24)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func check(_ d: Device, _ c: Connection?) -> some View {
        if d.model.measuresStrength {
            Block(tr("how it works")) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("measure as you always do, with the button on the meter. the result shows up on the page of a brew, and you decide if it belongs there. the app only listens and never tells the meter anything."))
                    if let t = c?.strengthTrouble { Text(BrewWords.trouble(t)).foregroundStyle(.alert) }
                    Text(tr("it can talk to one app at a time, so close DiFluid's own app first. it needs version 2.1.2 or later. nobody has tried it with ladera yet.")).font(.footnote).foregroundStyle(.quiet)
                }
            }
        } else if d.readingChecked == nil {
            Block(tr("does it match?")) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(d.model.measuresPressure ? tr("press a little and compare this number with the one you expect. until you say it matches, the app only listens.") : tr("put something on it and compare this number with the one on the scale. until you say it matches, the app only listens and never sends it anything to do.")).foregroundStyle(.quiet)
                    if c?.isFresh() != true { Text(tr("waiting for a reading")).font(.subheadline.weight(.medium)) }
                    Button(tr("yes, it matches")) { var x = d; x.readingChecked = .now; x.firmware = c?.firmware; x.lastSeen = .now; let y = x; Task { await library.save(y) } }.buttonStyle(ChipButton(isOn: true)).disabled(c?.isFresh() != true)
                }
            }
        } else if let c {
            Block(tr("try its buttons from here")) {
                VStack(alignment: .leading, spacing: 10) {
                    if d.model.measuresPressure { FlowRow { Button(tr("start a shot")) { radio.send(.startExtraction, to: c) }; Button(tr("stop the shot")) { radio.send(.stopExtraction, to: c) } }.buttonStyle(ChipButton(rest: Theme.block)).disabled(!c.isLive) }
                    else { FlowRow { Button(tr("tare")) { radio.send(.tare, to: c) }; Button(tr("start timer")) { radio.send(.startTimer, to: c) }; Button(tr("pause timer")) { radio.send(.pauseTimer, to: c) }; Button(tr("reset timer")) { radio.send(.resetTimer, to: c) } }.buttonStyle(ChipButton(rest: Theme.block)).disabled(!c.isLive) }
                    if let r = c.reply { Text(r).foregroundStyle(.quiet) }
                }
            }
        }
    }
}
