import Model
import Exchange
import Foundation

/// A place that answers. Nothing here touches the network: a service only writes a request and reads an answer, so
/// both can be tested, and another provider is one more type.
public protocol AssistantService: Sendable {
    func request(_ talk: Talk, key: String) throws -> URLRequest
    func answer(_ data: Data, status: Int) throws(AssistantProblem) -> Answer
}

/// What is said, from first to last. The instructions stay the same during a talk.
public struct Talk: Sendable {
    public struct Turn: Sendable, Identifiable {
        public let id = UUID()
        public var isMine: Bool
        public var text: String
        /// JPEG or PNG files.
        public var pictures: [Data]
        /// The provider's own form of its answer. It goes back unchanged, because some of them check it.
        public var raw: Data?
        public init(isMine: Bool, text: String, pictures: [Data] = [], raw: Data? = nil) { self.isMine = isMine; self.text = text; self.pictures = pictures; self.raw = raw }
    }
    public var instructions: String
    public var turns: [Turn]
    public init(instructions: String, turns: [Turn] = []) { self.instructions = instructions; self.turns = turns }

    /// Everything that leaves the phone with the next question.
    public var bytes: Int { instructions.utf8.count + turns.reduce(0) { $0 + $1.text.utf8.count + $1.pictures.reduce(0) { $0 + $1.count } } }
}

public struct Answer: Equatable, Sendable {
    public var text: String
    public var raw: Data?
    /// It stopped because it was too long, so a file in it is probably broken.
    public var isCut = false
    /// Counted by the provider, for the cost.
    public var tokensIn: Int?, tokensOut: Int?
    public init(text: String, raw: Data? = nil, isCut: Bool = false, tokensIn: Int? = nil, tokensOut: Int? = nil) { self.text = text; self.raw = raw; self.isCut = isCut; self.tokensIn = tokensIn; self.tokensOut = tokensOut }
}

public enum AssistantProblem: Error, Equatable, Sendable {
    case address, key, noCredit, model, tooLarge, busy, refused, unreadable
    /// The key works in several workspaces and the question didn't name one, the name isn't one, or the key can't use it.
    case workspaceMissing, workspaceInvalid, workspaceUnknown
    /// Whether another workspace ID can solve it.
    public var isAboutWorkspace: Bool { [.workspaceMissing, .workspaceInvalid, .workspaceUnknown].contains(self) }
    case other(Int, String)
    public var words: String {
        switch self {
        case .address: tr("the address has to start with https://")
        case .key: tr("the key wasn't accepted")
        case .noCredit: tr("the provider says there's no credit left")
        case .model: tr("the provider doesn't know that model")
        case .workspaceMissing: tr("this key works in several workspaces. add the ID of the one to use")
        case .workspaceInvalid: tr("that isn't a workspace ID. it starts with wrkspc_")
        case .workspaceUnknown: tr("this key can't use that workspace. check the ID")
        case .tooLarge: tr("that was too much to send. leave something out")
        case .busy: tr("the provider is busy. try again in a moment")
        case .refused: tr("the assistant declined to answer this")
        case .unreadable: tr("the answer couldn't be read")
        case .other(let status, let text): text.isEmpty ? tr("the provider answered with error \(status)") : tr("the provider says: \(text)")
        }
    }
}

public extension Answer {
    /// The words without the file, for reading. The file is looked at on the import page.
    var prose: String {
        text.replacing(/```[a-zA-Z]*\n[\s\S]*?(```|$)/, with: "").replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var hasFile: Bool { text.contains(/\{[\s\S]*"(coffees|recipes|variations|grinders|brewers|accessories|vessels|waters|collections|name)"/) }
}

private func body(_ o: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) }

/// The Claude API, https://platform.claude.com/docs/en/api/messages
public struct ClaudeService: AssistantService {
    public static let model = "claude-opus-5-6"
    public var model: String
    /// Only needed for keys that work in several workspaces, https://platform.claude.com/docs/en/manage-claude/api-keys
    public var workspace: String
    public init(model: String = Self.model, workspace: String = "") { self.model = model; self.workspace = workspace.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func request(_ talk: Talk, key: String) throws -> URLRequest {
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        r.httpMethod = "POST"; r.timeoutInterval = 300
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if !workspace.isEmpty { r.setValue(workspace, forHTTPHeaderField: "anthropic-workspace-id") }
        let messages: [[String: Any]] = talk.turns.map { t in
            if let raw = t.raw, let content = try? JSONSerialization.jsonObject(with: raw) { return ["role": "assistant", "content": content] }
            let pictures: [[String: Any]] = t.pictures.map { ["type": "image", "source": ["type": "base64", "media_type": Pictures.mediaType($0), "data": $0.base64EncodedString()]] }
            return ["role": t.isMine ? "user" : "assistant", "content": pictures + [["type": "text", "text": t.text]]]
        }
        // The instructions and earlier turns are the same each time, so the provider may charge less for them.
        r.httpBody = try body(["model": model, "max_tokens": 16000, "cache_control": ["type": "ephemeral"], "system": talk.instructions, "messages": messages])
        return r
    }

    public func answer(_ data: Data, status: Int) throws(AssistantProblem) -> Answer {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            let message = (json?["error"] as? [String: Any])?["message"] as? String ?? ""
            switch status {
            case 400 where message.contains("not scoped to a workspace"): throw .workspaceMissing
            case 400 where message.contains("anthropic-workspace-id"): throw .workspaceInvalid
            case 401, 403: throw .key
            case 402: throw .noCredit
            // A model and a workspace that aren't there come back the same way, apart from the words.
            case 404: throw message.lowercased().hasPrefix("workspace ") ? .workspaceUnknown : .model
            case 413: throw .tooLarge
            case 429, 500, 504, 529: throw .busy
            default: throw .other(status, message)
            }
        }
        guard let json, let content = json["content"] as? [[String: Any]] else { throw .unreadable }
        let stop = json["stop_reason"] as? String
        if stop == "refusal" { throw .refused }
        let text = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw .unreadable }
        let usage = json["usage"] as? [String: Any]
        let read = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].compactMap { (usage?[$0] as? NSNumber)?.intValue }
        return Answer(text: text, raw: try? JSONSerialization.data(withJSONObject: content), isCut: stop == "max_tokens", tokensIn: read.isEmpty ? nil : read.reduce(0, +), tokensOut: (usage?["output_tokens"] as? NSNumber)?.intValue)
    }
}

/// Any service that understands the common “chat completions” form. Many providers do, and so do programs that run
/// a model on your own computer.
public struct ChatService: AssistantService {
    public var address: String, model: String
    public init(address: String, model: String) { self.address = address; self.model = model }

    /// Only encrypted addresses. The key belongs to this host and is never sent to another.
    public static func url(_ address: String) -> URL? {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while a.hasSuffix("/") { a.removeLast() }
        guard let u = URL(string: a.hasSuffix("/chat/completions") ? a : a + "/chat/completions"), u.scheme?.lowercased() == "https", u.host()?.isEmpty == false, u.user() == nil else { return nil }
        return u
    }

    public func request(_ talk: Talk, key: String) throws -> URLRequest {
        guard let url = Self.url(address) else { throw AssistantProblem.address }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.timeoutInterval = 300
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        var messages: [[String: Any]] = [["role": "system", "content": talk.instructions]]
        messages += talk.turns.map { t in
            guard !t.pictures.isEmpty else { return ["role": t.isMine ? "user" : "assistant", "content": t.text] }
            let pictures: [[String: Any]] = t.pictures.map { ["type": "image_url", "image_url": ["url": "data:\(Pictures.mediaType($0));base64," + $0.base64EncodedString()]] }
            return ["role": "user", "content": [["type": "text", "text": t.text]] + pictures]
        }
        r.httpBody = try body(["model": model, "messages": messages])
        return r
    }

    public func answer(_ data: Data, status: Int) throws(AssistantProblem) -> Answer {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let error = json?["error"] as? [String: Any]
            switch status {
            case 401, 403: throw .key
            case 402: throw .noCredit
            case 404: throw .model
            case 413: throw .tooLarge
            case 429, 500...599: throw .busy
            default: throw .other(status, error?["message"] as? String ?? json?["error"] as? String ?? "")
            }
        }
        guard let choice = (json?["choices"] as? [[String: Any]])?.first, let message = choice["message"] as? [String: Any] else { throw .unreadable }
        let stop = choice["finish_reason"] as? String
        if stop == "content_filter" || message["refusal"] is String { throw .refused }
        guard let text = message["content"] as? String, !text.isEmpty else { throw .unreadable }
        let usage = json?["usage"] as? [String: Any]
        return Answer(text: text, isCut: stop == "length", tokensIn: (usage?["prompt_tokens"] as? NSNumber)?.intValue, tokensOut: (usage?["completion_tokens"] as? NSNumber)?.intValue)
    }
}
