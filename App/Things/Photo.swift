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
            PictureView(p, side: size * 1.5, fresh: fresh[p.id]).frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.22)).accessibilityHidden(true)
        } else { DrawingView(drawing: .of(item)).frame(width: size, height: size) }
    }
}

/// Takes or chooses a photo, frames it, and can always go back to the drawing.
struct PhotoChoice: View {
    @Binding var pictures: [Picture]?
    @Binding var fresh: [UUID: Data]
    @State private var chosen: PhotosPickerItem?
    @State private var usesCamera = false
    @State private var usesPhotos = false
    @State private var isWorking = false
    @State private var canPaste = false
    @State private var hasFailed = false
    @State private var framing: Framing?
    /// Set when the photo itself is touched.
    @Binding var reframes: Bool
    @Environment(Library.self) private var library

    var body: some View {
        let has = pictures?.isEmpty == false
        VStack(alignment: .leading, spacing: 8) {
            FlowRow {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button(tr("camera"), systemImage: "camera") { usesCamera = true } }
                    Button(tr("photos"), systemImage: "photo.on.rectangle") { usesPhotos = true }
                    if canPaste { Button(tr("paste"), systemImage: "doc.on.clipboard") { let d = CopiedPicture.read(); isWorking = true; Task { await open(d) } } }
                } label: { Label(has ? tr("another photo") : tr("use your own photo"), systemImage: "camera") }
                    .menuStyle(.button).buttonStyle(ChipButton(rest: Theme.paper)).disabled(isWorking)
                if has { Button(tr("zoom and move"), systemImage: "crop") { reframe() }.buttonStyle(ChipButton(rest: Theme.paper)) }
                if has { Button(tr("use the drawing")) { withAnimation(.snappy) { pictures = nil; fresh = [:] } }.buttonStyle(ChipButton(rest: Theme.paper)) }
                if isWorking { ProgressView().frame(minHeight: 44) }
            }
            if hasFailed { Text(tr("that photo couldn't be read. try another one.")).font(.footnote).foregroundStyle(.alert) }
        }
        .watchesCopied($canPaste)
        .photosPicker(isPresented: $usesPhotos, selection: $chosen, matching: .images)
        .onChange(of: chosen) { _, new in
            guard let new else { return }
            chosen = nil; isWorking = true
            Task { await open(try? await new.loadTransferable(type: Data.self)) }
        }
        .fullScreenCover(isPresented: $usesCamera) { Camera { d in isWorking = true; Task { await open(d) } }.ignoresSafeArea() }
        .onChange(of: reframes) { _, now in if now { reframes = false; reframe() } }
        .fullScreenCover(item: $framing) { f in
            FramingScreen(framing: f) { one, frame, isPlain in
                if f.isNew { fresh = [one.id: one.data] }
                withAnimation(.snappy) { pictures = [Picture(id: one.id, frame: isPlain ? nil : frame)] }
            }
        }
    }
    private func open(_ data: Data?) async {
        let small = await Task.detached { data.flatMap { Pictures.prepare($0) } }.value
        isWorking = false; hasFailed = small == nil
        // Waits until the camera or the photo library has gone, because two pages can't come up at once.
        try? await Task.sleep(for: .milliseconds(500))
        if let small { framing = Framing(pictures: [.init(id: UUID(), data: small)], isNew: true) }
    }
    private func reframe() {
        guard let p = pictures?.first else { return }
        Task { if let d = await library.pictureData(p.id, fresh: fresh) { framing = Framing(pictures: [.init(id: p.id, data: d, frame: p.frame)]) } }
    }
}
