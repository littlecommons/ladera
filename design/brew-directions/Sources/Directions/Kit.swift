import SwiftUI

struct Palette { var field, deep, ink, soft, paper, alert: Color }
nonisolated func hex(_ v: UInt32) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }

let levelLight = Palette(field: hex(0xEBDD9C), deep: hex(0x1E5C5A), ink: hex(0x1E2A26), soft: hex(0xD8C67C), paper: hex(0xF9F3DC), alert: hex(0xC43B2E))
let levelDark = Palette(field: hex(0x232413), deep: hex(0x7CC3B4), ink: hex(0xF3ECCF), soft: hex(0x4A4926), paper: hex(0x12211E), alert: hex(0xFF8A70))

func num(_ s: CGFloat, _ w: Font.Weight = .medium) -> Font { .system(size: s, weight: w, design: .serif).monospacedDigit() }

/// Loops of a swirl in one line, the way a hand would draw it.
struct Swirl: Shape {
    var loops = 3.0, turn = 0.0
    nonisolated func path(in r: CGRect) -> Path {
        Path { p in
            let n = 240
            for i in 0...n {
                let u = Double(i) / Double(n)
                let a = u * loops * 2 * .pi + turn
                let rad = (0.28 + 0.72 * u)
                let pt = CGPoint(x: r.midX + cos(a) * rad * r.width / 2, y: r.midY + sin(a) * rad * r.height / 2)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
        }
    }
}
