import Model
import SwiftUI

enum Titles {
    /// Page titles in the app's own type. SwiftUI has no setting for them.
    static func dress() {
        func serif(_ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont { UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withDesign(.serif)!, size: size)) }
        let ink = UIColor(Theme.ink)
        for (isEdge, a) in [(false, UINavigationBarAppearance()), (true, UINavigationBarAppearance())] {
            if isEdge { a.configureWithTransparentBackground() } else { a.configureWithDefaultBackground() }
            a.largeTitleTextAttributes = [.font: serif(36, .largeTitle), .foregroundColor: ink]
            a.titleTextAttributes = [.font: serif(18, .headline), .foregroundColor: ink]
            if isEdge { UINavigationBar.appearance().scrollEdgeAppearance = a } else { UINavigationBar.appearance().standardAppearance = a; UINavigationBar.appearance().compactAppearance = a }
        }
    }
}

/// The name, contact and page all come from Brand.xcconfig.
enum Brand {
    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    static let name = info("CFBundleDisplayName")
    /// All the apps share these, so the subject says which one it is about.
    static let contact = mail(info("BrandContact"))
    /// For questions about someone's data.
    static let privacy = mail("privacy")
    private static func mail(_ to: String) -> URL { URL(string: "mailto:\(to)@littlecommons.org?subject=\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")")! }
    static let site = URL(string: "https://littlecommons.org")!
    /// The pages about the app, in the language the app speaks.
    static let help = page(Tongue.isSpanish ? "es/ayuda.html" : "support.html")
    static let privacyPage = page(Tongue.isSpanish ? "es/privacidad.html" : "privacy.html")
    private static func page(_ file: String) -> URL { site.appending(path: info("BrandPage") + "/" + file) }
    static let version = info("CFBundleShortVersionString")
}

// MARK: - Building blocks

/// A section on a page: a serif heading and what belongs to it.
struct Block<Content: View, Trailing: View>: View {
    let title: String
    let content: Content
    let trailing: Trailing
    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.title = title; self.content = content(); self.trailing = trailing() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.serif(.title3)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one important button of a screen.
struct BigButton: ButtonStyle {
    var isQuiet = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.serif(.title3))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .foregroundStyle(isQuiet ? Theme.ink : Theme.onWater)
            .background(isQuiet ? Theme.field : Theme.water, in: .rect(cornerRadius: 18))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Small round-ended button for choices and secondary actions.
struct ChipButton: ButtonStyle {
    var isOn = false
    /// What it's filled with when it isn't chosen.
    var rest = Theme.field
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? Theme.onWater : Theme.ink)
            .background(isOn ? Theme.water : rest, in: .rect(cornerRadius: 14))
            .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
            .contentShape(.rect)
    }
}

/// Says that no coffee was made. It goes with every simulated number and graph.
struct SimulatedTag: View {
    var body: some View {
        Label(tr("simulated"), systemImage: "theatermasks").font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(.paper).background(.ink, in: .capsule)
    }
}

struct EmptyState: View {
    let title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.serif(.title2))
            Text(text).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A page of the app: paper behind it, one column that doesn't get too wide.
    func page() -> some View { foregroundStyle(.ink).background(.paper).scrollContentBackground(.hidden) }
    func column(_ width: CGFloat = 680) -> some View { padding(.horizontal, Theme.edge).frame(maxWidth: width).frame(maxWidth: .infinity) }
}
