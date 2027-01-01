import Exchange
import Model
import SwiftUI

/// Pictures to frame, one after the other.
struct Framing: Identifiable {
    struct One: Identifiable { let id: UUID; let data: Data; var frame: Picture.Frame? }
    let id = UUID()
    var pictures: [One]
    var isNew = false
}

/// Moves, zooms and turns a picture behind a square window. The picture itself stays whole, only the frame is kept,
/// so it can always be framed again. Every place that takes a picture uses this one screen.
struct FramingScreen: View {
    let framing: Framing
    /// A coffee's first picture is square in the list and wider on its page. Both are shown while framing.
    var showsPage = false
    /// The frame, and whether it is the one a picture has anyway.
    let keep: (Framing.One, Picture.Frame, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var index = 0
    @State private var image: UIImage?
    @State private var frame = Picture.Frame(x: 0, y: 0, side: 1)
    @State private var hasFailed = false
    /// How light it is, when its background is see-through. It may then be smaller than the window.
    @State private var light: Double?
    /// Where an untouched picture starts, before any turn.
    @State private var start = Picture.Frame(x: 0, y: 0, side: 1)

    private var isCutOut: Bool { light != nil }
    private var one: Framing.One { framing.pictures[index] }
    private var isLast: Bool { index == framing.pictures.count - 1 }
    /// The picture as it stands now, after the quarter turns.
    private var turned: UIImage? { image?.cgImage.map { UIImage(cgImage: $0, scale: 1, orientation: [.up, .right, .down, .left][frame.quarter]) } }
    private var size: CGSize { turned?.size ?? CGSize(width: 1, height: 1) }
    private var furthest: Double { Picture.Frame.largest(width: size.width, height: size.height, isCutOut: isCutOut) }
    /// As close as it can get before it looks coarse.
    private var closest: Double { let short = Double(min(size.width, size.height)); return min(1 / min(max(short / 256, 2), 8), start.side / 2) }

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let isWide = g.size.width > g.size.height * 1.15, isShort = g.size.height < (isWide ? 500 : 620) || type.isAccessibilitySize
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
                layout {
                    stage
                    VStack(spacing: 16) {
                        ViewThatFits(in: .vertical) { controls(isShort: isShort); ScrollView { controls(isShort: isShort) }.scrollIndicators(.hidden) }
                        Button(isLast ? tr("done") : tr("next")) { use() }.buttonStyle(BigButton()).keyboardShortcut(.defaultAction).disabled(image == nil)
                    }
                    .padding(.horizontal, 20).padding(.bottom, 16)
                    .frame(maxWidth: isWide ? min(g.size.width * 0.46, 420) : 560)
                    .frame(maxHeight: isWide ? CGFloat.infinity : max(g.size.height * (type.isAccessibilitySize ? 0.5 : 0.42), min(g.size.height * 0.55, 310))).fixedSize(horizontal: false, vertical: !isWide)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .page()
            .navigationTitle(framing.pictures.count > 1 ? tr("picture \(index + 1) of \(framing.pictures.count)") : tr("your picture")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(framing.pictures.count > 1 ? tr("leave out") : tr("cancel")) { next() }.keyboardShortcut(.cancelAction) } }
        }
        .tint(.ink)
        .task(id: index) {
            let data = one.data; image = nil
            let read = await Task.detached { () -> (UIImage, Double?, Picture.Frame)? in
                guard let i = UIImage(data: data)?.preparingForDisplay(), let c = i.cgImage else { return nil }
                let light = Pictures.isCutOut(c) ? Pictures.light(c) : nil
                return (i, light, Pictures.start(c, isCutOut: light != nil))
            }.value
            image = read?.0; light = read?.1; hasFailed = read == nil
            start = read?.2 ?? start; frame = one.frame ?? start
            frame = within(frame)
        }
    }

    private var stage: some View {
        GeometryReader { g in
            let window = max(min(g.size.width - 40, g.size.height - 24, 640), 80)
            ZStack {
                if let light { CutOutTile(light: light).frame(width: window, height: window).clipShape(.rect(cornerRadius: window * 0.12)) }
                if let turned {
                    FramedPicture(image: turned, window: window, closest: closest, furthest: furthest, first: start.side, isCutOut: isCutOut, frame: $frame)
                        .accessibilityElement().accessibilityLabel(tr("your picture")).accessibilityAddTraits(.isImage).accessibilityValue(words)
                        .accessibilityHint(tr("swipe up or down to zoom. more ways to move it are in the actions."))
                        .accessibilityAdjustableAction { zoom($0 == .increment ? 1.3 : 1 / 1.3) }
                        .accessibilityZoomAction { zoom($0.direction == .zoomIn ? 1.3 : 1 / 1.3) }
                        .accessibilityActions {
                            ForEach(ways, id: \.name) { w in Button(tr("show more of the \(w.name)")) { move(w.x, w.y) } }
                            Button(tr("turn right")) { turn() }
                        }
                } else if hasFailed { Text(tr("this picture couldn't be read.")).foregroundStyle(.alert) } else { ProgressView() }
                // What is outside the window stays visible, so it's clear what there is to move to.
                Window(side: window).fill(Theme.paper.opacity(0.78), style: FillStyle(eoFill: true)).allowsHitTesting(false).accessibilityHidden(true)
                RoundedRectangle(cornerRadius: window * 0.12).strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1).frame(width: window, height: window).allowsHitTesting(false).accessibilityHidden(true)
            }
            .frame(width: g.size.width, height: g.size.height).clipped()
        }
    }

    /// Where room is short, the buttons come first and the hint last.
    private func controls(isShort: Bool) -> some View {
        VStack(spacing: 16) {
            if !isShort { hint }
            // The same without gestures.
            if isShort { buttons }
            if showsPage, index == 0, let turned {
                HStack(alignment: .top, spacing: 20) {
                    FramedPreview(image: turned, light: light, frame: frame, shape: 1, words: tr("in the list"))
                    FramedPreview(image: turned, light: light, frame: frame, shape: PictureView.page, words: tr("on its page"))
                }
                .accessibilityHidden(true)
            }
            if isShort { hint } else { buttons }
        }
        .frame(maxWidth: .infinity)
    }
    private var hint: some View { Text(tr("move it with one finger, zoom with two or tap twice")).font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
    private var buttons: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 8) { zooms; others }.fixedSize(); VStack(spacing: 8) { HStack(spacing: 8) { zooms }; HStack(spacing: 8) { others }.fixedSize() }; VStack(spacing: 8) { HStack(spacing: 8) { zooms }; others } }
            .buttonStyle(ChipButton()).disabled(image == nil)
    }
    @ViewBuilder private var zooms: some View {
        Button(tr("zoom out"), systemImage: "minus.magnifyingglass") { zoom(1 / 1.3) }.labelStyle(.iconOnly).disabled(frame.side > furthest * 0.999)
        Button(tr("zoom in"), systemImage: "plus.magnifyingglass") { zoom(1.3) }.labelStyle(.iconOnly).disabled(frame.side < closest * 1.001)
    }
    @ViewBuilder private var others: some View {
        Button(tr("turn"), systemImage: "rotate.right") { turn() }
        Button(tr("start over")) { frame = start }.disabled(isPlain)
    }

    private var isPlain: Bool { frame.isLike(start) }
    private func within(_ f: Picture.Frame) -> Picture.Frame { f.inside(width: size.width, height: size.height, isCutOut: isCutOut) }
    private func use() { keep(one, frame, isPlain); next() }
    private func next() { if isLast { dismiss() } else { index += 1 } }

    /// Closer or further, around what is in the middle of the window.
    private func zoom(_ by: Double) {
        let side = min(max(frame.side / by, closest), furthest), d = (frame.side - side) / 2
        frame = within(Picture.Frame(x: frame.x + d, y: frame.y + d, side: side, turns: frame.turns)); say()
    }
    private func move(_ x: Double, _ y: Double) { frame = within(Picture.Frame(x: frame.x + x * frame.side * 0.25, y: frame.y + y * frame.side * 0.25, side: frame.side, turns: frame.turns)); say() }
    private func turn() { frame = frame.turned(width: size.width, height: size.height, isCutOut: isCutOut); say() }
    private func say() { AccessibilityNotification.Announcement(words).post() }

    private var room: (x: ClosedRange<Double>, y: ClosedRange<Double>) { Picture.Frame.places(side: frame.side, width: size.width, height: size.height, isCutOut: isCutOut) }
    /// Only the directions with something left to see.
    private var ways: [(name: String, x: Double, y: Double)] {
        [(tr("left"), -1.0, 0.0, frame.x > room.x.lowerBound + 0.001), (tr("right"), 1, 0, frame.x < room.x.upperBound - 0.001), (tr("top"), 0, -1, frame.y > room.y.lowerBound + 0.001), (tr("bottom"), 0, 1, frame.y < room.y.upperBound - 0.001)].filter(\.3).map { ($0.0, $0.1, $0.2) }
    }
    private var words: String {
        func part(_ v: Double, _ r: ClosedRange<Double>, _ low: String, _ high: String) -> String? { let all = r.upperBound - r.lowerBound, at = (v - r.lowerBound) / all; return all < 0.02 ? nil : at < 0.34 ? low : at > 0.66 ? high : nil }
        let zoom = start.side / frame.side
        let place = [part(frame.y, room.y, tr("top"), tr("bottom")), part(frame.x, room.x, tr("left"), tr("right"))].compactMap { $0 }.joined(separator: " ")
        return [abs(zoom - 1) < 0.02 ? tr("not zoomed") : tr("\(Say.number(zoom, zoom < 1 ? 2 : 1)) times its first size"), place.isEmpty ? tr("showing the middle") : tr("showing the \(place)"), frame.quarter == 0 ? nil : ["", tr("turned right"), tr("upside down"), tr("turned left")][frame.quarter]].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Everything but a rounded square in the middle.
nonisolated private struct Window: SwiftUI.Shape {
    let side: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(r); p.addRoundedRect(in: CGRect(x: r.midX - side / 2, y: r.midY - side / 2, width: side, height: side), cornerSize: CGSize(width: side * 0.12, height: side * 0.12)); return p
    }
}

/// How a place of some shape will show it.
private struct FramedPreview: View {
    let image: UIImage, light: Double?, frame: Picture.Frame, shape: Double, words: String
    private let height = 64.0
    var body: some View {
        let a = frame.area(shape: shape, width: image.size.width, height: image.size.height, isCutOut: light != nil), s = height / a.height
        VStack(spacing: 5) {
            Color.clear.frame(width: height * shape, height: height)
                .overlay(alignment: .topLeading) { Image(uiImage: image).resizable().frame(width: image.size.width * s, height: image.size.height * s).offset(x: -a.minX * s, y: -a.minY * s) }
                .background { if let light { CutOutTile(light: light) } }
                .clipShape(.rect(cornerRadius: 10))
            Text(words).font(.footnote).foregroundStyle(.quiet)
        }
    }
}

/// The picture under the window. A scroll view follows the finger, keeps going a little, and settles back by itself.
private struct FramedPicture: UIViewRepresentable {
    let image: UIImage
    let window: CGFloat
    let closest, furthest, first: Double
    let isCutOut: Bool
    @Binding var frame: Picture.Frame

    func makeUIView(context: Context) -> Board { let b = Board(); b.moved = { [$frame] in $frame.wrappedValue = $0 }; return b }
    func updateUIView(_ b: Board, context: Context) { b.moved = { [$frame] in $frame.wrappedValue = $0 }; b.show(image, frame, opening: window, closest: closest, furthest: furthest, first: first, isCutOut: isCutOut) }

    final class Board: UIScrollView, UIScrollViewDelegate {
        var moved: (Picture.Frame) -> Void = { _ in }
        private let picture = UIImageView()
        /// The short side of the picture before zooming, in points.
        private let unit = 1000.0
        private var known = Picture.Frame(x: 0, y: 0, side: 1)
        private var opening = 0.0, closest = 0.5, furthest = 1.0, first = 1.0, isCutOut = false, laid = CGSize.zero, isSetting = false, hasShown = false

        init() {
            super.init(frame: .zero)
            delegate = self; contentInsetAdjustmentBehavior = .never; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
            alwaysBounceVertical = true; alwaysBounceHorizontal = true; decelerationRate = .fast; backgroundColor = .clear; scrollsToTop = false
            addSubview(picture)
            let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice)); twice.numberOfTapsRequired = 2; addGestureRecognizer(twice)
        }
        required init?(coder: NSCoder) { nil }

        func show(_ image: UIImage, _ f: Picture.Frame, opening: CGFloat, closest: Double, furthest: Double, first: Double, isCutOut: Bool) {
            let isTurned = picture.image?.imageOrientation != image.imageOrientation || picture.image?.cgImage !== image.cgImage
            let hasRoom = self.opening != opening || self.closest != closest || self.furthest != furthest || self.isCutOut != isCutOut
            guard isTurned || hasRoom || f != known else { return }
            let isMove = !isTurned && !hasRoom && hasShown
            known = f; self.opening = opening; self.closest = closest; self.furthest = furthest; self.first = first; self.isCutOut = isCutOut
            if isTurned { picture.image = image }
            place(animated: isMove && !UIAccessibility.isReduceMotionEnabled, resized: isTurned)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size != laid { laid = bounds.size; place(animated: false, resized: false) }
        }
        /// The corner of the window.
        private var edge: CGPoint { CGPoint(x: (bounds.width - opening) / 2, y: (bounds.height - opening) / 2) }
        private func inside(_ f: Picture.Frame, _ s: CGSize) -> Picture.Frame { f.inside(width: s.width, height: s.height, isCutOut: isCutOut) }
        private func place(animated: Bool, resized: Bool) {
            guard let size = picture.image?.size, bounds.width > 0, opening > 0 else { return }
            hasShown = true; isSetting = true
            let change = { [self] in
                let short = min(size.width, size.height)
                if resized || contentSize == .zero {
                    // Back to its own size first, so that the zoom counts from there.
                    minimumZoomScale = 0.001; zoomScale = 1
                    picture.frame = CGRect(x: 0, y: 0, width: size.width / short * unit, height: size.height / short * unit); contentSize = picture.frame.size
                }
                // A photo stops at the edge of the window. A cut-out goes on until its edge is in the middle.
                let v = isCutOut ? bounds.height / 2 : edge.y, h = isCutOut ? bounds.width / 2 : edge.x
                contentInset = UIEdgeInsets(top: v, left: h, bottom: v, right: h)
                minimumZoomScale = opening / unit / furthest; maximumZoomScale = opening / unit / closest
                zoomScale = opening / unit / known.side
                contentOffset = CGPoint(x: known.x * unit * zoomScale - edge.x, y: known.y * unit * zoomScale - edge.y)
            }
            if animated { UIView.animate(springDuration: 0.35, bounce: 0) { change() } completion: { [weak self] _ in self?.isSetting = false } } else { change(); isSetting = false }
        }

        func viewForZooming(in _: UIScrollView) -> UIView? { picture }
        func scrollViewDidScroll(_: UIScrollView) { tell() }
        func scrollViewDidZoom(_: UIScrollView) { tell() }
        func scrollViewWillBeginDragging(_: UIScrollView) { isSetting = false }
        func scrollViewWillBeginZooming(_: UIScrollView, with _: UIView?) { isSetting = false }
        /// Pulled too far, it says the nearest place that has picture everywhere, which is where it settles.
        private func tell() {
            guard !isSetting, let size = picture.image?.size, zoomScale > 0 else { return }
            let s = unit * zoomScale, f = inside(Picture.Frame(x: (contentOffset.x + edge.x) / s, y: (contentOffset.y + edge.y) / s, side: min(max(opening / s, closest), furthest), turns: known.turns), size)
            if f != known { known = f; moved(f) }
        }
        @objc private func tappedTwice(_ t: UITapGestureRecognizer) {
            guard let size = picture.image?.size else { return }
            let at = t.location(in: picture), f = known, isClose = f.side < first * 0.75, side = isClose ? first : max(first * 0.4, closest)
            // Back out around the middle, closer in around the finger.
            let x = isClose ? f.x + f.side / 2 : at.x / unit, y = isClose ? f.y + f.side / 2 : at.y / unit
            known = inside(Picture.Frame(x: x - side / 2, y: y - side / 2, side: side, turns: f.turns), size)
            place(animated: !UIAccessibility.isReduceMotionEnabled, resized: false); moved(known)
        }
    }
}
