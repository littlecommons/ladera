import SwiftUI

/// Logo proposals, each one stroke on a 100 by 100 field.
struct Mark { var name: String; var path: Path; var width: Double }

/// remanso, a still pool: the stream falls and opens into ripples.
let pool = Mark(name: "remanso", path: Path { p in
    p.move(to: .init(x: 50, y: 2)); p.addLine(to: .init(x: 50, y: 56))
    p.addCurve(to: .init(x: 62, y: 66), control1: .init(x: 50, y: 63), control2: .init(x: 54, y: 66))
    p.addCurve(to: .init(x: 69, y: 61), control1: .init(x: 67, y: 66), control2: .init(x: 69, y: 64))
    p.addCurve(to: .init(x: 50, y: 50), control1: .init(x: 69, y: 54), control2: .init(x: 61, y: 50))
    p.addCurve(to: .init(x: 14, y: 65), control1: .init(x: 28, y: 50), control2: .init(x: 14, y: 56))
    p.addCurve(to: .init(x: 52, y: 82), control1: .init(x: 14, y: 76), control2: .init(x: 32, y: 82))
    p.addCurve(to: .init(x: 88, y: 68), control1: .init(x: 70, y: 82), control2: .init(x: 84, y: 77))
}, width: 5.4)

/// chorrito, a little stream: a gooseneck kettle that is also a goose.
let goose = Mark(name: "chorrito", path: Path { p in
    p.move(to: .init(x: 5, y: 40))
    p.addCurve(to: .init(x: 24, y: 17), control1: .init(x: 10, y: 27), control2: .init(x: 15, y: 17))
    p.addCurve(to: .init(x: 34, y: 38), control1: .init(x: 34, y: 17), control2: .init(x: 37, y: 27))
    p.addCurve(to: .init(x: 34, y: 78), control1: .init(x: 30, y: 52), control2: .init(x: 22, y: 78))
    p.addLine(to: .init(x: 76, y: 78))
    p.addCurve(to: .init(x: 72, y: 44), control1: .init(x: 86, y: 78), control2: .init(x: 80, y: 54))
    p.addCurve(to: .init(x: 95, y: 34), control1: .init(x: 78, y: 26), control2: .init(x: 94, y: 22))
    p.addCurve(to: .init(x: 82, y: 58), control1: .init(x: 96, y: 45), control2: .init(x: 90, y: 54))
}, width: 5.4)

/// ladera, a hillside: three pours climb like terraces, with a swirl on the way.
let hill = Mark(name: "ladera", path: Path { p in
    p.move(to: .init(x: 4, y: 86))
    p.addCurve(to: .init(x: 26, y: 68), control1: .init(x: 14, y: 86), control2: .init(x: 16, y: 70))
    p.addCurve(to: .init(x: 42, y: 54), control1: .init(x: 40, y: 65), control2: .init(x: 48, y: 60))
    p.addCurve(to: .init(x: 30, y: 58), control1: .init(x: 37, y: 49), control2: .init(x: 29, y: 52))
    p.addCurve(to: .init(x: 52, y: 64), control1: .init(x: 31, y: 65), control2: .init(x: 42, y: 66))
    p.addCurve(to: .init(x: 70, y: 38), control1: .init(x: 64, y: 61), control2: .init(x: 60, y: 40))
    p.addCurve(to: .init(x: 96, y: 14), control1: .init(x: 84, y: 35), control2: .init(x: 82, y: 14))
}, width: 5.4)

struct Drawn: View {
    let mark: Mark; let color: Color; var weight = 1.0
    var body: some View { GeometryReader { g in let k = g.size.width / 100
        mark.path.applying(.init(scaleX: k, y: k)).stroke(color, style: .init(lineWidth: mark.width * weight * k, lineCap: .round, lineJoin: .round)) } }
}

enum Look: CaseIterable { case light, dark, tinted }
struct IconView: View {
    let kind: Int, look: Look
    var body: some View {
        let field = look == .light ? hex(0xF0DD7E) : look == .dark ? hex(0x1B1D12) : .black
        let deep = look == .light ? hex(0x175A58) : look == .dark ? hex(0x7CC3B4) : Color(white: 0.42)
        let cream = look == .light ? hex(0xFBF5DC) : look == .dark ? hex(0x10201D) : .white
        let line = look == .light ? hex(0x175A58) : look == .dark ? hex(0xF0DD7E) : .white
        GeometryReader { g in let S = g.size.width
            ZStack {
                field
                switch kind {
                case 0:
                    // the pool: colours change places at the surface
                    let water = Path { p in p.move(to: .init(x: 0, y: S * 0.42)); p.addCurve(to: .init(x: S, y: S * 0.42), control1: .init(x: S * 0.32, y: S * 0.375), control2: .init(x: S * 0.68, y: S * 0.465)); p.addLine(to: .init(x: S, y: S)); p.addLine(to: .init(x: 0, y: S)); p.closeSubpath() }
                    Drawn(mark: pool, color: line, weight: 1.3).frame(width: S, height: S)
                    water.fill(deep)
                    Drawn(mark: pool, color: cream, weight: 1.3).frame(width: S, height: S).mask(water)
                case 1:
                    Drawn(mark: goose, color: line, weight: 1.5).frame(width: S * 0.74, height: S * 0.74).offset(x: S * 0.0, y: -S * 0.02)
                default:
                    let h = Path { p in p.addPath(hill.path.applying(.init(scaleX: S / 100, y: S / 100))) }
                    let below = Path { p in p.addPath(h); p.addLine(to: .init(x: S * 1.1, y: S * 0.14)); p.addLine(to: .init(x: S * 1.1, y: S * 1.1)); p.addLine(to: .init(x: -S * 0.1, y: S * 1.1)); p.addLine(to: .init(x: -S * 0.1, y: S * 0.86)); p.closeSubpath() }
                    below.fill(deep)
                    Drawn(mark: hill, color: look == .light ? hex(0xC43B2E) : line, weight: 1.5)
                }
            }
        }
    }
}

struct Icon: View { let kind: Int, look: Look, size: Double
    var body: some View { IconView(kind: kind, look: look).frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.225, style: .continuous)) } }

struct NameRow: View {
    let kind: Int; let mark: Mark; let family: [NSImage]
    var body: some View {
        HStack(spacing: 40) {
            HStack(spacing: 20) { Drawn(mark: mark, color: hex(0x1E2A26)).frame(width: 84, height: 84)
                Text(mark.name).font(.system(size: 66, weight: .medium, design: .serif)).tracking(-2).foregroundStyle(hex(0x1E2A26)) }.frame(width: 400, alignment: .leading)
            Icon(kind: kind, look: .light, size: 170); Icon(kind: kind, look: .dark, size: 170); Icon(kind: kind, look: .tinted, size: 170)
            VStack(spacing: 14) { Icon(kind: kind, look: .light, size: 60); Icon(kind: kind, look: .light, size: 29) }
            HStack(spacing: 14) { ForEach(0..<family.count, id: \.self) { Image(nsImage: family[$0]).resizable().frame(width: 74, height: 74).clipShape(.rect(cornerRadius: 17, style: .continuous)) }
                Icon(kind: kind, look: .light, size: 74) }
        }
    }
}
