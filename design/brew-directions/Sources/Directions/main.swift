import SwiftUI
import AppKit
let size = CGSize(width: 402, height: 874)
let out = URL(filePath: CommandLine.arguments[1])
func save(_ v: some View, _ name: String, scale: Double = 1) {
    let r = ImageRenderer(content: v); r.scale = scale
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name + ".png"))
}
func phone(_ v: some View) -> some View { v.frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 52)) }
let pour = simulatePour(), shot = simulateShot()
let times = [495, 125, 270, 770]
func at(_ i: Int) -> Moment { Moment(trace: pour, i: i) }
func sheet<A: View, B: View>(_ name: String, _ a: @escaping (Moment, Palette) -> A, _ s: (Int, Palette) -> B) {
    save(HStack(spacing: 24) {
        ForEach(times, id: \.self) { phone(a(at($0), levelLight)) }
        phone(a(at(495), levelDark)); phone(s(255, levelLight))
    }.padding(24).background(.white), name)
}
sheet("1-level", { LevelView(m: $0, c: $1) }, { LevelShot(trace: shot, i: $0, c: $1) })
sheet("2-hillside", { HillView(m: $0, c: $1) }, { HillShot(trace: shot, i: $0, c: $1) })
sheet("3-from-above", { AboveView(m: $0, c: $1) }, { HillShot(trace: shot, i: $0, c: $1) })
let site = URL(filePath: CommandLine.arguments[2])
let family = ["dot-remote", "abcdash", "so-la", "demora", "dian"].compactMap { NSImage(contentsOf: site.appending(path: ".drafts/app-logos/\($0).png")) } + [NSImage(contentsOf: site.appending(path: "roce/icon.png"))!]
save(VStack(alignment: .leading, spacing: 44) { NameRow(kind: 0, mark: pool, family: family); NameRow(kind: 1, mark: goose, family: family); NameRow(kind: 2, mark: hill, family: family) }.padding(48).background(hex(0xF7F0E2)), "names")
// motion: a strip of frames, half a second apart, around the moments where the picture changes
func strip<V: View>(_ name: String, _ v: @escaping (Int) -> V, _ ix: [Int]) { save(HStack(spacing: 8) { ForEach(ix, id: \.self) { i in phone(v(i)).scaleEffect(0.5).frame(width: 201, height: 437) } }.padding(8).background(.white), name) }
let ix = [385, 398, 408, 416, 440, 470, 500, 560, 590, 600, 612]
strip("motion-level", { LevelView(m: at($0), c: levelLight) }, ix)
strip("motion-shot", { LevelShot(trace: shot, i: $0, c: levelLight) }, [10, 40, 80, 130, 160, 190, 220, 255, 300, 350, 430])

func words(_ t: String, _ d: String) -> some View { VStack(alignment: .leading, spacing: 6) { Text(t).font(.system(size: 46, weight: .medium, design: .serif)); Text(d).font(.system(size: 26, design: .serif)) }.foregroundStyle(hex(0x1E2A26)) }
func row<A: View, S: View>(_ t: String, _ d: String, _ a: @escaping (Moment, Palette) -> A, _ s: S) -> some View {
    VStack(alignment: .leading, spacing: 18) { words(t, d); HStack(spacing: 22) { ForEach(times, id: \.self) { phone(a(at($0), levelLight)) }; phone(a(at(495), levelDark)); phone(s) } } }
save(VStack(alignment: .leading, spacing: 64) {
    row("1. level (my pick)", "the stream is as wide as you pour, the posts are the right width, and the water climbs to the line", { LevelView(m: $0, c: $1) }, LevelShot(trace: shot, i: 255, c: levelLight))
    row("2. hillside", "the recipe comes towards you as a landscape, and you stay on the ground", { HillView(m: $0, c: $1) }, HillShot(trace: shot, i: 255, c: levelLight))
    row("3. from above", "the bed as you see it: your line follows the red mark round", { AboveView(m: $0, c: $1) }, HillShot(trace: shot, i: 255, c: levelLight))
    Text("pouring too fast, swirling, waiting, pouring too slowly, dark, espresso. simulated numbers, not a real brew").font(.system(size: 26, design: .serif)).foregroundStyle(hex(0x1E2A26))
}.padding(60).background(hex(0xF7F0E2)), "brew-screen-directions", scale: 0.75)
// a film of the chosen one, at 20 frames a second, three times as fast as a real brew
if CommandLine.arguments.contains("film") {
    try? FileManager.default.createDirectory(at: out.appending(path: "film"), withIntermediateDirectories: true)
    for n in 0..<300 { let i = min(n * 3 + 70, 1949), j = min(n * 440 / 300, 439)
        save(HStack(spacing: 20) { phone(LevelView(m: at(i), c: levelLight)); phone(LevelShot(trace: shot, i: j, c: levelDark)) }.padding(20).background(hex(0xF7F0E2)), "film/" + String(format: "%04d", n)) }
}
