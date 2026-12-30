// Draws the icon: ladera, a hillside. Three pours climb like terraces, with a swirl on the way.
// swift tools/make-icon.swift
import AppKit
func draw(_ name: String, field: UInt32, hill: UInt32, line: UInt32) {
    let n = 1024, c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func color(_ v: UInt32) -> CGColor { CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1) }
    c.setFillColor(color(field)); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
    // The drawing is 100 by 100 with its start at the top left.
    c.translateBy(x: 0, y: 1024); c.scaleBy(x: 10.24, y: -10.24)
    let slope = CGMutablePath()
    slope.move(to: .init(x: 4, y: 86))
    for (a, b, to) in [((14, 86), (16, 70), (26, 68)), ((42, 65), (52, 58), (44, 49)), ((37, 41), (24, 45), (27, 55)),
                       ((30, 65), (42, 66), (54, 64)), ((65, 61), (60, 40), (71, 38)), ((84, 35), (82, 14), (96, 14))] as [((Int, Int), (Int, Int), (Int, Int))] {
        slope.addCurve(to: .init(x: to.0, y: to.1), control1: .init(x: a.0, y: a.1), control2: .init(x: b.0, y: b.1))
    }
    let ground = slope.mutableCopy()!
    for p in [(110, 14), (110, 110), (-10, 110), (-10, 86)] { ground.addLine(to: .init(x: p.0, y: p.1)) }
    ground.closeSubpath()
    c.addPath(ground); c.setFillColor(color(hill)); c.fillPath()
    // The line goes on past both sides, so the rounded corners never show an end.
    let whole = CGMutablePath(); whole.move(to: .init(x: -10, y: 86)); whole.addLine(to: .init(x: 4, y: 86)); whole.addPath(slope); whole.addLine(to: .init(x: 110, y: 14))
    c.addPath(whole); c.setStrokeColor(color(line)); c.setLineWidth(7.4); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
    let url = URL(filePath: "App/Assets.xcassets/AppIcon.appiconset/\(name).png")
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}
draw("light", field: 0xEBDD9C, hill: 0x1E5C5A, line: 0xC43B2E)
draw("dark", field: 0x232413, hill: 0x7CC3B4, line: 0xEBDD9C)
draw("tinted", field: 0x1C1C1C, hill: 0x6B6B6B, line: 0xFFFFFF)
