import Model
import CryptoKit
import Foundation

/// Everything that can go wrong with a link, and what somebody can do about it.
public enum LinkProblem: Error, Equatable, Sendable {
    /// The server doesn't know this installation, wants a new challenge, or doubts the proof. The app deals with these itself first.
    case device, challenge, app
    /// The texts are the server's own words, in English and for developers. Nobody is shown them.
    case key, format(String), picture(String), large, words, full, slow, closed, blocked, gone, changed, broke
    case offline
    /// The connection broke after something was sent, so nobody knows whether it arrived.
    case unsure
    /// Apple can't vouch for this phone, or not right now.
    case unsupported, apple
    /// What came back can't be used, or needs a newer app.
    case damaged, newer

    static func read(_ data: Data, status: Int) -> LinkProblem {
        let v = try? JSONValue(data: data.prefix(20_000)), detail = String(Online.clean(v?["detail"]?.text ?? "").prefix(300))
        return switch v?["error"]?.text {
        case "device": .device; case "challenge": .challenge; case "app": .app; case "key": .key
        case "format": .format(detail); case "picture": .picture(detail); case "large": .large; case "words": .words
        case "full": .full; case "slow": .slow; case "closed": .closed; case "blocked": .blocked; case "gone": .gone; case "changed": .changed
        default: status == 404 || status == 410 ? .gone : status == 413 ? .large : status == 429 ? .slow : .broke
        }
    }

    public var words: String {
        switch self {
        case .device, .challenge, .app: tr("the server couldn't make sure that this came from ladera. nothing was stored. try again, and if it stays like this, update the app.")
        case .key: tr("this phone can't change what's behind that link, because another key belongs to it. it may have been shared from another phone.")
        case .format: tr("the server didn't take it, because something in it isn't what it expects. nothing was stored. leave out the notes or the equipment, or update the app and try again.")
        case .picture: tr("a picture wasn't taken. nothing was stored. leave the picture out, or use another one.")
        case .large: tr("it's too much for one link. nothing was stored. leave out a picture or some notes.")
        case .words: tr("there's a word in it that can't go online. nothing was stored. look through the names and notes, change it and try again.")
        case .full: tr("that's enough new links for today. nothing was stored. try again tomorrow, or send it as a file.")
        case .slow: tr("that was too much at once. wait a minute and try again.")
        case .closed: tr("making links is closed for now. links that are there still open, and you can delete yours. you can send a file instead.")
        case .blocked: tr("this phone can't make links anymore. you can still open links and delete yours. write to us if you think that's a mistake.")
        case .gone: tr("there's nothing behind this link. it was deleted, or a letter of the link is missing.")
        case .changed: tr("it was changed or deleted at the same moment. look at it and try again.")
        case .broke: tr("something broke on the server. try again in a while.")
        case .offline: tr("there's no connection to the server. nothing was changed. try again when you're online.")
        case .unsure: tr("the connection broke off before the server answered. try again in a moment.")
        case .unsupported: tr("this device can't prove that it runs the real app, and only the real app can make links. send a file instead.")
        case .apple: tr("Apple couldn't confirm this app right now. nothing was sent. try again in a while.")
        case .damaged: tr("what came back can't be read, so nothing was taken from it. ask for a file instead.")
        case .newer: tr("this was shared from a newer version of ladera. update the app and open it again.")
        }
    }
}

/// Proof that a request comes from this app on a real device. Apple gives it, and a stand-in does in tests and the simulator.
public protocol AppProof: Sendable {
    func newKey() async throws -> String
    func attest(_ key: String, hash: Data) async throws -> Data
    /// Throws `LinkProblem.device` when the key is gone, such as on a new phone.
    func assert(_ key: String, hash: Data) async throws -> Data
}

/// Talks with the server of the shared recipes. It writes the requests and reads the answers, and whoever makes one brings the
/// connection, so nothing here reaches the network by itself.
public struct LinkClient: Sendable {
    /// Sends a request and gives back at most so many bytes, and the status. It throws `LinkProblem.offline` when nothing was
    /// sent, and `.unsure` when the connection broke later.
    public typealias Send = @Sendable (URLRequest, _ most: Int) async throws -> (Data, Int)
    let origin: URL, proof: any AppProof, send: Send
    /// The name of this installation, once the server knows it.
    let known: @Sendable () -> String?, remember: @Sendable (String?) -> Void

    public init(origin: URL = RecipeLink.origin, proof: any AppProof, known: @escaping @Sendable () -> String?, remember: @escaping @Sendable (String?) -> Void, send: @escaping Send) {
        self.origin = origin; self.proof = proof; self.known = known; self.remember = remember; self.send = send
    }

    public struct Stored: Equatable, Sendable { public var id: String, revision: Int }
    public static let mostPicture = 300_000

    // MARK: Making, changing, deleting

    /// Puts a recipe online, or changes the one behind a link. `key` is the secret of that link. The same one is used again when
    /// the first try got no answer.
    public func store(_ copy: SmallCopy, key: String, at id: String? = nil) async throws -> Stored {
        guard copy.problems.isEmpty else { throw LinkProblem.format(copy.problems[0]) }
        let path = "/r/api/recipes" + (id.map { "/\($0)" } ?? ""), method = id == nil ? "POST" : "PUT", mark = "ladera-\(UUID().uuidString)"
        let body = Self.form(try copy.text, copy.pictures.map(\.data), mark)
        // The same thing is never tried more than twice.
        var hasIntroduced = false, hasRepeated = false
        while true {
            do {
                try Task.checkCancellation()
                let device: String
                if let d = known() { device = d } else { hasIntroduced = true; device = try await introduce() }
                let c = try await challenge()
                var r = request(path, method)
                r.httpBody = body; r.setValue("multipart/form-data; boundary=\(mark)", forHTTPHeaderField: "Content-Type")
                r.setValue(key, forHTTPHeaderField: "ladera-key"); r.setValue(device, forHTTPHeaderField: "ladera-device"); r.setValue(c, forHTTPHeaderField: "ladera-challenge")
                r.setValue(try await proof.assert(device, hash: Self.hash(Self.said(c, method, path, body, key))).base64EncodedString(), forHTTPHeaderField: "ladera-assertion")
                let answer = try await ask(r)
                guard let new = answer["id"]?.text, RecipeLink.isID(new), id == nil || id == new, let n = answer["revision"]?.number, n >= 1, n < 1_000_000 else { throw LinkProblem.damaged }
                return Stored(id: new, revision: Int(n))
            } catch LinkProblem.device where !hasIntroduced { remember(nil) }
            catch let p as LinkProblem where (p == .challenge || p == .app) && !hasRepeated { hasRepeated = true }
        }
    }

    /// Only needs the key, so it also works from a new phone. A recipe that is gone already counts as deleted.
    public func delete(_ id: String, key: String) async throws {
        var r = request("/r/api/recipes/\(id)", "DELETE"); r.setValue(key, forHTTPHeaderField: "ladera-key")
        do { _ = try await ask(r) } catch LinkProblem.gone {}
    }

    // MARK: Opening

    public func open(_ id: String) async throws -> SharedRecipe {
        guard RecipeLink.isID(id) else { throw LinkProblem.gone }
        let (data, status) = try await send(request("/r/\(id).json", "GET"), SharedRecipe.mostAnswer)
        guard status == 200 else { throw LinkProblem.read(data, status: status) }
        return try SharedRecipe(answer: data, id: id, at: origin)
    }
    /// One of its pictures, made anew like any picture that comes in. Nil when it can't be used.
    public func picture(_ shot: SharedRecipe.Shot) async throws -> Data? {
        guard let u = shot.address else { return shot.data }
        let (data, status) = try await send(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30), Self.mostPicture)
        return status == 200 ? Pictures.fromOutside(data) : nil
    }

    // MARK: Pieces

    private func request(_ path: String, _ method: String) -> URLRequest {
        var r = URLRequest(url: origin.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30); r.httpMethod = method
        return r
    }
    private func ask(_ r: URLRequest) async throws -> JSONValue {
        let (data, status) = try await send(r, 20_000)
        guard (200...299).contains(status) else { throw LinkProblem.read(data, status: status) }
        guard let v = try? JSONValue(data: data) else { throw LinkProblem.damaged }
        return v
    }
    private func challenge() async throws -> String {
        guard let c = try await ask(request("/r/api/challenge", "POST"))["challenge"]?.text, (1...500).contains(c.count) else { throw LinkProblem.damaged }
        return c
    }
    /// Once for each installation: Apple vouches for a new key, and the server remembers it.
    private func introduce() async throws -> String {
        let key = try await proof.newKey(), c = try await challenge()
        let made = try await proof.attest(key, hash: Self.hash(Data(c.utf8)))
        var r = request("/r/api/device", "POST")
        r.httpBody = try JSONValue.object(["key": .string(key), "challenge": .string(c), "attestation": .string(made.base64EncodedString())]).data(); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await ask(r)
        remember(key)
        return key
    }

    static func hash(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
    /// What is signed: the challenge, the request, everything that is sent, and the secret key.
    static func said(_ challenge: String, _ method: String, _ path: String, _ body: Data, _ key: String) -> Data {
        Data([challenge, "\(method) \(path)", hash(body).hex, hash(Data(key.utf8)).hex].joined(separator: "\n").utf8)
    }
    static func form(_ recipe: Data, _ pictures: [Data], _ mark: String) -> Data {
        var out = Data()
        func add(_ s: String) { out += Data(s.utf8) }
        add("--\(mark)\r\nContent-Disposition: form-data; name=\"recipe\"\r\n\r\n"); out += recipe; add("\r\n")
        for (i, p) in pictures.enumerated() {
            add("--\(mark)\r\nContent-Disposition: form-data; name=\"picture\"; filename=\"\(i + 1).\(Pictures.ending(p))\"\r\nContent-Type: \(Pictures.mediaType(p))\r\n\r\n"); out += p; add("\r\n")
        }
        add("--\(mark)--\r\n")
        return out
    }
}
