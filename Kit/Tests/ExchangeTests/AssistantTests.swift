import Assistant
import Exchange
import Foundation
import Model
import Testing

/// No request is ever sent here: only what would be sent, and how made-up answers are read.
struct AssistantTests {
    private let talk = Talk(instructions: "rules", turns: [.init(isMine: true, text: "read this bag", pictures: [Data([1, 2, 3])])])
    private func json(_ d: Data?) throws -> [String: Any] { let d = try #require(d); return try #require(try JSONSerialization.jsonObject(with: d) as? [String: Any]) }

    @Test func `a question to Claude has the key only in its header`() throws {
        let r = try ClaudeService().request(talk, key: "test-key")
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "test-key" && r.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(!String(decoding: r.httpBody!, as: UTF8.self).contains("test-key"))
        let b = try json(r.httpBody), content = try #require((b["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        #expect(b["model"] as? String == "claude-opus-5-6" && b["system"] as? String == "rules")
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
        // These are rejected by current models.
        #expect(b["temperature"] == nil && b["tool_choice"] == nil)
    }

    @Test func `its answer is read, and goes back unchanged`() throws {
        let reply = #"{"content":[{"type":"thinking","thinking":"","signature":"abc"},{"type":"text","text":"Lower it.\n```json\n{\"recipes\":[]}\n```"}],"stop_reason":"end_turn","usage":{"input_tokens":10,"cache_read_input_tokens":90,"output_tokens":20}}"#
        let a = try ClaudeService().answer(Data(reply.utf8), status: 200)
        #expect(a.prose == "Lower it." && a.hasFile && !a.isCut && a.tokensIn == 100 && a.tokensOut == 20)
        var next = talk; next.turns += [.init(isMine: false, text: a.text, raw: a.raw), .init(isMine: true, text: "more")]
        let sent = try #require(try json(ClaudeService().request(next, key: "k").httpBody)["messages"] as? [[String: Any]])
        let back = try #require(sent[1]["content"] as? [[String: Any]])
        #expect(sent.map { $0["role"] as? String } == ["user", "assistant", "user"] && back[0]["signature"] as? String == "abc")
    }

    @Test(arguments: [(401, AssistantProblem.key), (402, .noCredit), (404, .model), (413, .tooLarge), (429, .busy), (529, .busy)])
    func `errors are said in plain words`(status: Int, problem: AssistantProblem) {
        #expect(throws: problem) { try ClaudeService().answer(Data("{}".utf8), status: status) }
        #expect(!problem.words.isEmpty)
    }

    @Test func `a workspace is only named when there is one`() throws {
        for none in ["", "  \n"] { #expect(try ClaudeService(workspace: none).request(talk, key: "k").value(forHTTPHeaderField: "anthropic-workspace-id") == nil) }
        let r = try ClaudeService(workspace: " wrkspc_01AbCd\n").request(talk, key: "k")
        #expect(r.value(forHTTPHeaderField: "anthropic-workspace-id") == "wrkspc_01AbCd")
        #expect(!String(decoding: r.httpBody!, as: UTF8.self).contains("wrkspc_"))
        // Another provider never hears of it.
        #expect(try ChatService(address: "https://a.example/v1", model: "m").request(talk, key: "k").allHTTPHeaderFields?.keys.contains { $0.lowercased().contains("workspace") } == false)
    }

    /// The words are the ones in Anthropic's documentation.
    @Test(arguments: [
        (400, "invalid_request_error", "This API key is not scoped to a workspace, so this request must include the anthropic-workspace-id header with the ID of the workspace to use. Add the header, or use an API key that is scoped to a workspace.", AssistantProblem.workspaceMissing),
        (400, "invalid_request_error", "anthropic-workspace-id header must be a valid workspace ID.", .workspaceInvalid),
        (404, "not_found_error", "Workspace `0f8fad5b-d9cb-469f-a165-70867728950e` not found.", .workspaceUnknown),
        (404, "not_found_error", "model: claude-workspace-9", .model),
        (400, "invalid_request_error", "messages: text content blocks must be non-empty", .other(400, "messages: text content blocks must be non-empty")),
    ])
    func `trouble with a workspace isn't mistaken for a model`(status: Int, type: String, message: String, problem: AssistantProblem) throws {
        let data = try JSONSerialization.data(withJSONObject: ["type": "error", "error": ["type": type, "message": message]])
        #expect(throws: problem) { try ClaudeService().answer(data, status: status) }
        #expect(problem.isAboutWorkspace == message.lowercased().contains("workspace") && !problem.words.contains("anthropic-") || problem == .model)
    }

    @Test func `a refusal, an empty answer and nonsense are not answers`() {
        #expect(throws: AssistantProblem.refused) { try ClaudeService().answer(Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8), status: 200) }
        #expect(throws: AssistantProblem.unreadable) { try ClaudeService().answer(Data(#"{"content":[]}"#.utf8), status: 200) }
        #expect(throws: AssistantProblem.unreadable) { try ChatService(address: "https://a.example/v1", model: "m").answer(Data("<html>".utf8), status: 200) }
    }

    @Test func `other services use the common form, and only encrypted addresses`() throws {
        let s = ChatService(address: "https://a.example/v1/", model: "m"), r = try s.request(talk, key: "k")
        #expect(r.url?.absoluteString == "https://a.example/v1/chat/completions" && r.value(forHTTPHeaderField: "authorization") == "Bearer k")
        #expect(try (json(r.httpBody)["messages"] as? [[String: Any]])?.count == 2)
        for bad in ["http://a.example/v1", "a.example", "", "https://", "https://me:secret@a.example/v1"] { #expect(ChatService.url(bad) == nil, "\(bad)") }
        let a = try s.answer(Data(#"{"choices":[{"message":{"content":"hi"},"finish_reason":"length"}]}"#.utf8), status: 200)
        #expect(a.text == "hi" && a.isCut && !a.hasFile)
    }

    @Test func `a file inside an answer still has to pass the checks`() throws {
        let a = Answer(text: "Here:\n```json\n{\"recipes\":[{\"name\":\"x\",\"dose\":-5}]}\n```")
        #expect(!Importer.plan(Data(a.text.utf8), into: Parcel()).canImport)
    }
}
