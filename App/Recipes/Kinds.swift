import Model
import SwiftUI

/// What kind of brew it is, on the water at the bottom of a recipe. "other" is written right here and stays in the list.
struct KindBand: View {
    let kind: BrewKind
    let choose: (BrewKind) -> Void
    @Environment(Preferences.self) private var preferences
    @State private var isNaming = false
    var body: some View {
        let list = preferences.kinds + (preferences.kinds.contains(kind) ? [] : [kind])
        VStack(spacing: 0) {
            Menu {
                ForEach(list, id: \.self) { k in Button { withAnimation(.snappy) { isNaming = false; choose(k) } } label: { if k == kind { Label(k.words, systemImage: "checkmark") } else { Text(k.words) } } }
                Divider()
                Button("other", systemImage: "plus") { withAnimation(.snappy) { isNaming = true } }
            } label: {
                HStack { Text(isNaming ? "other" : kind.words).font(.serif(.title2)).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true) }
                    .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 62).foregroundStyle(.onWater).background(.water).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("kind").accessibilityValue(kind.words)
            if isNaming { KindForm(inTheCup: kind.method.weighsBeverage) { new in withAnimation(.snappy) { isNaming = false; if let new { choose(preferences.kinds.add(new)) } } }.padding(18) }
        }
    }
}

/// Writes a kind that isn't in the list yet. The scale has to know what it weighs, so that is asked too.
private struct KindForm: View {
    @State var inTheCup: Bool
    let done: (BrewKind?) -> Void
    @State private var name = ""
    @FocusState private var isTyping: Bool
    private var written: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("", text: $name, prompt: Text("what do you call it?").foregroundStyle(.quiet)).font(.serif(.title2)).focused($isTyping).submitLabel(.done).onSubmit(finish).accessibilityLabel("name of the kind")
                .overlay(alignment: .bottom) { Rectangle().fill(.water).frame(height: 2).offset(y: 4) }
            ChipChoice("the scale weighs", selection: $inTheCup, options: [(false, "the water you pour"), (true, "the coffee in the cup")], rest: Theme.paper)
            HStack(spacing: 8) { Button("cancel") { done(nil) }.buttonStyle(KeyButton()); Button("add", action: finish).buttonStyle(KeyButton(tone: .plain)).disabled(written.isEmpty).opacity(written.isEmpty ? 0.5 : 1) }
        }
        .onAppear { isTyping = true }
    }
    private func finish() { if !written.isEmpty { done(BrewKind(named: written, inTheCup: inTheCup)) } }
}

/// The list itself, in settings.
struct KindsScreen: View {
    @Environment(Preferences.self) private var preferences
    @State private var isNaming = false
    var body: some View {
        let missing = BrewKind.known.filter { !preferences.kinds.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("what you can choose for a recipe or a brew. taking one out never changes the recipes and brews you already have.").foregroundStyle(.quiet)
                VStack(spacing: 8) {
                    ForEach(Array(preferences.kinds.enumerated()), id: \.element) { i, k in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 2) { Text(k.words).font(.serif(.headline)); Text(k.method.weighsBeverage ? "weighs the coffee in the cup" : "weighs the water you pour").font(.footnote).foregroundStyle(.quiet) }
                            Spacer(minLength: 8)
                            Menu("move or remove \(k.words)", systemImage: "line.3.horizontal") {
                                Button("move up", systemImage: "arrow.up") { withAnimation { preferences.kinds.swapAt(i, i - 1) } }.disabled(i == 0)
                                Button("move down", systemImage: "arrow.down") { withAnimation { preferences.kinds.swapAt(i, i + 1) } }.disabled(i == preferences.kinds.count - 1)
                                Button("take out", systemImage: "minus.circle", role: .destructive) { withAnimation { preferences.kinds.removeAll { $0 == k } } }.disabled(preferences.kinds.count == 1)
                            }
                            .labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
                        }
                        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 10).block()
                    }
                    if isNaming { KindForm(inTheCup: false) { new in withAnimation(.snappy) { isNaming = false; if let new { _ = preferences.kinds.add(new) } } }.padding(18).block() }
                }
                Block("add") {
                    FlowRow {
                        ForEach(missing, id: \.self) { k in Button { withAnimation { _ = preferences.kinds.add(k) } } label: { Label(k.words, systemImage: "plus") } }
                        Button { withAnimation(.snappy) { isNaming = true } } label: { Label("other", systemImage: "plus") }.disabled(isNaming)
                    }
                    .buttonStyle(WaitingChip())
                }
            }
            .column().padding(.vertical, 12)
        }
        .page().navigationTitle("kinds of brew").scrollDismissesKeyboard(.interactively)
    }
}
