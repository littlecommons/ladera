import Exchange
import Model
import PhotosUI
import SwiftUI

/// The person's own photo of a thing, or its drawing.
struct ThingPicture: View {
    let item: any Item
    let size: CGFloat
    /// Chosen a moment ago and not saved yet.
    var fresh: [UUID: Data] = [:]
    var body: some View {
        if let p = (item as? any Pictured)?.pictures?.first {
            Group { if let d = fresh[p.id], let i = UIImage(data: d) { Image(uiImage: i).resizable().scaledToFill() } else { PictureView(id: p.id, side: size * 1.5) } }
                .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.22)).accessibilityHidden(true)
        } else { DrawingView(drawing: .of(item)).frame(width: size, height: size) }
    }
}

/// Takes or chooses a photo, cuts it square, and can always go back to the drawing.
struct PhotoChoice: View {
    @Binding var pictures: [Picture]?
    @Binding var fresh: [UUID: Data]
    @State private var chosen: PhotosPickerItem?
    @State private var usesCamera = false
    @State private var usesPhotos = false
    @State private var isWorking = false
    @State private var hasFailed = false
    @State private var cutting: Cutting?
    private struct Cutting: Identifiable { let id = UUID(); let data: Data, image: UIImage }

    var body: some View {
        let has = pictures?.isEmpty == false
        VStack(alignment: .leading, spacing: 8) {
            FlowRow {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("camera", systemImage: "camera") { usesCamera = true } }
                    Button("photos", systemImage: "photo.on.rectangle") { usesPhotos = true }
                } label: { Label(has ? "another photo" : "use your own photo", systemImage: "camera") }
                    .menuStyle(.button).buttonStyle(ChipButton(rest: Theme.paper)).disabled(isWorking)
                if has { Button("back to the drawing") { withAnimation(.snappy) { pictures = nil; fresh = [:] } }.buttonStyle(ChipButton(rest: Theme.paper)) }
                if isWorking { ProgressView().frame(minHeight: 44) }
            }
            if hasFailed { Text("that photo couldn't be read. try another one.").font(.footnote).foregroundStyle(.alert) }
        }
        .photosPicker(isPresented: $usesPhotos, selection: $chosen, matching: .images)
        .onChange(of: chosen) { _, new in
            guard let new else { return }
            chosen = nil; isWorking = true
            Task { await open(try? await new.loadTransferable(type: Data.self)) }
        }
        .fullScreenCover(isPresented: $usesCamera) { Camera { d in isWorking = true; Task { await open(d) } }.ignoresSafeArea() }
        .sheet(item: $cutting) { c in PhotoCut(image: c.image) { x, y, side in Task { await keep(c.data, x, y, side) } } }
    }
    private func open(_ data: Data?) async {
        let small = await Task.detached { data.flatMap { Pictures.prepare($0) } }.value
        isWorking = false; hasFailed = small == nil
        // Waits until the camera or the photo library has gone, because two pages can't come up at once.
        try? await Task.sleep(for: .milliseconds(500))
        if let small, let i = UIImage(data: small) { cutting = Cutting(data: small, image: i) } else { hasFailed = true }
    }
    private func keep(_ data: Data, _ x: Double, _ y: Double, _ side: Double) async {
        guard let cut = await Task.detached(operation: { Pictures.square(data, x: x, y: y, side: side) }).value else { hasFailed = true; return }
        let p = Picture(); fresh = [p.id: cut]; withAnimation(.snappy) { pictures = [p] }
    }
}

/// Moves and enlarges a photo behind a square window.
struct PhotoCut: View {
    let image: UIImage
    /// The corner and the length of the square, as parts of the photo's short side.
    let use: (Double, Double, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = 1.0
    @State private var place = CGSize.zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero

    /// How far the photo can move before its edge would show in the window.
    private func held(_ p: CGSize, _ zoom: Double, _ window: CGFloat) -> CGSize {
        let s = window * zoom / min(image.size.width, image.size.height), w = max((image.size.width * s - window) / 2, 0), h = max((image.size.height * s - window) / 2, 0)
        return CGSize(width: min(max(p.width, -w), w), height: min(max(p.height, -h), h))
    }
    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let window = max(min(g.size.width - 40, g.size.height - 150), 120), now = min(max(zoom * pinch, 1), 5), at = held(CGSize(width: place.width + drag.width, height: place.height + drag.height), now, window)
                let s = window * now / min(image.size.width, image.size.height)
                VStack(spacing: 20) {
                    Image(uiImage: image).resizable().frame(width: image.size.width * s, height: image.size.height * s).offset(at)
                        .frame(width: window, height: window).clipShape(.rect(cornerRadius: window * 0.1)).contentShape(.rect)
                        .gesture(DragGesture().updating($drag) { v, d, _ in d = v.translation }.onEnded { v in place = held(CGSize(width: place.width + v.translation.width, height: place.height + v.translation.height), zoom, window) }
                            .simultaneously(with: MagnifyGesture().updating($pinch) { v, p, _ in p = v.magnification }.onEnded { v in zoom = min(max(zoom * v.magnification, 1), 5); place = held(place, zoom, window) }))
                        .accessibilityElement().accessibilityLabel("your photo, cut square").accessibilityAddTraits(.isImage)
                        .accessibilityZoomAction { a in zoom = min(max(zoom * (a.direction == .zoomIn ? 1.4 : 1 / 1.4), 1), 5); place = held(place, zoom, window) }
                    Text("move it with one finger, enlarge it with two").font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center)
                    Button("use it") {
                        let whole = window * zoom, p = held(place, zoom, window), w = image.size.width * whole / min(image.size.width, image.size.height), h = image.size.height * whole / min(image.size.width, image.size.height)
                        use(((w - window) / 2 - p.width) / whole, ((h - window) / 2 - p.height) / whole, 1 / zoom); dismiss()
                    }
                    .buttonStyle(BigButton())
                }
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .page().navigationTitle("your photo").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
        }
        .tint(.ink).interactiveDismissDisabled()
    }
}
