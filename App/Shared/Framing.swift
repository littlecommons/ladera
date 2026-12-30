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

    private var one: Framing.One { framing.pictures[index] }
    private var isLast: Bool { index == framing.pictures.count - 1 }
    /// The picture as it stands now, after the quarter turns.
    private var turned: UIImage? { image?.cgImage.map { UIImage(cgImage: $0, scale: 1, orientation: [.up, .right, .down, .left][frame.quarter]) } }
    private var size: CGSize { turned?.size ?? CGSize(width: 1, height: 1) }
    private var middle: Picture.Frame { .middle(width: size.width, height: size.height) }
    /// As close as it can get before it looks coarse.
    private var closest: Double { 1 / min(max(min(size.width, size.height) / 256, 2), 8) }

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let isWide = g.size.width > g.size.height * 1.15, isShort = g.size.height < (isWide ? 500 : 620) || type.isAccessibilitySize
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
                layout {
                    stage
                    VStack(spacing: 16) {
                        ViewThatFits(in: .vertical) { controls(isShort: isShort); ScrollView { controls(isShort: isShort) }.scrollIndicators(.hidden) }
                        Button(isLast ? "done" : "next") { use() }.buttonStyle(BigButton()).keyboardShortcut(.defaultAction).disabled(image == nil)
                    }
                    .padding(.horizontal, 20).padding(.bottom, 16)
                    .frame(maxWidth: isWide ? min(g.size.width * 0.46, 420) : 560)
                    .frame(maxHeight: isWide ? CGFloat.infinity : max(g.size.height * (type.isAccessibilitySize ? 0.5 : 0.42), min(g.size.height * 0.55, 310))).fixedSize(horizontal: false, vertical: !isWide)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .page()
            .navigationTitle(framing.pictures.count > 1 ? "picture \(index + 1) of \(framing.pictures.count)" : "your picture").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(framing.pictures.count > 1 ? "leave out" : "cancel") { next() }.keyboardShortcut(.cancelAction) } }
        }
        .tint(.ink)
        .task(id: index) {
            let data = one.data; image = nil
            let read = await Task.detached { UIImage(data: data)?.preparingForDisplay() }.value
            image = read; hasFailed = read == nil
            let upright = read?.size ?? CGSize(width: 1, height: 1)
            frame = one.frame ?? .middle(width: upright.width, height: upright.height)
            frame = frame.within(size)
        }
    }

    private var stage: some View {
        GeometryReader { g in
            let window = max(min(g.size.width - 40, g.size.height - 24, 640), 80)
            ZStack {
                if let turned {
                    FramedPicture(image: turned, window: window, closest: closest, frame: $frame)
                        .accessibilityElement().accessibilityLabel("your picture").accessibilityAddTraits(.isImage).accessibilityValue(words)
                        .accessibilityHint("swipe up or down to zoom. more ways to move it are in the actions.")
                        .accessibilityAdjustableAction { zoom($0 == .increment ? 1.3 : 1 / 1.3) }
                        .accessibilityZoomAction { zoom($0.direction == .zoomIn ? 1.3 : 1 / 1.3) }
                        .accessibilityActions {
                            ForEach(ways, id: \.name) { w in Button("show more of the \(w.name)") { move(w.x, w.y) } }
                            Button("turn right") { turn() }
                        }
                } else if hasFailed { Text("this picture couldn't be read.").foregroundStyle(.alert) } else { ProgressView() }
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
                    FramedPreview(image: turned, frame: frame, shape: 1, words: "in the list")
                    FramedPreview(image: turned, frame: frame, shape: PictureView.page, words: "on its page")
                }
                .accessibilityHidden(true)
            }
            if isShort { hint } else { buttons }
        }
        .frame(maxWidth: .infinity)
    }
    private var hint: some View { Text("move it with one finger, zoom with two or tap twice").font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
    private var buttons: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 8) { zooms; others }.fixedSize(); VStack(spacing: 8) { HStack(spacing: 8) { zooms }; HStack(spacing: 8) { others }.fixedSize() }; VStack(spacing: 8) { HStack(spacing: 8) { zooms }; others } }
            .buttonStyle(ChipButton()).disabled(image == nil)
    }
    @ViewBuilder private var zooms: some View {
        Button("zoom out", systemImage: "minus.magnifyingglass") { zoom(1 / 1.3) }.labelStyle(.iconOnly).disabled(frame.side > 0.999)
        Button("zoom in", systemImage: "plus.magnifyingglass") { zoom(1.3) }.labelStyle(.iconOnly).disabled(frame.side < closest * 1.001)
    }
    @ViewBuilder private var others: some View {
        Button("turn", systemImage: "rotate.right") { turn() }
        Button("start over") { let isUpright = frame.quarter % 2 == 0; frame = .middle(width: isUpright ? size.width : size.height, height: isUpright ? size.height : size.width) }.disabled(isPlain)
    }

    private var isPlain: Bool { frame.isPlain(width: size.width, height: size.height) }
    private func use() { keep(one, frame, isPlain); next() }
    private func next() { if isLast { dismiss() } else { index += 1 } }

    /// Closer or further, around what is in the middle of the window.
    private func zoom(_ by: Double) {
        let side = min(max(frame.side / by, closest), 1), d = (frame.side - side) / 2
        frame = Picture.Frame(x: frame.x + d, y: frame.y + d, side: side, turns: frame.turns).within(size); say()
    }
    private func move(_ x: Double, _ y: Double) { frame = Picture.Frame(x: frame.x + x * frame.side * 0.25, y: frame.y + y * frame.side * 0.25, side: frame.side, turns: frame.turns).within(size); say() }
    private func turn() { frame = frame.turned(width: size.width, height: size.height); say() }
    private func say() { AccessibilityNotification.Announcement(words).post() }

    private var room: (x: Double, y: Double) { let s = max(min(size.width, size.height), 1); return (size.width / s - frame.side, size.height / s - frame.side) }
    /// Only the directions with something left to see.
    private var ways: [(name: String, x: Double, y: Double)] {
        [("left", -1.0, 0.0, frame.x > 0.001), ("right", 1, 0, frame.x < room.x - 0.001), ("top", 0, -1, frame.y > 0.001), ("bottom", 0, 1, frame.y < room.y - 0.001)].filter(\.3).map { ($0.0, $0.1, $0.2) }
    }
    private var words: String {
        func part(_ v: Double, _ room: Double, _ low: String, _ high: String) -> String? { room < 0.02 ? nil : v / room < 0.34 ? low : v / room > 0.66 ? high : nil }
        let place = [part(frame.y, room.y, "top", "bottom"), part(frame.x, room.x, "left", "right")].compactMap { $0 }.joined(separator: " ")
        return [frame.side > 0.99 ? "not zoomed" : "zoomed \(Say.number(1 / frame.side)) times", place.isEmpty ? "showing the middle" : "showing the \(place)", frame.quarter == 0 ? nil : ["", "turned right", "upside down", "turned left"][frame.quarter]].compactMap { $0 }.joined(separator: ", ")
    }
}

private extension Picture.Frame { func within(_ s: CGSize) -> Self { inside(width: s.width, height: s.height) } }

/// Everything but a rounded square in the middle.
nonisolated private struct Window: SwiftUI.Shape {
    let side: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(r); p.addRoundedRect(in: CGRect(x: r.midX - side / 2, y: r.midY - side / 2, width: side, height: side), cornerSize: CGSize(width: side * 0.12, height: side * 0.12)); return p
    }
}

/// How a place of some shape will show it.
private struct FramedPreview: View {
    let image: UIImage, frame: Picture.Frame, shape: Double, words: String
    private let height = 64.0
    var body: some View {
        let a = frame.area(shape: shape, width: image.size.width, height: image.size.height), s = height / a.height
        VStack(spacing: 5) {
            Color.clear.frame(width: height * shape, height: height)
                .overlay(alignment: .topLeading) { Image(uiImage: image).resizable().frame(width: image.size.width * s, height: image.size.height * s).offset(x: -a.minX * s, y: -a.minY * s) }
                .clipShape(.rect(cornerRadius: 10))
            Text(words).font(.footnote).foregroundStyle(.quiet)
        }
    }
}

/// The picture under the window. A scroll view follows the finger, keeps going a little, and settles back by itself.
private struct FramedPicture: UIViewRepresentable {
    let image: UIImage
    let window: CGFloat
    let closest: Double
    @Binding var frame: Picture.Frame

    func makeUIView(context: Context) -> Board { let b = Board(); b.moved = { [$frame] in $frame.wrappedValue = $0 }; return b }
    func updateUIView(_ b: Board, context: Context) { b.moved = { [$frame] in $frame.wrappedValue = $0 }; b.show(image, frame, opening: window, closest: closest) }

    final class Board: UIScrollView, UIScrollViewDelegate {
        var moved: (Picture.Frame) -> Void = { _ in }
        private let picture = UIImageView()
        /// The short side of the picture before zooming, in points.
        private let unit = 1000.0
        private var known = Picture.Frame(x: 0, y: 0, side: 1)
        private var opening = 0.0, closest = 0.5, laid = CGSize.zero, isSetting = false, hasShown = false

        init() {
            super.init(frame: .zero)
            delegate = self; contentInsetAdjustmentBehavior = .never; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
            alwaysBounceVertical = true; alwaysBounceHorizontal = true; decelerationRate = .fast; backgroundColor = .clear; scrollsToTop = false
            addSubview(picture)
            let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice)); twice.numberOfTapsRequired = 2; addGestureRecognizer(twice)
        }
        required init?(coder: NSCoder) { nil }

        func show(_ image: UIImage, _ f: Picture.Frame, opening: CGFloat, closest: Double) {
            let isTurned = picture.image?.imageOrientation != image.imageOrientation || picture.image?.cgImage !== image.cgImage
            let hasRoom = self.opening != opening || self.closest != closest
            guard isTurned || hasRoom || f != known else { return }
            let isMove = !isTurned && !hasRoom && hasShown
            known = f; self.opening = opening; self.closest = closest
            if isTurned { picture.image = image }
            place(animated: isMove && !UIAccessibility.isReduceMotionEnabled, resized: isTurned)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size != laid { laid = bounds.size; place(animated: false, resized: false) }
        }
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
                contentInset = UIEdgeInsets(top: (bounds.height - opening) / 2, left: (bounds.width - opening) / 2, bottom: (bounds.height - opening) / 2, right: (bounds.width - opening) / 2)
                minimumZoomScale = opening / unit; maximumZoomScale = opening / unit / closest
                zoomScale = opening / unit / known.side
                contentOffset = CGPoint(x: known.x * unit * zoomScale - contentInset.left, y: known.y * unit * zoomScale - contentInset.top)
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
            let s = unit * zoomScale, f = Picture.Frame(x: (contentOffset.x + contentInset.left) / s, y: (contentOffset.y + contentInset.top) / s, side: min(max(opening / s, closest), 1), turns: known.turns).within(size)
            if f != known { known = f; moved(f) }
        }
        @objc private func tappedTwice(_ t: UITapGestureRecognizer) {
            guard let size = picture.image?.size else { return }
            let at = t.location(in: picture), f = known, side = f.side < 0.75 ? 1 : max(0.4, closest)
            // Back out around the middle, closer in around the finger.
            let x = f.side < 0.75 ? f.x + f.side / 2 : at.x / unit, y = f.side < 0.75 ? f.y + f.side / 2 : at.y / unit
            known = Picture.Frame(x: x - side / 2, y: y - side / 2, side: side, turns: f.turns).within(size)
            place(animated: !UIAccessibility.isReduceMotionEnabled, resized: false); moved(known)
        }
    }
}
