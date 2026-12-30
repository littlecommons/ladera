import Model
import SwiftUI
import Vision

/// Reads the words in a picture of a bag. It happens on the phone and nothing is sent anywhere.
nonisolated enum BagReader {
    @concurrent static func lines(in picture: Data) async -> [BagText.Line] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Names of farms and varieties aren't in a dictionary, so nothing gets "corrected".
        request.usesLanguageCorrection = false
        guard let found = try? await request.perform(on: picture) else { return [] }
        return found.compactMap { o in o.topCandidates(1).first.map { .init($0.string, size: o.boundingBox.height) } }
    }
}

/// What was read, and the lines that still need a place.
struct ReadFromBag: View {
    @Binding var coffee: Coffee
    @Binding var rest: [String]
    let foundAny: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(foundAny ? "filled in from the picture. check it before you save." : "no words found in the picture. you can write them below.", systemImage: "text.viewfinder").font(.footnote).foregroundStyle(.quiet)
            if !rest.isEmpty {
                Text("also on the bag. touch one to say what it is.").font(.footnote).foregroundStyle(.quiet)
                FlowRow {
                    ForEach(rest, id: \.self) { line in
                        Menu(line) {
                            Button("name") { put(line, \.name) }
                            Button("roaster") { put(line, \.roaster) }
                            Button("tasting notes") { coffee.roasterNotes += line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; done(line) }
                            Menu("where it's from") { Button("country") { put(line, \.country) }; Button("region") { put(line, \.region) }; Button("farm") { put(line, \.farm) }; Button("producer") { put(line, \.producer) }; Button("variety") { put(line, \.variety) }; Button("process") { put(line, \.process) }; Button("harvest") { put(line, \.harvest) } }
                            Button("your notes") { coffee.notes = [coffee.notes, line].compactMap { $0 }.joined(separator: "\n"); done(line) }
                            Button("not needed", role: .destructive) { done(line) }
                        }
                        .buttonStyle(ChipButton()).accessibilityHint("choose where it belongs")
                    }
                }
            }
        }
    }
    private func done(_ line: String) { withAnimation { rest.removeAll { $0 == line } } }
    /// What stood there goes back to the lines, so swapping name and roaster takes two touches.
    private func put(_ line: String, _ path: WritableKeyPath<Coffee, String?>) { let old = coffee[keyPath: path]; coffee[keyPath: path] = line; done(line); if let old, !old.isEmpty { rest.append(old) } }
    private func put(_ line: String, _ path: WritableKeyPath<Coffee, String>) { let old = coffee[keyPath: path]; coffee[keyPath: path] = line; done(line); if !old.isEmpty { rest.append(old) } }
}
