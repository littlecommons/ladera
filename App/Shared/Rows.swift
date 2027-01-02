import Exchange
import Model
import SwiftUI

/// Numbers as people type them. Commas and points both work.
enum Typed { static func number(_ text: String) -> Double? { Double(text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")).flatMap { $0.isFinite ? $0 : nil } } }

// MARK: - What can be done with every item

/// Share, archive and delete, the same for everything the app keeps.
struct ItemActions: View {
    let item: any Item
    var isDeleting: Binding<Bool>
    var isSharing: Binding<Bool>
    var isRow = true
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var navigator
    var body: some View {
        if isRow {
            if let c = item as? Coffee { Button(tr("brew it"), systemImage: "drop.fill") { navigator.brew(BrewPlan(coffee: c, in: library)) }; favorite(c, \.favorite) }
            if let r = item as? Recipe { Button(tr("brew it", "recipe"), systemImage: "drop.fill") { navigator.brew(BrewPlan(recipe: r, in: library)) }; favorite(r, \.favorite) }
            if let v = item as? Variation, let r = library.recipe(v.base.id) { Button(tr("brew it", "recipe"), systemImage: "drop.fill") { var p = BrewPlan(recipe: r, variation: v, in: library); if let c = library.coffee(v.coffee?.id) { p.coffee = c.id; p.chooseBag(in: library) }; navigator.brew(p) } }
            if let b = item as? Brew { Button(tr("brew it again"), systemImage: "drop.fill") { navigator.brew(BrewPlan(again: b, in: library)) }; favorite(b, \.favorite) }
        }
        // A brew's page has its own button for it at the top.
        if isRow || !(item is Brew) { Button(tr("share"), systemImage: "square.and.arrow.up") { isSharing.wrappedValue = true } }
        Button(item.isArchived ? tr("bring back") : tr("archive"), systemImage: item.isArchived ? "tray.and.arrow.up" : "archivebox") { Task { await library.archive(item, !item.isArchived) } }
        Button(tr("delete"), systemImage: "trash", role: .destructive) { isDeleting.wrappedValue = true }
    }
    private func favorite<T: Item>(_ i: T, _ key: WritableKeyPath<T, Bool>) -> some View {
        Button(i[keyPath: key] ? tr("not a favorite") : tr("favorite"), systemImage: i[keyPath: key] ? "star.slash" : "star") { var x = i; x[keyPath: key].toggle(); let y = x; Task { await library.save(y) } }
    }
}

struct ItemMenu: ViewModifier {
    let item: any Item
    var isRow = true
    var onDelete: () -> Void = {}
    @State private var isDeleting = false
    @State private var isSharing = false
    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        Group {
            if isRow { content.contextMenu { ItemActions(item: item, isDeleting: $isDeleting, isSharing: $isSharing) } }
            else { content.toolbar { ToolbarItem(placement: .topBarTrailing) { Menu(tr("more"), systemImage: "ellipsis") { ItemActions(item: item, isDeleting: $isDeleting, isSharing: $isSharing, isRow: false) } } } }
        }
        .askToDelete([item], canArchive: true, isAsking: $isDeleting, deleted: onDelete)
        .sheet(isPresented: $isSharing) { ShareSheet(items: [item]) }
    }
}

extension View {
    /// Touch and hold on a row, or the menu at the top of a page.
    func itemMenu(_ item: any Item, isRow: Bool = true, onDelete: @escaping () -> Void = {}) -> some View { modifier(ItemMenu(item: item, isRow: isRow, onDelete: onDelete)) }
}

/// Says what just happened, with a way back.
struct NoticeBar: View {
    @Environment(Library.self) private var library
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoice
    var body: some View {
        if let n = library.notice {
            HStack(spacing: 14) {
                Text(n.text).font(.subheadline).lineLimit(3)
                Spacer(minLength: 0)
                if !n.undo.isEmpty { Button(tr("undo")) { Task { await library.undo(n) } }.font(.subheadline.weight(.bold)).frame(minHeight: 44).padding(.horizontal, 6) }
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 6).frame(minHeight: 56)
            .foregroundStyle(.paper).background(.ink, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: 560)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: n.id) {
                AccessibilityNotification.Announcement(n.text).post()
                try? await Task.sleep(for: .seconds(hasVoice ? 20 : 7))
                if !Task.isCancelled, library.notice?.id == n.id { withAnimation { library.notice = nil } }
            }
        }
    }
}

/// Shows or hides what was put away.
struct ArchivedToggle: View {
    let count: Int
    @Binding var isShown: Bool
    var body: some View {
        if count > 0 { Button(isShown ? tr("hide archived") : tr("show \(count) archived")) { withAnimation { isShown.toggle() } }.buttonStyle(ChipButton()).frame(maxWidth: .infinity).padding(.vertical, 12) }
    }
}
