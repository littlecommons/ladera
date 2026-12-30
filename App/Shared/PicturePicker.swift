import Exchange
import Model
import PhotosUI
import SwiftUI

/// Adds pictures from the camera or the photo library. They are made smaller, and lose where they were taken.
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
    @Environment(\.dynamicTypeSize) private var type

    /// Said on the empty block. With it, the pictures are the large first thing of the page.
    var invitation: String?
    private var side: CGFloat { invitation == nil ? 150 : 200 }

    var body: some View {
        Group { if let invitation, pictures.isEmpty { empty(invitation) } else { strip } }
            .photosPicker(isPresented: $usesPhotos, selection: $chosen, maxSelectionCount: 6, matching: .images)
            .onChange(of: chosen) { _, items in
                guard !items.isEmpty else { return }
                isWorking = true
                Task { for i in items { if let d = try? await i.loadTransferable(type: Data.self) { await add(d) } }; chosen = []; isWorking = false }
            }
            .fullScreenCover(isPresented: $usesCamera) { Camera { d in isWorking = true; Task { await add(d); isWorking = false } }.ignoresSafeArea() }
    }

    /// No picture yet: the field, and the two ways to get one as the water below it.
    private func empty(_ words: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) { Text(words).font(.serif(.title3)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading); if isWorking { ProgressView() } }
                .padding(18).frame(minHeight: 96, alignment: .topLeading)
            let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
            row {
                if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { usesCamera = true } label: { big("camera", "camera.fill") } }
                Button { usesPhotos = true } label: { big("photos", "photo.on.rectangle") }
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
                    Group { if let d = added[p.id], let i = UIImage(data: d) { Color.clear.overlay { Image(uiImage: i).resizable().scaledToFill() }.clipped() } else { PictureView(id: p.id) } }
                        .frame(width: side, height: side).clipShape(.rect(cornerRadius: invitation == nil ? 18 : 22))
                        .overlay(alignment: .topTrailing) {
                            Menu("picture", systemImage: "ellipsis.circle.fill") {
                                if p.id != pictures.first?.id { Button("show this one first", systemImage: "star") { withAnimation { pictures.removeAll { $0.id == p.id }; pictures.insert(p, at: 0) } } }
                                Button("remove", systemImage: "trash", role: .destructive) { withAnimation { pictures.removeAll { $0.id == p.id }; added[p.id] = nil } }
                            }
                            .labelStyle(.iconOnly).font(.title2).symbolRenderingMode(.palette).foregroundStyle(Theme.paper, Theme.ink).frame(width: 44, height: 44)
                        }
                        .accessibilityElement(children: .contain).accessibilityLabel(p.caption ?? "picture")
                }
                VStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { usesCamera = true } label: { label("camera", "camera") } }
                    Button { usesPhotos = true } label: { label("photos", "photo.on.rectangle") }
                }
                .buttonStyle(.plain).frame(width: invitation == nil ? 150 : 120, height: side)
                if isWorking { ProgressView() }
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
    }
    private func label(_ name: String, _ symbol: String) -> some View { Group { if type.isAccessibilitySize { Image(systemName: symbol).font(.title2).accessibilityLabel(name) } else { Label(name, systemImage: symbol).font(.subheadline.weight(.medium)) } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.block, in: .rect(cornerRadius: 18)).contentShape(.rect) }
    private func add(_ data: Data) async {
        guard let small = await Task.detached(operation: { Pictures.prepare(data) }).value else { return }
        let p = Picture(); added[p.id] = small; withAnimation { pictures.append(p) }
        await onAdd(small)
    }
}

private struct Camera: UIViewControllerRepresentable {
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
