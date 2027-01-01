import Exchange
import Model
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Adds pictures from the camera or the photo library. They are made smaller, lose where they were taken, and are framed one after the other.
struct PicturePicker: View {
    @Binding var pictures: [Picture]
    /// New ones, kept here until the item is saved.
    @Binding var added: [UUID: Data]
    /// Called with each new picture, small and upright.
    var onAdd: (Data) async -> Void = { _ in }
    @State private var chosen: [PhotosPickerItem] = []
    @State private var usesCamera = false
    @State private var usesPhotos = false
    @State private var isWorking = false
    @State private var canPaste = false
    @State private var framing: Framing?
    /// Without it a new picture is added whole, and framing is there for who wants it.
    var framesNew = true
    /// The first picture is also shown wide, on the page of what it belongs to.
    var showsPage = false
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var type

    /// Said on the empty block. With it, the pictures are the large first thing of the page.
    var invitation: String?
    private var side: CGFloat { invitation == nil ? 150 : 200 }

    var body: some View {
        Group { if let invitation, pictures.isEmpty { empty(invitation) } else { strip } }
            .watchesCopied($canPaste)
            .photosPicker(isPresented: $usesPhotos, selection: $chosen, maxSelectionCount: 6, matching: .images)
            .onChange(of: chosen) { _, items in
                guard !items.isEmpty else { return }
                isWorking = true
                Task { var all: [Data] = []; for i in items { if let d = try? await i.loadTransferable(type: Data.self) { all.append(d) } }; chosen = []; await add(all) }
            }
            .fullScreenCover(isPresented: $usesCamera) { Camera { d in isWorking = true; Task { await add([d]) } }.ignoresSafeArea() }
            .fullScreenCover(item: $framing) { f in FramingScreen(framing: f, showsPage: showsPage && (pictures.isEmpty || f.pictures.first?.id == pictures.first?.id)) { one, frame, isPlain in keep(one, isPlain && framesNew ? nil : frame, isNew: f.isNew) } }
    }

    /// No picture yet: the field, and the two ways to get one as the water below it.
    private func empty(_ words: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) { Text(words).font(.serif(.title3)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading); if isWorking { ProgressView() } }
                .padding(18).frame(minHeight: 96, alignment: .topLeading)
            let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
            row {
                if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { usesCamera = true } label: { big(tr("camera"), "camera.fill") } }
                Button { usesPhotos = true } label: { big(tr("photos"), "photo.on.rectangle") }
                if canPaste { Button { paste() } label: { big(tr("paste"), "doc.on.clipboard") } }
            }
            .buttonStyle(.plain)
        }
        .block()
    }
    private func big(_ name: String, _ symbol: String) -> some View { Label(name, systemImage: symbol).font(.serif(.title3)).frame(maxWidth: .infinity, minHeight: 64).foregroundStyle(.onWater).background(.water).contentShape(.rect) }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(pictures) { p in
                    Button { reframe(p) } label: { PictureView(p, fresh: added[p.id]) }.buttonStyle(.plain).accessibilityLabel(p.caption ?? tr("picture")).accessibilityHint(tr("zoom and move"))
                        .frame(width: side, height: side).clipShape(.rect(cornerRadius: invitation == nil ? 18 : 22))
                        .overlay(alignment: .topTrailing) {
                            Menu(tr("picture"), systemImage: "ellipsis.circle.fill") {
                                Button(tr("zoom and move"), systemImage: "crop") { reframe(p) }
                                if p.id != pictures.first?.id { Button(tr("show this one first"), systemImage: "star") { withAnimation { pictures.removeAll { $0.id == p.id }; pictures.insert(p, at: 0) } } }
                                Button(tr("remove"), systemImage: "trash", role: .destructive) { withAnimation { pictures.removeAll { $0.id == p.id }; added[p.id] = nil } }
                            }
                            .labelStyle(.iconOnly).font(.title2).symbolRenderingMode(.palette).foregroundStyle(Theme.paper, Theme.ink).frame(width: 44, height: 44)
                        }
                        .accessibilityElement(children: .contain)
                }
                VStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { usesCamera = true } label: { label(tr("camera"), "camera") } }
                    Button { usesPhotos = true } label: { label(tr("photos"), "photo.on.rectangle") }
                    if canPaste { Button { paste() } label: { label(tr("paste"), "doc.on.clipboard") } }
                }
                .buttonStyle(.plain).frame(width: invitation == nil ? 150 : 120, height: side)
                if isWorking { ProgressView() }
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
    }
    private func label(_ name: String, _ symbol: String) -> some View { Group { if type.isAccessibilitySize { Image(systemName: symbol).font(.title2).accessibilityLabel(name) } else { Label(name, systemImage: symbol).font(.subheadline.weight(.medium)) } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.block, in: .rect(cornerRadius: 18)).contentShape(.rect) }
    private func paste() { if let d = CopiedPicture.read() { isWorking = true; Task { await add([d]) } } }
    private func add(_ data: [Data]) async {
        let small = await Task.detached { data.compactMap { Pictures.prepare($0) } }.value, new = small.map { Framing.One(id: UUID(), data: $0) }
        isWorking = false
        guard framesNew, !new.isEmpty else { for x in new { keep(x, nil, isNew: true) }; return }
        // Waits until the camera or the photo library has gone, because two pages can't come up at once.
        try? await Task.sleep(for: .milliseconds(500))
        framing = Framing(pictures: new, isNew: true)
    }
    private func keep(_ one: Framing.One, _ frame: Picture.Frame?, isNew: Bool) {
        guard isNew else { if let i = pictures.firstIndex(where: { $0.id == one.id }) { pictures[i].frame = frame }; return }
        added[one.id] = one.data; withAnimation { pictures.append(Picture(id: one.id, frame: frame)) }
        // The words of a bag are read from all of it, not only from what is in the frame.
        Task { await onAdd(one.data) }
    }
    private func reframe(_ p: Picture) { Task { if let d = await library.pictureData(p.id, fresh: added) { framing = Framing(pictures: [.init(id: p.id, data: d, frame: p.frame)]) } } }
}

/// A picture that was copied, such as something lifted out of a photo. It is only read when someone touches paste.
enum CopiedPicture {
    static var isThere: Bool { UIPasteboard.general.hasImages }
    static func read() -> Data? {
        let p = UIPasteboard.general
        return p.types.first { UTType($0)?.conforms(to: .image) == true }.flatMap { p.data(forPasteboardType: $0) } ?? p.image?.pngData()
    }
}
extension View {
    /// Keeps up with what was copied here or in another app.
    func watchesCopied(_ isThere: Binding<Bool>) -> some View {
        onAppear { isThere.wrappedValue = CopiedPicture.isThere }
            .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification).merge(with: NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification))) { _ in isThere.wrappedValue = CopiedPicture.isThere }
    }
}

struct Camera: UIViewControllerRepresentable {
    let done: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: Camera
        init(_ p: Camera) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let d = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92) { parent.done(d) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
