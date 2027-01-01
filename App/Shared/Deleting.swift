import Exchange
import Model
import SwiftUI

/// The question before something is deleted, on a page of its own so that every word can be read.
/// A brew that used coffee gets two answers: the coffee stays used, or it goes back.
struct DeleteQuestion: View {
    let items: [any Item]
    var title: String?
    var canArchive = false
    let deleted: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var height = 320.0
    var body: some View {
        let back = Removal.returnable(items, in: library.parcel), effects = items.count == 1 ? Removal.effects(of: items[0], in: library.parcel) : [tr("their graphs, tasting notes and pictures go too")]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title ?? tr("delete “\(items.first?.title ?? "")”?")).font(.serif(.title2)).accessibilityAddTraits(.isHeader)
                    ForEach(effects, id: \.self) { Text($0).font(.body) }
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    if back > 0 {
                        answer(tr("delete, and put \(Say.grams(back)) back"), tr("the coffee wasn't used up"), .alert) { delete(givingBack: true) }
                        answer(tr("delete, the \(Say.grams(back)) stay used"), tr("the coffee is gone"), .alert) { delete(givingBack: false) }
                    } else { answer(tr("delete"), nil, .alert) { delete(givingBack: false) } }
                    if canArchive, items.count == 1, !items[0].isArchived { answer(tr("archive instead"), nil, .ink) { let i = items[0]; dismiss(); Task { await library.archive(i) } } }
                    answer(tr("cancel"), nil, .ink) { dismiss() }
                }
            }
            .padding(20).padding(.top, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.ink).background(.paper).presentationBackground(Theme.paper)
        .presentationDetents([.height(height + 8), .large]).presentationDragIndicator(.visible)
    }
    private func delete(givingBack: Bool) { let gone = items; dismiss(); deleted(); Task { await library.delete(gone, givingBack: givingBack) } }
    private func answer(_ words: String, _ detail: String?, _ color: Color, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 2) { Text(words).font(.headline).foregroundStyle(color); if let detail { Text(detail).font(.subheadline).foregroundStyle(.ink) } }
                .multilineTextAlignment(.center).padding(.vertical, 8).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 52).background(Theme.block, in: .rect(cornerRadius: 16)).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func askToDelete(_ items: [any Item], title: String? = nil, canArchive: Bool = false, isAsking: Binding<Bool>, deleted: @escaping () -> Void = {}) -> some View {
        sheet(isPresented: isAsking) { DeleteQuestion(items: items, title: title, canArchive: canArchive, deleted: deleted) }
    }
}
