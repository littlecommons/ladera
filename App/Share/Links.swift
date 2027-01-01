import DeviceCheck
import Exchange
import Model
import OSLog
import SwiftUI

/// Sharing a recipe or a brew with a link, over the small server of little commons (`littlecommons.org/r/…`).
/// The app only talks to it when someone touches a button for that.
nonisolated enum Links {
    /// The one switch. While it is false, a release build shows nothing about links and never contacts the server.
    /// Before it is turned on: Associated Domains and App Attest for the app's id, the privacy page, and a try on a phone.
    private static let isReleased = false

    #if DEBUG
    static let isOn = !Rehearsals.has("-no-links")
    /// The server on this Mac, with its stand-in for Apple. Both exist in debug builds only.
    static let origin = Rehearsals.value("-server").flatMap { URL(string: $0) } ?? URL(string: "http://localhost:4400")!
    private static let proof: any AppProof = StandIn()
    #else
    static let isOn = isReleased
    static let origin = RecipeLink.origin
    private static let proof: any AppProof = AppleProof()
    #endif

    static func url(_ id: String) -> URL { RecipeLink.url(id, at: origin) }
    static func id(_ url: URL) -> String? { isOn ? RecipeLink.id(url, also: origin) : nil }
    static func id(in text: String) -> String? { isOn ? RecipeLink.id(in: text, also: origin) : nil }
    /// The address without what everybody knows about it.
    static func short(_ id: String) -> String { url(id).absoluteString.replacing(/^https?:\/\//, with: "") }

    /// The name the server knows this installation by. It isn't in any copy, because a new phone gets its own.
    private static let device = "links.device"
    static let client = LinkClient(origin: origin, proof: proof, known: { UserDefaults.standard.string(forKey: device) }, remember: { UserDefaults.standard.set($0, forKey: device) }, send: LinkPost.send)

    static func words(_ error: any Error) -> String { (error as? LinkProblem ?? .broke).words }
}

/// Sends one request. It follows no redirects, keeps nothing, and stops when more comes back than there should be.
private nonisolated final class LinkPost: NSObject, URLSessionTaskDelegate, Sendable {
    // The async form of this one crashes the Swift 6.4 compiler.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }

    static func send(_ request: URLRequest, _ most: Int) async throws -> (Data, Int) {
        guard Links.isOn else { throw LinkProblem.closed }
        let setup = URLSessionConfiguration.ephemeral
        setup.httpShouldSetCookies = false; setup.urlCache = nil
        // Nothing about the phone or its language that the server doesn't need.
        setup.httpAdditionalHeaders = ["User-Agent": "ladera", "Accept-Language": "en"]
        let session = URLSession(configuration: setup, delegate: LinkPost(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            var data = Data()
            for try await b in bytes { data.append(b); if data.count > most { throw LinkProblem.damaged } }
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError {
            Logger(subsystem: "coffee", category: "links").error("link: \(e.code.rawValue)")
            switch e.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive, .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection: throw LinkProblem.offline
            default: throw LinkProblem.unsure
            }
        }
    }
}

/// Apple's own proof. It works on a real device only, and not before App Attest is turned on for the app's id.
private nonisolated struct AppleProof: AppProof {
    /// Apple asks to try the same key again when its server didn't answer.
    private static let waiting = "links.waiting"
    func newKey() async throws -> String {
        guard DCAppAttestService.shared.isSupported else { throw LinkProblem.unsupported }
        if let k = UserDefaults.standard.string(forKey: Self.waiting) { return k }
        let k = try await told { try await DCAppAttestService.shared.generateKey() }
        UserDefaults.standard.set(k, forKey: Self.waiting)
        return k
    }
    func attest(_ key: String, hash: Data) async throws -> Data {
        do {
            let made = try await DCAppAttestService.shared.attestKey(key, clientDataHash: hash)
            // A key can be vouched for only once.
            UserDefaults.standard.removeObject(forKey: Self.waiting)
            return made
        } catch {
            if (error as? DCError)?.code != .serverUnavailable { UserDefaults.standard.removeObject(forKey: Self.waiting) }
            throw Self.problem(error)
        }
    }
    func assert(_ key: String, hash: Data) async throws -> Data { try await told { try await DCAppAttestService.shared.generateAssertion(key, clientDataHash: hash) } }

    private func told<T: Sendable>(_ work: () async throws -> T) async throws -> T { do { return try await work() } catch { throw Self.problem(error) } }
    private static func problem(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        return switch (error as? DCError)?.code { case .invalidKey: LinkProblem.device; case .featureUnsupported: LinkProblem.unsupported; default: LinkProblem.apple }
    }
}

#if DEBUG
/// Stands in for Apple in the simulator, together with the server on this Mac. It is not in a release build.
private nonisolated struct StandIn: AppProof {
    private struct Asked: Encodable { var key: String?; var hash: String? }
    private func ask(_ path: String, _ key: String? = nil, _ hash: Data? = nil) async throws -> [String: String] {
        var r = URLRequest(url: Links.origin.appending(path: "pretend/\(path)")); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONEncoder().encode(Asked(key: key, hash: hash?.base64EncodedString()))
        let (data, _) = try await LinkPost.send(r, 100_000)
        guard let v = try? JSONDecoder().decode([String: String].self, from: data) else { throw LinkProblem.apple }
        return v
    }
    func newKey() async throws -> String { guard let k = try await ask("key")["key"] else { throw LinkProblem.apple }; return k }
    func attest(_ key: String, hash: Data) async throws -> Data { guard let d = try await ask("attest", key, hash)["attestation"].flatMap({ Data(base64Encoded: $0) }) else { throw LinkProblem.apple }; return d }
    func assert(_ key: String, hash: Data) async throws -> Data { guard let d = try await ask("assert", key, hash)["assertion"].flatMap({ Data(base64Encoded: $0) }) else { throw LinkProblem.device }; return d }
}
#endif

/// What a link can show.
nonisolated enum Shared: Sendable {
    case recipe(Recipe), brew(Brew)
    var id: UUID { switch self { case .recipe(let r): r.id; case .brew(let b): b.id } }
    var name: String { switch self { case .recipe(let r): r.name; case .brew(let b): b.title } }
    var updated: Date { switch self { case .recipe(let r): r.updated; case .brew(let b): b.updated } }
    var isBrew: Bool { if case .brew = self { true } else { false } }
    /// The one thing on a share page, when it can have a link. Nobody gets to see a simulated brew as if it were real.
    init?(_ items: [any Item]) {
        guard Links.isOn, items.count == 1 else { return nil }
        if let r = items[0] as? Recipe { self = .recipe(r) } else if let b = items[0] as? Brew, b.canBeShown { self = .brew(b) } else { return nil }
    }
}
nonisolated extension Brew {
    var canBeShown: Bool {
        #if DEBUG
        true
        #else
        !simulated
        #endif
    }
}

extension Library {
    /// The link of a brew, or of a recipe or an earlier version of it.
    func link(for s: Shared) -> MyLink? {
        guard case .recipe(let r) = s else { return links.first { $0.brew == s.id } }
        var family: Set<UUID> = [r.id], at = r.parent?.id
        while let id = at, family.insert(id).inserted { at = recipe(id)?.parent?.id }
        return links.first { $0.recipe.map(family.contains) == true }
    }
    /// What a link shows, as it is today.
    func behind(_ l: MyLink) -> Shared? { l.brew != nil ? brew(l.brew).map { .brew($0) } : newest(l.recipe).map { .recipe($0) } }
    /// The newest version of a recipe, which is what someone means by "my recipe".
    func newest(_ id: UUID?) -> Recipe? {
        guard var r = recipe(id) else { return nil }
        var seen: Set<UUID> = [r.id]
        while let n = parcel.recipes.filter({ $0.parent?.id == r.id && !$0.isArchived }).max(by: { $0.version < $1.version }), seen.insert(n.id).inserted { r = n }
        return r
    }
    /// Its pictures, just as they would go online.
    func shots(of s: Shared) async -> [SmallCopy.Shot] {
        var out: [SmallCopy.Shot] = []
        let all = switch s { case .recipe(let r): SmallCopy.shown(with: r, in: parcel); case .brew(let b): SmallCopy.shown(with: b, in: parcel) }
        for (of, p) in all {
            guard let data = await pictureData(p.id) else { continue }
            if let small = await Task.detached(operation: { Pictures.small(data, frame: p.frame) }).value { out.append(.init(id: p.id, of: of, data: small)) }
        }
        return out
    }
}
